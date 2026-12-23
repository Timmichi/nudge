// reminders.undo (specs/012-reminders): what a reminder's last answer replaced (done, not done, New day), or its last
// change sent with an actionId, so Undo within 10 seconds puts the reminder back as it was.
import type { Ping } from "../../rules/reminders.js";
import type { Db, Reminder } from "./store.js";

// What was replaced: the reminder's done, day and WHEN IT HAPPENS, and its pings not sent yet.
export interface Undo {
  actionId: string;
  // When the answer was made (ISO), for the 10 seconds.
  at: string;
  // When Undo gave it back (ISO); null until then.
  undoneAt: string | null;
  // Set by a change without an actionId or a delete since (store.ts): Undo would put back what that replaced.
  ended?: true;
  // Done with its promise (kept, or "Mark it done too" from older app builds): never in the tray, so not under Done.
  withPromise?: true;
  // When it last moved to a later day (ISO), by New day or by a change (store.ts); every answer keeps it. The pings sent
  // before it no longer count as the reminder's (shape.ts).
  movedAt?: string | undefined;
  old: { doneAt: string | null; day: string | null; happensOn: string | null; pings: Ping[]; movedAt?: string | undefined };
}

export interface LastUndo {
  undo: Undo | null;
  doneAt: Date | null;
}

// A reminder's undo, and when it was done.
export async function lastUndo(db: Db, id: string): Promise<LastUndo> {
  const found = await db.query<LastUndo>('select undo, done_at as "doneAt" from reminders where id = $1', [id]);
  return found.rows[0] ?? { undo: null, doneAt: null };
}

// What an answer or a change made now with `actionId` replaces.
export function undoOf(reminder: Pick<Reminder, "day" | "happensOn" | "pings">, last: LastUndo, actionId: string, now: Date): Undo {
  const movedAt = last.undo?.movedAt;
  const old = {
    doneAt: last.doneAt?.toISOString() ?? null,
    day: reminder.day,
    happensOn: reminder.happensOn,
    pings: reminder.pings.filter((p) => !p.sent).map(({ day, time }) => ({ day, time })),
    movedAt,
  };
  return { actionId, at: now.toISOString(), undoneAt: null, movedAt, old };
}
