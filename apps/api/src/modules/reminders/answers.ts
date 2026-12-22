// Answering a reminder from the tray (specs/012-reminders, spec 4 and 5): done, not done, New day and Undo. Each acts at
// once and keeps what it replaced in reminders.undo, so Undo within 10 seconds puts the reminder back as it was.
import type pg from "pg";
import { inTransaction } from "../../db.js";
import { dayAt } from "../../rules/day.js";
import { UNDO_SECONDS } from "../../rules/promises.js";
import { allToCome, newDayPing, type Ping } from "../../rules/reminders.js";
import { addPings, read, shown, type Db, type Reminder } from "./store.js";

// What an answer replaced: the reminder's done, day and WHEN IT HAPPENS, and its pings not sent yet.
interface Undo {
  actionId: string;
  // When the answer was made (ISO), for the 10 seconds.
  at: string;
  // When Undo gave it back (ISO); null until then.
  undoneAt: string | null;
  // Set by a change or a delete since (store.ts): Undo would put back what that change replaced.
  ended?: true;
  old: { doneAt: string | null; day: string | null; happensOn: string | null; pings: Ping[] };
}

export type Answered = { status: "answered"; reminder: Reminder } | { status: "not_found" };
export type NewDayAnswered = Answered | { status: "past_day" | "past_ping" };
export type Undone = Answered | { status: "nothing_to_undo" | "too_late" };

export interface ReminderAnswers {
  // Ticks it: done, out of the tray, no more pings. Already done: stays done.
  done(userId: string, now: Date, id: string, actionId: string): Promise<Answered>;
  // Un-ticks it, any time (a swipe on a done one in the tray): back with the others, and its pings still to come ring.
  // Not done: stays not done.
  notDone(userId: string, now: Date, id: string, actionId: string): Promise<Answered>;
  // Moves it to `day` with one ping that day at 9 AM (WHEN IT HAPPENS moves with it); null is No day yet: no pings,
  // no day.
  newDay(userId: string, timeZone: string, now: Date, id: string, actionId: string, day: string | null): Promise<NewDayAnswered>;
  // Gives back the answer made with `actionId`, within 10 seconds, if it's the reminder's latest.
  undo(userId: string, now: Date, id: string, actionId: string): Promise<Undone>;
}

interface Locked {
  reminder: Reminder;
  undo: Undo | null;
  doneAt: Date | null;
}

// Your reminder, locked for the answer, with its undo and when it was done; null when it isn't yours or is deleted.
async function locked(db: Db, userId: string, id: string): Promise<Locked | null> {
  const found = await read(db, userId, id, true);
  if (found === null || found.deleted) return null;
  const extra = await db.query<{ undo: Undo | null; done_at: Date | null }>(
    "select undo, done_at from reminders where id = $1",
    [id],
  );
  return { reminder: shown(found), undo: extra.rows[0]?.undo ?? null, doneAt: extra.rows[0]?.done_at ?? null };
}

async function answered(db: Db, userId: string, id: string): Promise<Answered> {
  const reminder = await read(db, userId, id);
  if (reminder === null) throw new Error("a reminder just answered can't be read");
  return { status: "answered", reminder: shown(reminder) };
}

const toCome = (reminder: Reminder): Ping[] => reminder.pings.filter((p) => !p.sent).map(({ day, time }) => ({ day, time }));

function undoOf(found: Locked, actionId: string, now: Date): Undo {
  const { reminder, doneAt } = found;
  const old = { doneAt: doneAt?.toISOString() ?? null, day: reminder.day, happensOn: reminder.happensOn, pings: toCome(reminder) };
  return { actionId, at: now.toISOString(), undoneAt: null, old };
}

// Replaces the pings not sent yet with `pings`.
async function replacePings(db: Db, id: string, pings: Ping[]): Promise<void> {
  await db.query("delete from reminder_pings where reminder_id = $1 and sent_at is null", [id]);
  await addPings(db, id, pings);
}

export function createReminderAnswers(pool: pg.Pool): ReminderAnswers {
  return {
    done(userId, now, id, actionId) {
      return inTransaction(pool, async (db) => {
        const found = await locked(db, userId, id);
        if (found === null) return { status: "not_found" };
        if (found.undo?.actionId === actionId) return { status: "answered", reminder: found.reminder };
        // Already done (ticked on another phone): kept done, and this tick's Undo un-ticks it, back in the tray as this
        // phone showed it.
        const undo = undoOf(found, actionId, now);
        await db.query("update reminders set done_at = coalesce(done_at, $2), undo = $3 where id = $1", [
          id,
          now,
          { ...undo, old: { ...undo.old, doneAt: null } },
        ]);
        return answered(db, userId, id);
      });
    },

    notDone(userId, now, id, actionId) {
      return inTransaction(pool, async (db) => {
        const found = await locked(db, userId, id);
        if (found === null) return { status: "not_found" };
        if (found.undo?.actionId === actionId) return { status: "answered", reminder: found.reminder };
        await db.query("update reminders set done_at = null, undo = $2 where id = $1", [id, undoOf(found, actionId, now)]);
        return answered(db, userId, id);
      });
    },

    newDay(userId, timeZone, now, id, actionId, day) {
      return inTransaction(pool, async (db) => {
        const found = await locked(db, userId, id);
        if (found === null) return { status: "not_found" };
        if (found.undo?.actionId === actionId) return { status: "answered", reminder: found.reminder };
        const pings = day === null ? [] : [newDayPing(day)];
        if (day !== null && day < dayAt(timeZone, now).date) return { status: "past_day" };
        if (!allToCome(timeZone, pings, now)) return { status: "past_ping" };
        const undo = undoOf(found, actionId, now);
        await replacePings(db, id, pings);
        await db.query(
          `update reminders set day = $2, happens_on = case when $2::date is null or happens_on is null then null else $2::date end,
             undo = $3
           where id = $1`,
          [id, day, undo],
        );
        return answered(db, userId, id);
      });
    },

    undo(userId, now, id, actionId) {
      return inTransaction(pool, async (db) => {
        const found = await locked(db, userId, id);
        if (found === null) return { status: "not_found" };
        const { undo } = found;
        if (undo?.actionId !== actionId) return { status: "nothing_to_undo" };
        if (undo.undoneAt !== null) return { status: "answered", reminder: found.reminder };
        if (undo.ended === true) return { status: "nothing_to_undo" };
        if (now.getTime() - Date.parse(undo.at) > UNDO_SECONDS * 1000) return { status: "too_late" };
        await replacePings(db, id, undo.old.pings);
        await db.query("update reminders set done_at = $2, day = $3, happens_on = $4, undo = $5 where id = $1", [
          id,
          undo.old.doneAt,
          undo.old.day,
          undo.old.happensOn,
          { ...undo, undoneAt: now.toISOString() },
        ]);
        return answered(db, userId, id);
      });
    },
  };
}
