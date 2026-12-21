import type pg from "pg";
import { notToday } from "../../rules/rhythm.js";
import { nudgeHidden } from "../../rules/nudges.js";
import { stillOverdue } from "../../rules/today.js";
import { insertedId, knownAction, lockYours } from "../promises/change.js";
import { fingerprint, readBubble, type Db, type YourBubble } from "../promises/read.js";
import { inTransaction } from "../../db.js";
import { reread } from "../promises/store.js";

// Skip and Not today on a nudge from Nudge (specs/006-nudges, "The rules" and "The API"). Both are changes with Undo,
// like F4's moves: a bubble_changes row of kind skipped or not_today keeps what was before.
export type SkippedAnswer =
  | { status: "answered"; bubble: YourBubble; changeId: string }
  | { status: "not_found" | "bad_request" | "not_open" | "not_skippable" };
export type NotTodayAnswer =
  | { status: "answered"; bubble: YourBubble; changeId: string }
  | { status: "not_found" | "bad_request" | "not_open" | "not_rhythm" | "due_today" };

export interface NudgeAnswerStore {
  // Skip: a just-in-time or birthday nudge answered no, for good and at no cost. Never a rhythm nudge (it renews with
  // any catch-up, and Not today is its no) or a promise (that's Call it off). A resend with the same actionId changes
  // nothing. `now` is the moment, for Undo's window.
  skip(userId: string, today: string, now: Date, id: string, actionId: string): Promise<SkippedAnswer>;
  // Not today: a rhythm nudge goes to tomorrow's board (its `day`); its due day (`due_on`) never moves. Refused on
  // its due day; overdue, it can go again every day.
  notToday(userId: string, today: string, now: Date, id: string, actionId: string): Promise<NotTodayAnswer>;
}

type Kind = "skipped" | "not_today";

// A resend of an answer already made: the same change, or bad_request when that actionId was used for something else.
async function resent(
  db: Db,
  userId: string,
  id: string,
  actionId: string,
  kind: Kind,
): Promise<{ status: "answered"; bubble: YourBubble; changeId: string } | { status: "not_found" | "bad_request" } | null> {
  const known = await knownAction(db, userId, actionId);
  if (known === null) return null;
  if (known.kind !== kind || known.bubbleId !== id.toLowerCase()) return { status: "bad_request" };
  const again = await readBubble(db, userId, known.bubbleId);
  return again === null || again.deletedAt !== null ? { status: "not_found" } : { status: "answered", bubble: again, changeId: known.id };
}

async function recordChange(
  db: Db,
  userId: string,
  bubble: YourBubble,
  kind: Kind,
  actionId: string,
  old: Record<string, unknown>,
  now: Date,
): Promise<{ status: "answered"; bubble: YourBubble; changeId: string }> {
  const after = await reread(db, userId, bubble.id);
  const change = await db.query<{ id: string }>(
    `insert into bubble_changes (user_id, bubble_id, kind, action_id, old, new, created_at)
     values ($1, $2, $3, $4, $5, $6, $7) returning id`,
    [userId, bubble.id, kind, actionId, old, { after: fingerprint(after) }, now],
  );
  return { status: "answered", bubble: after, changeId: insertedId(change.rows) };
}

// Whether it's on no board today: from a later day (the job makes a day's nudges in the hour before 3 AM, Not today
// sends one to tomorrow), from an earlier day (it waits in the check-in, F7; not an overdue rhythm nudge, which stays:
// rules/today.ts stillOverdue), or hidden (a break, birthday nudges off: rules/nudges.ts nudgeHidden).
const offTheBoard = (bubble: YourBubble, today: string): boolean =>
  (bubble.day !== null && bubble.day !== today && !stillOverdue(bubble, today)) ||
  bubble.rows.some((r) => r.friend !== null && nudgeHidden(r.friend, bubble.nudgeType, today));

// One answer at a time for you, as keeping and Undo take it, so a resend that arrives while the first is still saving
// waits and finds it.
export const lockYou = (db: Db, userId: string) => db.query("select pg_advisory_xact_lock(hashtext('keep:' || $1))", [userId]);

// Skip, inside the caller's transaction ("Remind me instead" runs it with making the reminder).
export async function skipIn(db: Db, userId: string, today: string, now: Date, id: string, actionId: string): Promise<SkippedAnswer> {
    await lockYou(db, userId);
    const known = await resent(db, userId, id, actionId, "skipped");
    if (known !== null) return known;
    const bubble = await lockYours(db, userId, id);
    if (bubble === null) return { status: "not_found" };
    if (bubble.kind !== "nudge" || bubble.nudgeType === "rhythm") return { status: "not_skippable" };
    const rows = bubble.rows.filter((r) => r.state === "open");
    if (rows.length === 0 || offTheBoard(bubble, today)) return { status: "not_open" };
    // Only the rows read (a friend in Recently deleted keeps theirs), so Undo puts back all it changed.
    for (const row of rows) {
      await db.query(
        "update bubble_members set state = 'skipped' where bubble_id = $1 and user_id = $2 and friend_id is not distinct from $3::uuid",
        [bubble.id, userId, row.friend?.id ?? null],
      );
    }
    const old = { rows: rows.map((r) => ({ friendId: r.friend?.id ?? null, state: r.state, doneOn: r.doneOn, starsEarned: null })) };
    return recordChange(db, userId, bubble, "skipped", actionId, old, now);
}

export function nudgeAnswerStore(pool: pg.Pool): NudgeAnswerStore {
  return {
    skip(userId, today, now, id, actionId) {
      return inTransaction(pool, (db) => skipIn(db, userId, today, now, id, actionId));
    },
    notToday(userId, today, now, id, actionId) {
      return inTransaction(pool, async (db) => {
        await lockYou(db, userId);
        const known = await resent(db, userId, id, actionId, "not_today");
        if (known !== null) return known;
        const bubble = await lockYours(db, userId, id);
        if (bubble === null) return { status: "not_found" };
        if (bubble.kind !== "nudge" || bubble.nudgeType !== "rhythm" || bubble.dueOn == null) return { status: "not_rhythm" };
        // Already sent to a later board, or for a friend on a break: it isn't on today's to send.
        if (bubble.state !== "open" || offTheBoard(bubble, today)) return { status: "not_open" };
        const tomorrow = notToday(bubble.dueOn, today);
        if (tomorrow === null) return { status: "due_today" };
        await db.query("update bubbles set day = $2 where id = $1", [bubble.id, tomorrow]);
        return recordChange(db, userId, bubble, "not_today", actionId, { day: bubble.day }, now);
      });
    },
  };
}
