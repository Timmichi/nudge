import type pg from "pg";
import { lockYours } from "./change.js";
import type { Timing } from "../../rules/part-of-day.js";
import { readBubble, type Db, type YourBubble } from "./read.js";
import { inTransaction } from "../../db.js";
import { addRows, reread } from "./store.js";
import { isAnothersDay } from "../regulars/same-day.js";
import { defaultChoice, promiseReminderOf, savePromiseReminder } from "../reminders/promise-reminder.js";

export type MadeUp =
  | { status: "new" | "again"; bubble: YourBubble }
  | { status: "not_found" }
  | { status: "past_day" | "not_missed" | "bad_request" }
  | { status: "nothing_to_make_up" | "id_taken" };

export interface NewDayStore {
  // Pick a new day: a new promise (the app's id) that makes up this one for the friends whose part didn't happen
  // (missed, cancelled by them, or called off) and isn't made up yet, with the same words, details, kind and place.
  // Each friend's part is made up once, so Sam's and later Priya's make-ups can both point at it. It counts as moved,
  // so no Kept your word bonus. Again with the same id: the promise already made. `now` is the moment (its first move),
  // on Next day's clock, so its 7 days count from the day it was picked there (main spec F4 "Making it up"). With
  // `friendIds`, only those friends' parts, each one that didn't happen and isn't made up yet (else not_missed); null
  // makes up every such part. bad_request: that day has another date of its repeat. `realNow` is the real moment, for
  // its reminder's pings, which ring at real moments.
  newDay(
    userId: string,
    today: string,
    now: Date,
    id: string,
    made: { id: string; day: string } & Timing,
    friendIds: string[] | null,
    realNow: Date,
  ): Promise<MadeUp>;
}

export function newDayStore(pool: pg.Pool): NewDayStore {
  return {
    newDay(userId, today, now, id, made, friendIds, realNow) {
      return inTransaction(pool, async (db) => {
        // One action at a time for you, so another date of its repeat can't move to that day meanwhile.
        await db.query("select pg_advisory_xact_lock(hashtext('keep:' || $1))", [userId]);
        const broken = await lockYours(db, userId, id);
        if (broken === null) return { status: "not_found" };
        // A resend: this promise's make-up with that id.
        const resent = await readBubble(db, userId, made.id);
        // A make-up deleted since is in Recently deleted, hidden everywhere (deleting it also cleared its link).
        if (resent?.deletedAt) return { status: "not_found" };
        if (resent !== null) return resent.makesUpForBubbleId === broken.id ? { status: "again", bubble: resent } : { status: "id_taken" };
        const madeUp = await madeUpParts(db, userId, broken.id);
        // The friends whose part didn't happen and isn't made up yet: broken, cancelled by them (and not gone to anyway),
        // or called off.
        const missedFriends = broken.rows.flatMap(({ friend, state, doneOn }) => {
          const didntHappen = state === "missed" || state === "cancelled" || (state === "friend_cancelled" && doneOn === null);
          return friend !== null && didntHappen && !madeUp.includes(friend.id) ? [friend.id] : [];
        });
        if (broken.kind !== "promise") return { status: "nothing_to_make_up" };
        if (friendIds !== null && !friendIds.every((f) => missedFriends.includes(f))) return { status: "not_missed" };
        if (missedFriends.length === 0) return { status: "nothing_to_make_up" };
        if (made.day < today) return { status: "past_day" };
        if (await isAnothersDay(db, userId, broken.id, made.day)) return { status: "bad_request" };
        const inserted = await db.query(
          `insert into bubbles (id, kind, text, details, counts_as, day, time, place, first_day, promised_counts_as,
                                moved_at, created_at, makes_up_for_bubble_id, part_of_day)
           select $1, 'promise', text, details, counts_as, $2, $3, place, $2, counts_as, $4, $4, id, $6 from bubbles where id = $5
           on conflict (id) do nothing`,
          [made.id, made.day, made.time, now, broken.id, made.partOfDay],
        );
        if (inserted.rowCount === 0) return { status: "id_taken" };
        await addRows(db, userId, made.id, friendIds === null ? missedFriends : [...new Set(friendIds)], today);
        // Its reminder at the default, as for every promise: on with a time or a part of the day, off with neither
        // (specs/012-reminders, spec 7).
        const reminder = await promiseReminderOf(db, userId, realNow, made, defaultChoice(made));
        if (reminder !== null) await savePromiseReminder(db, userId, realNow, { id: made.id, text: broken.text }, reminder);
        return { status: "new", bubble: await reread(db, userId, made.id) };
      });
    },
  };
}

// Whose parts of a promise are made up already: the friends on its make-ups not in Recently deleted.
export async function madeUpParts(db: Db, userId: string, bubbleId: string): Promise<string[]> {
  const parts = await db.query<{ friend: string }>(
    `select p.friend_id as friend from bubbles b join bubble_members p on p.bubble_id = b.id
     where b.makes_up_for_bubble_id = $2 and p.user_id = $1 and b.deleted_at is null and p.friend_id is not null`,
    [userId, bubbleId],
  );
  return parts.rows.map((r) => r.friend);
}
