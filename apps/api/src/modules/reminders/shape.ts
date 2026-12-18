// How a reminder reads, in SQL and in the API, in a file of its own so the promises module can read a promise's
// reminder without importing the reminders routes (which import the promises module).
import { z } from "zod";

// A clock time, HH:MM (24 hours), as a promise's time and a ping's.
export const Clock = z.string().regex(/^([01]\d|2[0-3]):[0-5]\d$/);
// A ping: a calendar date and a clock time in your time zone.
export const Ping = z.object({ day: z.iso.date(), time: Clock });

// A reminder's columns, from `reminders r`, its pings sent or not in order.
export const reminderColumns = `r.id, r.friend_id as "friendId", r.what, r.details, r.happens_on::text as "happensOn",
  r.day::text as day, r.promise_id as "promiseId", r.switched_off_at is null as on, r.done_at is not null as done,
  coalesce((select json_agg(json_build_object('day', p.day::text, 'time', to_char(p.time, 'HH24:MI'),
                                              'sent', p.sent_at is not null) order by p.day, p.time)
            from reminder_pings p where p.reminder_id = r.id), '[]') as pings`;

export const ReminderShape = z
  .object({
    id: z.string(),
    friendId: z.string().nullable(),
    what: z.string(),
    details: z.string(),
    happensOn: z.string().nullable(),
    day: z.string().nullable(),
    pings: z.array(z.object({ day: z.string(), time: z.string(), sent: z.boolean() })),
    promiseId: z.string().nullable(),
    on: z.boolean(),
    done: z.boolean(),
  })
  .meta({ id: "Reminder" });
