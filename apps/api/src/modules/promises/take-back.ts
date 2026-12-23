import type pg from "pg";
import { inTransaction } from "../../db.js";
import { canUndo } from "../../rules/promises.js";
import { read, shown, type Reminder } from "../reminders/store.js";
import { lockWithFriends } from "./change.js";
import { hide } from "./deleted.js";
import { fingerprint, isBubbleId, readBubble, type Db, type YourBubble } from "./read.js";

// Taking back a promise just made (specs/012-reminders, "Also promise" and "Make this a promise instead"). Each promise
// made with POST /v1/bubbles keeps a bubble_changes row of kind promised: which reminder it replaced, if any, and how
// the promise stood. The row's own time is the server's, so the 10 seconds never depend on the phone's clock.

export type TakenBack = { status: "taken_back"; reminder: Reminder | null } | { status: "not_found" } | { status: "too_late" };

export interface TakeBackStore {
  // Moves a promise made at most about 10 s ago, and unchanged since, to Recently deleted, and brings back the reminder
  // it replaced, in one transaction. Already taken back: the same answer. `now` is the moment.
  takeBack(userId: string, now: Date, id: string): Promise<TakenBack>;
}

interface MadeRow {
  id: string;
  created_at: Date;
  undone_at: Date | null;
  reminderId: string | null;
  after: string;
  later: boolean;
}

// How a promise and its reminder stand. Any edit since moves one of the last-changed times, even one changed back; new
// pings alone move neither, so they're read too.
async function standing(db: Db, bubble: YourBubble): Promise<string> {
  const found = await db.query<{ stands: string }>(
    `select jsonb_build_array(b.updated_at, r.updated_at,
              (select jsonb_agg(jsonb_build_array(p.day, p.time) order by p.day, p.time)
               from reminder_pings p where p.reminder_id = r.id))::text as stands
     from bubbles b left join reminders r on r.promise_id = b.id where b.id = $1`,
    [bubble.id],
  );
  return JSON.stringify([fingerprint(bubble), found.rows[0]?.stands ?? null]);
}

// Keeps what taking it back needs. `reminderId`: the reminder the promise replaced. It has no nudge to go back to, so
// Undo (undo.ts) refuses this row.
export async function rememberMade(db: Db, userId: string, now: Date, bubble: YourBubble, reminderId: string | null): Promise<void> {
  await db.query(
    `insert into bubble_changes (user_id, bubble_id, kind, action_id, old, new, created_at)
     values ($1, $2, 'promised', gen_random_uuid(), $3, $4, $5)`,
    [userId, bubble.id, { reminderId }, { after: await standing(db, bubble) }, now],
  );
}

export function takeBackStore(pool: pg.Pool): TakeBackStore {
  return {
    takeBack(userId, now, id) {
      if (!isBubbleId(id)) return Promise.resolve({ status: "not_found" });
      return inTransaction(pool, async (db) => {
        // One keep, Undo or take-back at a time for you, as undo.ts takes it.
        await db.query("select pg_advisory_xact_lock(hashtext('keep:' || $1))", [userId]);
        await lockWithFriends(db, userId, id);
        const bubble = await readBubble(db, userId, id);
        if (bubble === null) return { status: "not_found" };
        const found = await db.query<MadeRow>(
          `select id, created_at, undone_at, old->>'reminderId' as "reminderId", new->>'after' as after,
                  exists (select 1 from bubble_changes l where l.bubble_id = c.bubble_id and l.id <> c.id
                          and l.undone_at is null) as later
           from bubble_changes c where bubble_id = $1 and user_id = $2 and kind = 'promised' and old ? 'reminderId'`,
          [bubble.id, userId],
        );
        const made = found.rows[0];
        if (bubble.deletedAt !== null) {
          // Taken back already: the same answer. Deleted some other way, it's hidden, as everywhere.
          if (made === undefined || made.undone_at === null) return { status: "not_found" };
          return { status: "taken_back", reminder: await yours(db, userId, made.reminderId) };
        }
        if (made === undefined || made.undone_at !== null) return { status: "too_late" };
        const unchanged = !made.later && made.after === (await standing(db, bubble));
        if (!canUndo(made.created_at, now, unchanged)) return { status: "too_late" };
        if (made.reminderId !== null) {
          // Only its deleted mark goes: its day, details, friend and pings (those already sent too) are as they were.
          const back = await db.query("update reminders set deleted_at = null where user_id = $1 and id = $2", [userId, made.reminderId]);
          // Deleted for good since: with nothing to bring back, the promise stays.
          if (back.rowCount === 0) return { status: "too_late" };
        }
        await hide(db, bubble.id, now);
        await db.query("update bubble_changes set undone_at = $2 where id = $1", [made.id, now]);
        return { status: "taken_back", reminder: await yours(db, userId, made.reminderId) };
      });
    },
  };
}

// The reminder it replaced, unless it's been deleted again since.
async function yours(db: Db, userId: string, reminderId: string | null): Promise<Reminder | null> {
  const reminder = reminderId === null ? null : await read(db, userId, reminderId);
  return reminder === null || reminder.deleted ? null : shown(reminder);
}
