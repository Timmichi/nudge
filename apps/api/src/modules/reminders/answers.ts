// Answering a reminder from the tray (specs/012-reminders, spec 4 and 5): done, not done, New day and Undo. Each acts at
// once and keeps what it replaced in reminders.undo, so Undo within 10 seconds puts the reminder back as it was.
import type pg from "pg";
import { inTransaction } from "../../db.js";
import { dayAt } from "../../rules/day.js";
import { UNDO_SECONDS } from "../../rules/promises.js";
import { movedLater, movedPings, type Ping } from "../../rules/reminders.js";
import { datesBetween } from "../../rules/repeats.js";
import { addPings, read, shown, unique, type Db, type Reminder, type StoredReminder } from "./store.js";
import { lastUndo, undoOf, type LastUndo } from "./undo.js";

export type Answered = { status: "answered"; reminder: Reminder } | { status: "not_found" };
// One date of a repeat: bad_request for No day yet, same_rule_day for a day that is another of its dates.
export type NewDayAnswered = Answered | { status: "past_day" | "past_ping" | "bad_request" | "same_rule_day" };
export type Undone = Answered | { status: "nothing_to_undo" | "too_late" };

export interface ReminderAnswers {
  // Ticks it: done, under the tray's Done (not `withPromise`, done with its promise), no more pings. Already done:
  // stays done.
  done(userId: string, now: Date, id: string, actionId: string, withPromise?: boolean): Promise<Answered>;
  // Un-ticks it, any time (a swipe on a done one in the tray): back with the others, and its pings still to come ring.
  // One whose time came while it was done isn't sent late. Not done: stays not done.
  notDone(userId: string, now: Date, id: string, actionId: string): Promise<Answered>;
  // Moves it to `day`, as its WHEN IT HAPPENS, and its pings with it, each as early as before (those that would be in
  // the past are left off; with none it waits in the tray on that day); null is No day yet: no pings, no day. One date
  // of a repeat has no WHEN IT HAPPENS, only its day.
  newDay(userId: string, timeZone: string, now: Date, id: string, actionId: string, day: string | null, today?: string): Promise<NewDayAnswered>;
  // Gives back the answer or the change made with `actionId`, within 10 seconds, if it's the reminder's latest.
  undo(userId: string, now: Date, id: string, actionId: string): Promise<Undone>;
}

interface Locked extends LastUndo {
  reminder: Reminder;
  // Its repeat and the date it was made for.
  regular: StoredReminder["regular"];
  regularDay: string | null;
}

// Your reminder, locked for the answer, with its undo and when it was done; null when it isn't yours or is deleted.
async function locked(db: Db, userId: string, id: string): Promise<Locked | null> {
  const found = await read(db, userId, id, true);
  if (found === null || found.deleted) return null;
  return { reminder: shown(found), regular: found.regular, regularDay: found.regularDay, ...(await lastUndo(db, id)) };
}

async function answered(db: Db, userId: string, id: string): Promise<Answered> {
  const reminder = await read(db, userId, id);
  if (reminder === null) throw new Error("a reminder just answered can't be read");
  return { status: "answered", reminder: shown(reminder) };
}

// Whether `day` is another date of this one's repeat: one it names, made yet or not (one you deleted can be restored),
// or one that another of its dates was moved to.
async function anothersDay(db: Db, { reminder, regular, regularDay }: Locked, day: string): Promise<boolean> {
  if (regular === null || day === regularDay) return false;
  if (datesBetween(regular, day, day).length > 0) return true;
  const moved = await db.query("select 1 from reminders where regular_id = $1 and id <> $2 and day = $3 and deleted_at is null", [
    regular.id,
    reminder.id,
    day,
  ]);
  return moved.rows.length > 0;
}

// Replaces the pings not sent yet with `pings`.
async function replacePings(db: Db, id: string, pings: Ping[]): Promise<void> {
  await db.query("delete from reminder_pings where reminder_id = $1 and sent_at is null", [id]);
  await addPings(db, id, pings);
}

export function createReminderAnswers(pool: pg.Pool): ReminderAnswers {
  return {
    done(userId, now, id, actionId, withPromise = false) {
      return inTransaction(pool, async (db) => {
        const found = await locked(db, userId, id);
        if (found === null) return { status: "not_found" };
        if (found.undo?.actionId === actionId) return { status: "answered", reminder: found.reminder };
        // Already done (ticked on another phone): kept done, and this tick's Undo un-ticks it, back in the tray as this
        // phone showed it.
        const undo = undoOf(found.reminder, found, actionId, now);
        await db.query("update reminders set done_at = coalesce(done_at, $2), undo = $3 where id = $1", [
          id,
          now,
          { ...undo, old: { ...undo.old, doneAt: null }, ...(withPromise ? { withPromise: true } : {}) },
        ]);
        return answered(db, userId, id);
      });
    },

    notDone(userId, now, id, actionId) {
      return inTransaction(pool, async (db) => {
        const found = await locked(db, userId, id);
        if (found === null) return { status: "not_found" };
        if (found.undo?.actionId === actionId) return { status: "answered", reminder: found.reminder };
        // A ping whose time came while it was done is gone by: marked as sent, so the job never sends it late (it
        // sends up to an hour late), and Undo, ticking it again, doesn't put it back to come.
        const skipped = await db.query<Ping>(
          `update reminder_pings p set sent_at = $3 from users u
           where p.reminder_id = $1 and u.id = $4 and p.sent_at is null
             and ((p.day + p.time) at time zone u.time_zone) > $2 and ((p.day + p.time) at time zone u.time_zone) <= $3
           returning p.day::text as day, to_char(p.time, 'HH24:MI') as time`,
          [id, found.doneAt, now, userId],
        );
        const gone = new Set(skipped.rows.map((p) => `${p.day} ${p.time}`));
        const undo = undoOf(found.reminder, found, actionId, now);
        const old = { ...undo.old, pings: undo.old.pings.filter((p) => !gone.has(`${p.day} ${p.time}`)) };
        await db.query("update reminders set done_at = null, undo = $2 where id = $1", [id, { ...undo, old }]);
        return answered(db, userId, id);
      });
    },

    newDay(userId, timeZone, now, id, actionId, day, today = dayAt(timeZone, now).date) {
      return inTransaction(pool, async (db) => {
        const found = await locked(db, userId, id);
        if (found === null) return { status: "not_found" };
        if (found.undo?.actionId === actionId) return { status: "answered", reminder: found.reminder };
        if (day !== null && day < today) return { status: "past_day" };
        if (found.regularDay !== null && day === null) return { status: "bad_request" };
        if (day !== null && (await anothersDay(db, found, day))) return { status: "same_rule_day" };
        const from = found.reminder.day;
        const all = found.reminder.pings.map(({ day: on, time }) => ({ day: on, time }));
        const pings = day === null || from === null ? [] : unique(movedPings(timeZone, now, all, from, day));
        const undo = undoOf(found.reminder, found, actionId, now);
        await replacePings(db, id, pings);
        await db.query(
          `update reminders set day = $2, happens_on = case when regular_day is null then $2::date end, undo = $3
           where id = $1`,
          [id, day, movedLater(from, day) ? { ...undo, movedAt: now.toISOString() } : undo],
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
          { ...undo, undoneAt: now.toISOString(), movedAt: undo.old.movedAt },
        ]);
        return answered(db, userId, id);
      });
    },
  };
}
