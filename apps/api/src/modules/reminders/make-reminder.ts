// "Make it a reminder instead" (specs/012-reminders, spec 8 and "Smaller rules"; plan.md "Changed"): before its day, a
// promise is called off, which never counts against you, and becomes a reminder for its first friend still open on it,
// on the same day, in one transaction. The reminder keeps the promise's pings still to come; with none, one at its time
// if it has one still to come, and otherwise none: a reminder pings only when it has a time (Tim, 2026-12-22).
import type pg from "pg";
import { inTransaction } from "../../db.js";
import { allToCome, promiseMoment, type Ping } from "../../rules/reminders.js";
import { callOffIn } from "../promises/call-off.js";
import { isBubbleId, readBubble, type YourBubble } from "../promises/read.js";
import { promisePingsToCome, whatOf } from "./promise-reminder.js";
import { addPings, read, shown, type Reminder } from "./store.js";

export type MadeReminder =
  | { status: "made"; bubble: YourBubble; reminder: Reminder }
  | { status: "not_found" }
  // As for a call-off: nothing open on it, on its day (it would break), or from an earlier day (the check-in's).
  | { status: "not_open" | "would_break" | "in_check_in" | "bad_request" };

export interface MakeReminderStore {
  // `today` is your Nudge day, `now` the moment. A resend with the same actionId answers what the first made.
  makeReminder(userId: string, timeZone: string, today: string, now: Date, id: string, actionId: string): Promise<MadeReminder>;
}

export function makeReminderStore(pool: pg.Pool): MakeReminderStore {
  return {
    makeReminder(userId, timeZone, today, now, id, actionId) {
      if (!isBubbleId(id)) return Promise.resolve({ status: "not_found" });
      return inTransaction(pool, async (db) => {
        await db.query("select pg_advisory_xact_lock(hashtext('keep:' || $1))", [userId]);
        const known = await db.query<{ id: string }>("select id from reminders where user_id = $1 and action_id = $2", [
          userId,
          actionId,
        ]);
        const knownId = known.rows[0]?.id;
        if (knownId !== undefined) {
          // The call-off's own resend checks it's for this promise (400 if not) and still there (404 if not).
          const again = await callOffIn(db, userId, today, now, id, actionId, false);
          if (again.status !== "called_off") return again;
          const reminder = await read(db, userId, knownId);
          if (reminder === null || reminder.deleted) return { status: "not_found" };
          return { status: "made", bubble: again.bubble, reminder: shown(reminder) };
        }
        // Read before the call-off takes them away: its pings to come, and its first friend still open on it.
        const toCome = await promisePingsToCome(db, userId, now, id);
        const before = await readBubble(db, userId, id);
        const friendId = before?.rows.find((r) => r.state === "open" && r.friend !== null)?.friend?.id ?? null;
        const calledOff = await callOffIn(db, userId, today, now, id, actionId, false);
        if (calledOff.status !== "called_off") return calledOff;
        const promise = calledOff.bubble;
        if (promise.day === null) throw new Error("a promise called off has no day");
        const at = promise.time === null ? [] : [promiseMoment(promise.day, promise.time)];
        const pings: Ping[] = toCome.length > 0 ? toCome : at.filter((ping) => allToCome(timeZone, [ping], now));
        const made = await db.query<{ id: string }>(
          `insert into reminders (user_id, friend_id, what, details, happens_on, day, action_id)
           values ($1, $2, $3, $4, $5, $5, $6) returning id`,
          [userId, friendId, whatOf(promise.text), promise.details, promise.day, actionId],
        );
        const reminderId = made.rows[0]?.id;
        if (reminderId === undefined) throw new Error("making the reminder returned no row");
        await addPings(db, reminderId, pings);
        const reminder = await read(db, userId, reminderId);
        if (reminder === null) throw new Error("the reminder just made can't be read");
        return { status: "made", bubble: promise, reminder: shown(reminder) };
      });
    },
  };
}
