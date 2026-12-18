// "Make it a reminder instead" (specs/012-reminders, spec 8 and "Smaller rules"; plan.md "Changed"): before its day, a
// promise is called off, which never counts against you, and becomes a reminder for its first friend on the same day,
// in one transaction. The reminder keeps the promise's pings still to come; with none, 9 AM on its day.
import type pg from "pg";
import { inTransaction } from "../../db.js";
import type { Ping } from "../../rules/reminders.js";
import { callOffIn } from "../promises/call-off.js";
import { readBubble, type YourBubble } from "../promises/read.js";
import { promisePingsToCome, whatOf } from "./promise-reminder.js";
import { addPings, read, shown, type Reminder } from "./store.js";

export type MadeReminder =
  | { status: "made"; bubble: YourBubble; reminder: Reminder }
  | { status: "not_found" }
  // As for a call-off: nothing open on it, on its day (it would break), or from an earlier day (the check-in's).
  | { status: "not_open" | "would_break" | "in_check_in" | "bad_request" };

export interface MakeReminderStore {
  // `today` is your Nudge day, `now` the moment. A resend with the same actionId answers what the first made.
  makeReminder(userId: string, today: string, now: Date, id: string, actionId: string): Promise<MadeReminder>;
}

export function makeReminderStore(pool: pg.Pool): MakeReminderStore {
  return {
    makeReminder(userId, today, now, id, actionId) {
      return inTransaction(pool, async (db) => {
        await db.query("select pg_advisory_xact_lock(hashtext('keep:' || $1))", [userId]);
        const known = await db.query<{ id: string }>("select id from reminders where user_id = $1 and action_id = $2", [
          userId,
          actionId,
        ]);
        const knownId = known.rows[0]?.id;
        if (knownId !== undefined) {
          const reminder = await read(db, userId, knownId);
          const bubble = await readBubble(db, userId, id);
          if (reminder === null || reminder.deleted || bubble === null) return { status: "not_found" };
          return { status: "made", bubble, reminder: shown(reminder) };
        }
        // Read before the call-off takes them away.
        const toCome = await promisePingsToCome(db, userId, now, id);
        const calledOff = await callOffIn(db, userId, today, now, id, actionId, false);
        if (calledOff.status !== "called_off") return calledOff;
        const promise = calledOff.bubble;
        if (promise.day === null) throw new Error("a promise called off has no day");
        const pings: Ping[] = toCome.length > 0 ? toCome : [{ day: promise.day, time: "09:00" }];
        const friendId = promise.rows.find((r) => r.friend !== null)?.friend?.id ?? null;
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
