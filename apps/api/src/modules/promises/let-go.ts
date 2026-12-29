import type pg from "pg";
import { inTransaction } from "../../db.js";
import { silencePromiseReminder } from "../reminders/promise-reminder.js";
import { insertedId, knownAction, lockYours } from "./change.js";
import { ANSWER_DAYS } from "../../rules/late.js";
import { addDays } from "../../rules/today.js";
import { fingerprint, readBubble, type Db, type YourBubble, type YourRow } from "./read.js";
import { reread } from "./store.js";

export type LetGo =
  | { status: "let_go"; bubble: YourBubble; changeId: string }
  | { status: "not_found" }
  // not_missed: its day hasn't passed, so it's Call it off instead. not_open: kept, cancelled or let go already.
  | { status: "not_missed" | "not_open" | "bad_request" | "too_old" };

export interface LetGoStore {
  // Let it go (specs/008-stars-streak "Being late"): a promise whose day has passed ends as a miss, and the flame,
  // counted from it (modules/streak/count.ts), goes out today. A resend with the same actionId changes nothing.
  // `today` is the day you tapped it; null when that's too long ago (too_old, unless it's a resend).
  letGo(userId: string, today: string | null, now: Date, id: string, actionId: string): Promise<LetGo>;
}

// Whether you've already said no to it for this friend: Let it go, a No in the old check-in, or a call-off on its own day.
export async function isAnswered(db: Db, userId: string, bubbleId: string, friendId: string | null): Promise<boolean> {
  const answered = await db.query(
    `select 1 from bubble_changes where bubble_id = $1 and user_id = $2 and undone_at is null
       and (kind in ('missed', 'let_go') or (kind = 'cancelled' and new->>'state' = 'missed'))
       and old->'rows' @> $3::jsonb limit 1`,
    [bubbleId, userId, JSON.stringify([{ friendId }])],
  );
  return answered.rowCount !== 0;
}

// After 6 days the miss is final and any catch-up since its day ended it: nothing left to let go of.
async function isOver(db: Db, userId: string, day: string, today: string, friendIds: string[]): Promise<boolean> {
  if (day >= addDays(today, -ANSWER_DAYS)) return false;
  const late = await db.query(
    "select 1 from friends where user_id = $1 and id = any($2::uuid[]) and (last_caught_up_on is null or last_caught_up_on < $3::date)",
    [userId, friendIds, day],
  );
  return late.rowCount === 0;
}

// Inside the caller's transaction, under the 'keep:' lock (the check-in's Let it go runs it too).
export async function letGoIn(db: Db, userId: string, today: string | null, now: Date, id: string, actionId: string): Promise<LetGo> {
  const known = await knownAction(db, userId, actionId);
  if (known !== null) {
    if (known.kind !== "let_go" || known.bubbleId !== id.toLowerCase()) return { status: "bad_request" };
    const again = await readBubble(db, userId, known.bubbleId);
    if (again === null || again.deletedAt !== null) return { status: "not_found" };
    return { status: "let_go", bubble: again, changeId: known.id };
  }
  if (today === null) return { status: "too_old" };
  const bubble = await lockYours(db, userId, id);
  if (bubble === null) return { status: "not_found" };
  if (bubble.kind !== "promise" || bubble.day === null) return { status: "not_open" };
  if (bubble.day >= today) return { status: "not_missed" };
  // Missed without an answer: the old check-in closed its day before anyone said.
  const waiting: YourRow[] = [];
  for (const row of bubble.rows) {
    if (row.state === "open" || (row.state === "missed" && !(await isAnswered(db, userId, bubble.id, row.friend?.id ?? null)))) waiting.push(row);
  }
  const friendIds = waiting.flatMap((r) => (r.friend === null ? [] : [r.friend.id]));
  if (friendIds.length === 0 || (await isOver(db, userId, bubble.day, today, friendIds))) return { status: "not_open" };
  // Only the friends read: one in Recently deleted keeps theirs, so Undo puts back all it changed.
  await db.query("update bubble_members set state = 'missed' where bubble_id = $1 and user_id = $2 and friend_id = any($3::uuid[])", [
    bubble.id,
    userId,
    friendIds,
  ]);
  const reminder = await silencePromiseReminder(db, userId, now, bubble.id);
  const after = await reread(db, userId, bubble.id);
  const old = {
    rows: waiting.map((r) => ({ friendId: r.friend?.id ?? null, state: r.state, doneOn: r.doneOn, starsEarned: null })),
    ...(reminder === null ? {} : { reminder }),
  };
  const change = await db.query<{ id: string }>(
    `insert into bubble_changes (user_id, bubble_id, kind, action_id, old, new, created_at)
     values ($1, $2, 'let_go', $3, $4, $5, $6) returning id`,
    [userId, bubble.id, actionId, old, { on: today, after: fingerprint(after) }, now],
  );
  return { status: "let_go", bubble: after, changeId: insertedId(change.rows) };
}

export const letGoStore = (pool: pg.Pool): LetGoStore => ({
  letGo: (userId, today, now, id, actionId) =>
    inTransaction(pool, async (db) => {
      await db.query("select pg_advisory_xact_lock(hashtext('keep:' || $1))", [userId]);
      return letGoIn(db, userId, today, now, id, actionId);
    }),
});
