import type pg from "pg";
import { canUndo, type MemberState } from "../../rules/promises.js";
import { friendRhythms, lockYours, PROMISED_COLUMNS, setFriends, valuesOf, writeBubble } from "./change.js";
import { fingerprint, isBubbleId, type Db, type YourBubble } from "./read.js";
import { madeUpParts } from "./new-day.js";
import { inTransaction } from "../../db.js";
import { allYourFriends, reread } from "./store.js";
import { forgetStars, repayAfterUndo, weekParts } from "./star-events.js";
import { isAnothersDay } from "../regulars/same-day.js";
import { reopenIdeas } from "../nudges/ideas.js";
import { restoreRhythms, rhythmChangedSince, type RhythmBefore } from "../nudges/renew.js";
import { notDoneWithPromise, putPingsBack, type PingsBefore } from "../reminders/promise-reminder.js";

export type Undone = { status: "undone"; bubble: YourBubble } | { status: "not_found" } | { status: "too_late" };

export interface UndoStore {
  // Puts a move, call-off, done or Skip back as it was, the bonus, stars and catch-ups included, for about
  // 10 s after it and only while nothing has changed the bubble since. Already undone: answered as it is. `now` is the moment.
  undo(userId: string, now: Date, id: string, changeId: string): Promise<Undone>;
}

// What a change row keeps (bubble_changes.old and new): every bubble value it touched by column, who was on it, your
// rows' answers before; after it, the friends it caught up and the bubble's fingerprint.
export interface Before extends Record<string, unknown> {
  friendIds?: string[];
  promisedOn?: Record<string, string | null>;
  rows?: { friendId: string | null; state: MemberState; doneOn: string | null; starsEarned: number | null }[];
  // A keep's or catch-up's friends' rhythm and rhythm nudge as they were (F5).
  rhythm?: RhythmBefore[];
  // A one-tap promise's nudge as it was, by column, and its friends' last catch-up and rhythm due day then.
  nudge?: Record<string, unknown>;
  friends?: string;
  // The "Catch up with Leo" that took the promised one's place (nudges/due-bubble.ts), or null.
  dueBubble?: string | null;
  // Nudge's ideas for that friend, ended with it (nudges/ideas.ts).
  ideas?: string[];
  // A move's reminder: its pings not sent yet and its row on or off, before Move it too (specs/012-reminders).
  reminder?: PingsBefore;
}
export interface After {
  after?: string;
  caughtUp?: string[];
  // The day a keep or catch-up was done on.
  doneOn?: string;
  // A one-tap promise's last-changed time: any edit since, even one changed back, moves it.
  updatedAt?: string | null;
  // A keep that marked its reminder done (specs/012-reminders).
  reminderDone?: boolean;
}

// A friend's last catch-up, worked out again from the done rows left, so Undo never erases a later catch-up.
async function recatchUp(db: Db, userId: string, friendIds: string[]): Promise<void> {
  await db.query(
    `update friends f set last_caught_up_on = (select max(p.done_on) from bubble_members p
       where p.user_id = f.user_id and p.friend_id = f.id and p.state = 'done')
     where f.user_id = $1 and f.id = any($2::uuid[])`,
    [userId, friendIds],
  );
}

// A one-tap promise taken back (specs/011-one-tap-promise): the same nudge returns, every column the promise wrote
// put back and each row's promised_on with it. Nothing was earned, so nothing is paid back. False, and nothing
// written, once the promise was edited since (even back to how it was) or a catch-up with a friend on it renewed
// their rhythm since, or the "Catch up with Leo" that took its place was answered since.
async function unpromise(db: Db, userId: string, bubble: YourBubble, old: Before, updatedAt: string | null): Promise<boolean> {
  // A change row without the nudge as it was can't give it back.
  if (old.nudge === undefined) return false;
  const now = await db.query<{ updated_at: string }>("select updated_at::text from bubbles where id = $1", [bubble.id]);
  if (now.rows[0]?.updated_at !== updatedAt) return false;
  if ((await friendRhythms(db, userId, bubble)) !== old.friends) return false;
  if (old.dueBubble != null) {
    // The key goes from the bubble that took its place back to this one.
    const gone = await db.query<{ nudge_key: string }>(
      `delete from bubble_members p using bubbles b where b.id = p.bubble_id and p.bubble_id = $1 and p.user_id = $2
         and p.state = 'open' and b.kind = 'nudge' returning p.nudge_key`,
      [old.dueBubble, userId],
    );
    const key = gone.rows[0]?.nudge_key;
    if (key === undefined) return false;
    await db.query("update bubble_members set nudge_key = $3 where bubble_id = $1 and user_id = $2", [bubble.id, userId, key]);
  }
  await reopenIdeas(db, userId, old.ideas ?? []);
  const sets = PROMISED_COLUMNS.map((column) => `${column} = r.${column}`).join(", ");
  await db.query(`update bubbles b set ${sets} from jsonb_populate_record(null::bubbles, $2::jsonb) r where b.id = $1`, [
    bubble.id,
    old.nudge,
  ]);
  for (const [friendId, promisedOn] of Object.entries(old.promisedOn ?? {})) {
    await db.query(
      `update bubble_members set promised_on = $4
       where bubble_id = $1 and user_id = $2 and friend_id is not distinct from nullif($3, '')::uuid`,
      [bubble.id, userId, friendId, promisedOn],
    );
  }
  // A nudge has no reminder: the promise's goes with it (promising it again makes a new one).
  await db.query("delete from reminders where promise_id = $1 and user_id = $2", [bubble.id, userId]);
  return true;
}

export const undoStore = (pool: pg.Pool): UndoStore => ({
  undo: (userId, now, id, changeId) => inTransaction(pool, (db) => undoIn(db, userId, now, id, changeId)),
});

// The Undo, inside the caller's transaction (Undo of Stop repeating runs it too, regulars/stop.ts).
export async function undoIn(db: Db, userId: string, now: Date, id: string, changeId: string): Promise<Undone> {
  // One keep or Undo at a time for you, as keeping takes it, so a pay-once award is never lost between them.
  await db.query("select pg_advisory_xact_lock(hashtext('keep:' || $1))", [userId]);
  const bubble = await lockYours(db, userId, id);
  if (bubble === null || !isBubbleId(changeId)) return { status: "not_found" };
  const found = await db.query<{
    kind: string;
    old: Before;
    new: After;
    created_at: Date;
    undone_at: Date | null;
    later: boolean;
  }>(
    `select kind, old, new, created_at, undone_at,
            exists (select 1 from bubble_changes l where l.bubble_id = c.bubble_id and l.undone_at is null
                    and l.created_at > c.created_at) as later
     from bubble_changes c where c.id = $1 and c.bubble_id = $2 and c.user_id = $3`,
    [changeId, bubble.id, userId],
  );
  const change = found.rows[0];
  // A reroll has no Undo (specs/006-nudges 2c).
  if (change === undefined || change.kind === "rerolled") return { status: "not_found" };
  if (change.undone_at !== null) return { status: "undone", bubble };
  // Too late after about 10 s, or once anything (an edit, another answer) has changed the bubble since.
  // (A later change counts even if the bubble looks as it did: moved to Sunday, back, and to Sunday again.)
  const unchanged = change.new.after === fingerprint(bubble) && !change.later;
  if (!canUndo(change.created_at, now, unchanged)) return { status: "too_late" };
  if (change.kind === "promised") {
    const promised = await unpromise(db, userId, bubble, change.old, change.new.updatedAt ?? null);
    if (!promised) return { status: "too_late" };
    await db.query("update bubble_changes set undone_at = $2 where id = $1", [changeId, now]);
    return { status: "undone", bubble: await reread(db, userId, bubble.id) };
  }
  // A call-off whose part Pick a new day has made up stands: undoing it would leave both counting.
  const madeUp = await madeUpParts(db, userId, bubble.id);
  if (change.kind === "cancelled" && (change.old.rows ?? []).some((r) => madeUp.includes(r.friendId ?? ""))) {
    return { status: "too_late" };
  }
  const { friendIds } = change.old;
  // Anyone the move took off comes back; if one of them was deleted since, there's nobody to bring back.
  if (friendIds !== undefined && !(await allYourFriends(db, userId, friendIds))) return { status: "too_late" };
  // Another date of its repeat has moved to the day it came from.
  const { day } = change.old;
  if (typeof day === "string" && (await isAnothersDay(db, userId, bubble.id, day))) return { status: "too_late" };
  // A rhythm the catch-up renewed, changed since on the rhythm sheet, is a later change too (specs/006-nudges
  // "Any catch-up renews the rhythm").
  if (change.new.doneOn !== undefined && (await rhythmChangedSince(db, userId, change.old.rhythm ?? []))) {
    return { status: "too_late" };
  }
  await putBack(db, userId, bubble, { ...change, id: changeId }, now);
  await db.query("update bubble_changes set undone_at = $2 where id = $1", [changeId, now]);
  return { status: "undone", bubble: await reread(db, userId, bubble.id) };
}

// Puts a change back as it was: the bubble's own columns, its friends, your rows' answers and their stars, the
// catch-ups and rhythms it renewed, its reminder; then every row done after it this week pays again from what's left.
// The caller checks it may (Undo's window, the check-in's day not settled) and marks the change undone. Runs inside
// the caller's transaction, under the 'keep:' lock.
export async function putBack(
  db: Db,
  userId: string,
  bubble: YourBubble,
  change: { id: string; kind: string; old: Before; new: After; created_at: Date },
  now: Date,
): Promise<void> {
  const { rows, friendIds } = change.old;
  // Only the bubble's own columns are written back (writeBubble takes column names from this code only).
  const known = Object.keys(valuesOf(bubble));
  await writeBubble(db, bubble.id, Object.fromEntries(Object.entries(change.old).filter(([column]) => known.includes(column))));
  if (change.old.reminder !== undefined) await putPingsBack(db, userId, now, bubble.id, change.old.reminder);
  if (change.new.reminderDone === true) await notDoneWithPromise(db, userId, bubble.id, change.created_at);
  if (friendIds !== undefined && bubble.firstDay !== null) {
    await setFriends(db, userId, bubble, friendIds, bubble.firstDay);
    // Each back as they were promised, so the Kept your word bonus comes back with them.
    for (const [friendId, promisedOn] of Object.entries(change.old.promisedOn ?? {})) {
      await db.query(
        `update bubble_members set promised_on = $4
         where bubble_id = $1 and user_id = $2 and friend_id is not distinct from nullif($3, '')::uuid`,
        [bubble.id, userId, friendId, promisedOn],
      );
    }
  }
  // A keep's or catch-up's week, read before its rows leave the ledger, so the rows done after it this week can
  // be worked out again from what's left.
  const week = change.kind === "done" && change.new.doneOn !== undefined ? await weekParts(db, userId, change.new.doneOn) : null;
  for (const row of rows ?? []) {
    await db.query(
      `update bubble_members set state = $4, done_on = $5, stars_earned = $6
       where bubble_id = $1 and user_id = $2 and friend_id is not distinct from $3::uuid`,
      [bubble.id, userId, row.friendId, row.state, row.doneOn, row.starsEarned],
    );
    // Every change keeps a row as it was before anything was earned (starsEarned null): its stars leave the ledger.
    await forgetStars(db, { userId, bubbleId: bubble.id, friendId: row.friendId });
  }
  await recatchUp(db, userId, change.new.caughtUp ?? []);
  if (change.new.doneOn !== undefined) await restoreRhythms(db, userId, change, change.old.rhythm ?? []);
  // Every row done after it this week pays again from what's left: the meet-up after an undone text goes back
  // to 40, a call stopped by the week's 400 pays.
  if (week !== null) await repayAfterUndo(db, userId, week, (rows ?? []).map((r) => `${bubble.id} ${r.friendId?.toLowerCase() ?? ""}`));
}
