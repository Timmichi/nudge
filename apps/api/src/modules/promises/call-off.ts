import type pg from "pg";
import { callOffState } from "../../rules/promises.js";
import { insertedId, knownAction, lockYours } from "./change.js";
import { fingerprint, readBubble, type Db, type YourBubble } from "./read.js";
import { inTransaction } from "../../db.js";
import { reread } from "./store.js";
import { renewRhythms } from "../nudges/renew.js";
import { silencePromiseReminder } from "../reminders/promise-reminder.js";
import { askToEnd } from "../regulars/ask-to-end.js";

export type CalledOff =
  // askToEnd: it's the second skip in a row of its repeat (regulars/ask-to-end.ts); null when it doesn't repeat.
  | { status: "called_off"; bubble: YourBubble; changeId: string; askToEnd: boolean | null }
  | { status: "not_found" }
  | { status: "not_open" | "would_break" | "in_check_in" | "bad_request" | "too_old" };

export type FriendCancelled =
  | { status: "cancelled"; bubble: YourBubble }
  | { status: "not_found" }
  | { status: "not_open" | "not_its_day" | "no_friend" | "too_old" };

export interface CallOffStore {
  // Calls off your open answers on it (or only `friendIds`'s): before its day `cancelled`, at no cost; from its day on
  // `missed` (broken), only when the app said so (countsAsBroken), so a free call-off sent at 2:59 AM that arrives
  // after 3 AM, when its day starts, asks first.
  // A resend with the same `actionId` changes nothing. `now` is the moment, for Undo's window. `today` is
  // the day you tapped it; null when that's too long ago (too_old, unless it's a resend).
  callOff(
    userId: string,
    today: string | null,
    now: Date,
    id: string,
    actionId: string,
    countsAsBroken: boolean,
    friendIds?: string[],
  ): Promise<CalledOff>;
  // "Sam cancelled", on its day: Sam's answer becomes friend_cancelled, at no cost. Already so: answered as it is.
  // Calling off is then nothing more (409 not_open): what follows is "I went anyway" or Pick a new day.
  // `now` is the moment, for its reminder's pings still to come. `today` is the day you tapped it and `arrivedOn` the
  // day it got here, as for keeping it (done.ts).
  friendCancelled(userId: string, today: string | null, now: Date, id: string, friendId: string, arrivedOn?: string): Promise<FriendCancelled>;
}

// The call-off, inside the caller's transaction (make-reminder runs it with making the reminder).
export async function callOffIn(
  db: Db,
  userId: string,
  today: string | null,
  now: Date,
  id: string,
  actionId: string,
  countsAsBroken: boolean,
  friendIds?: string[],
): Promise<CalledOff> {
    // One action at a time for you, so a resend that arrives while the first is still saving waits and finds it.
    await db.query("select pg_advisory_xact_lock(hashtext('keep:' || $1))", [userId]);
    // A resend of a call-off already made: nothing new, the same change.
    const known = await knownAction(db, userId, actionId);
    if (known !== null) {
      if (known.kind !== "cancelled" || known.bubbleId !== id.toLowerCase()) return { status: "bad_request" };
      const again = await readBubble(db, userId, known.bubbleId);
      // Deleted since (it, or the only friend on it): it's in Recently deleted, hidden everywhere.
      if (again === null || again.deletedAt !== null) return { status: "not_found" };
      return { status: "called_off", bubble: again, changeId: known.id, askToEnd: await askToEnd(db, userId, again) };
    }
    if (today === null) return { status: "too_old" };
    const bubble = await lockYours(db, userId, id);
    if (bubble === null) return { status: "not_found" };
    if (bubble.kind !== "promise" || bubble.day === null) return { status: "not_open" };
    const named = friendIds?.map((f) => f.toLowerCase());
    // A friend named who isn't on it (or isn't yours) is 404, as for keeping it.
    if (named?.some((f) => !bubble.rows.some((r) => r.friend?.id === f))) return { status: "not_found" };
    const rows = bubble.rows.filter((r) => r.state === "open" && (named === undefined || named.includes(r.friend?.id ?? "")));
    if (rows.length === 0 || (named !== undefined && rows.length !== named.length)) return { status: "not_open" };
    // An open promise from an earlier day waits for the check-in (F7), where Did it another day and the rest are.
    if (bubble.day < today) return { status: "in_check_in" };
    const state = callOffState(bubble.day, today);
    if (state === "missed" && !countsAsBroken) return { status: "would_break" };
    for (const row of rows) {
      await db.query(
        "update bubble_members set state = $4 where bubble_id = $1 and user_id = $2 and friend_id is not distinct from $3::uuid",
        [bubble.id, userId, row.friend?.id ?? null, state],
      );
    }
    // Its reminder's pings go once nothing of it is open, kept here so Undo puts them back (specs/012-reminders).
    const reminder = await silencePromiseReminder(db, userId, now, bubble.id);
    const after = await reread(db, userId, bubble.id);
    const old = {
      rows: rows.map((r) => ({ friendId: r.friend?.id ?? null, state: r.state, doneOn: r.doneOn, starsEarned: null })),
      ...(reminder === null ? {} : { reminder }),
    };
    const change = await db.query<{ id: string }>(
      `insert into bubble_changes (user_id, bubble_id, kind, action_id, old, new, created_at)
       values ($1, $2, 'cancelled', $3, $4, $5, $6) returning id`,
      // Its day, for a rhythm nudge's back line ("Back: dinner called off") even if the rest of it moves later.
      [userId, bubble.id, actionId, old, { state, day: bubble.day, on: today, after: fingerprint(after) }, now],
    );
    return { status: "called_off", bubble: after, changeId: insertedId(change.rows), askToEnd: await askToEnd(db, userId, after) };
}

export function callOffStore(pool: pg.Pool): CallOffStore {
  return {
    callOff(userId, today, now, id, actionId, countsAsBroken, friendIds) {
      return inTransaction(pool, (db) => callOffIn(db, userId, today, now, id, actionId, countsAsBroken, friendIds));
    },
    friendCancelled(userId, today, now, id, friendId, arrivedOn = today ?? undefined) {
      return inTransaction(pool, async (db) => {
        // One keep at a time for you, before any row, as keeping takes it: a "Sam cancelled" renews Sam's rhythm.
        await db.query("select pg_advisory_xact_lock(hashtext('keep:' || $1))", [userId]);
        const bubble = await lockYours(db, userId, id);
        if (bubble === null) return { status: "not_found" };
        if (bubble.kind !== "promise") return { status: "not_open" };
        const row = bubble.rows.find((r) => r.friend?.id === friendId.toLowerCase());
        // Already so (a resend, even one arriving after its day ends at 3 AM): the same answer.
        if (row?.state === "friend_cancelled") return { status: "cancelled", bubble };
        if (today === null) return { status: "too_old" };
        if (bubble.day !== today) return { status: "not_its_day" };
        if (row === undefined || row.state !== "open") return { status: "no_friend" };
        // It renews Sam's rhythm as a catch-up would, once in a row (rules/rhythm.ts), read before it's written.
        await renewRhythms(db, userId, [friendId.toLowerCase()], today, "cancelled", arrivedOn ?? today, false, today);
        // No change row: Undo isn't offered for it, and it changes the bubble's fingerprint, so an Undo of something
        // earlier is too late after it.
        await db.query(
          "update bubble_members set state = 'friend_cancelled' where bubble_id = $1 and user_id = $2 and friend_id = $3",
          [bubble.id, userId, row.friend?.id],
        );
        // With nothing of it left open, its reminder's pings go, as for a call-off (specs/012-reminders).
        await silencePromiseReminder(db, userId, now, bubble.id);
        return { status: "cancelled", bubble: await reread(db, userId, bubble.id) };
      });
    },
  };
}
