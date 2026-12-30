import type pg from "pg";
import { nudgeHidden } from "../../rules/nudges.js";
import { staysOnToday } from "../../rules/today.js";
import { insertedId, knownAction, lockYours } from "../promises/change.js";
import { answerable, fingerprint, isBubbleId, readBubble, type Db, type YourBubble } from "../promises/read.js";
import { inTransaction } from "../../db.js";
import { reread } from "../promises/store.js";

// Skip on a nudge from Nudge (specs/006-nudges, "The rules" and "The API"), a change with Undo, like F4's moves: a
// bubble_changes row of kind skipped keeps what was before. Going: Not today, which the TestFlight app still asks for.
export type SkippedAnswer =
  | { status: "answered"; bubble: YourBubble; changeId: string }
  | { status: "not_found" | "bad_request" | "not_open" | "not_skippable" };
export type NotTodayAnswer = { status: "not_found" | "not_open" | "not_rhythm" | "due_today" };

export interface NudgeAnswerStore {
  // Skip: a just-in-time or birthday nudge answered no, for good and at no cost. Never a rhythm nudge (any
  // catch-up ends it) or a promise (that's Call it off). A resend with the same actionId changes
  // nothing. `today` is the day you tapped it, `now` the moment it got here, for Undo's window.
  // null: too long ago (too_old, unless it's a resend).
  skip(userId: string, today: string | null, now: Date, id: string, actionId: string): Promise<SkippedAnswer | { status: "too_old" }>;
  // Why a bubble can't go to tomorrow: "Catch up with Leo" comes on the due day, so it's always due_today.
  notToday(userId: string, id: string): Promise<NotTodayAnswer>;
}

// A resend of an answer already made: the same change, or bad_request when that actionId was used for something else.
async function resent(
  db: Db,
  userId: string,
  id: string,
  actionId: string,
): Promise<{ status: "answered"; bubble: YourBubble; changeId: string } | { status: "not_found" | "bad_request" } | null> {
  const known = await knownAction(db, userId, actionId);
  if (known === null) return null;
  if (known.kind !== "skipped" || known.bubbleId !== id.toLowerCase()) return { status: "bad_request" };
  const again = await readBubble(db, userId, known.bubbleId);
  return again === null || again.deletedAt !== null ? { status: "not_found" } : { status: "answered", bubble: again, changeId: known.id };
}

async function recordChange(
  db: Db,
  userId: string,
  bubble: YourBubble,
  actionId: string,
  old: Record<string, unknown>,
  now: Date,
): Promise<{ status: "answered"; bubble: YourBubble; changeId: string }> {
  const after = await reread(db, userId, bubble.id);
  const change = await db.query<{ id: string }>(
    `insert into bubble_changes (user_id, bubble_id, kind, action_id, old, new, created_at)
     values ($1, $2, 'skipped', $3, $4, $5, $6) returning id`,
    [userId, bubble.id, actionId, old, { after: fingerprint(after) }, now],
  );
  return { status: "answered", bubble: after, changeId: insertedId(change.rows) };
}

// Whether it's on no board today: from a later day (the job makes a day's nudges in the hour before 3 AM), from an
// earlier day (not a late rhythm nudge, which stays: rules/today.ts staysOnToday), or hidden (a break, birthday nudges
// off: rules/nudges.ts nudgeHidden).
const offTheBoard = (bubble: YourBubble, today: string): boolean =>
  (bubble.day !== null && bubble.day !== today && !staysOnToday(bubble, today)) ||
  bubble.rows.some((r) => r.friend !== null && nudgeHidden(r.friend, bubble.nudgeType, today));

// One answer at a time for you, as keeping and Undo take it, so a resend that arrives while the first is still saving
// waits and finds it.
export const lockYou = (db: Db, userId: string) => db.query("select pg_advisory_xact_lock(hashtext('keep:' || $1))", [userId]);

// Skip, inside the caller's transaction ("Remind me instead" runs it with making the reminder).
export async function skipIn(db: Db, userId: string, today: string, now: Date, id: string, actionId: string): Promise<SkippedAnswer> {
    await lockYou(db, userId);
    const known = await resent(db, userId, id, actionId);
    if (known !== null) return known;
    const bubble = await lockYours(db, userId, id);
    if (bubble === null) return { status: "not_found" };
    if (bubble.kind !== "nudge" || bubble.nudgeType === "rhythm") return { status: "not_skippable" };
    const rows = bubble.rows.filter((r) => answerable(bubble, r, today));
    if (rows.length === 0 || offTheBoard(bubble, today)) return { status: "not_open" };
    // Only the rows read (a friend in Recently deleted keeps theirs), so Undo puts back all it changed.
    for (const row of rows) {
      await db.query(
        "update bubble_members set state = 'skipped' where bubble_id = $1 and user_id = $2 and friend_id is not distinct from $3::uuid",
        [bubble.id, userId, row.friend?.id ?? null],
      );
    }
    const old = { rows: rows.map((r) => ({ friendId: r.friend?.id ?? null, state: r.state, doneOn: r.doneOn, starsEarned: null })) };
    return recordChange(db, userId, bubble, actionId, old, now);
}

export function nudgeAnswerStore(pool: pg.Pool): NudgeAnswerStore {
  return {
    skip(userId, today, now, id, actionId) {
      return inTransaction(pool, async (db) => {
        if (today !== null) return skipIn(db, userId, today, now, id, actionId);
        await lockYou(db, userId);
        return (await resent(db, userId, id, actionId)) ?? { status: "too_old" };
      });
    },
    async notToday(userId, id) {
      const bubble = isBubbleId(id) ? await readBubble(pool, userId, id) : null;
      if (bubble === null || bubble.deletedAt !== null) return { status: "not_found" };
      if (bubble.kind !== "nudge" || bubble.nudgeType !== "rhythm") return { status: "not_rhythm" };
      return { status: bubble.state === "open" ? "due_today" : "not_open" };
    },
  };
}
