// A promise's own reminder (specs/012-reminders, "Every promise reminds you"; plan.md "Changed"): made with the promise,
// in its transaction: by POST /v1/bubbles, promising a nudge, and Pick a new day's make-up. A make-up from the check-in
// ("Did it another day") is kept the moment it's made, so it has nothing to remind; a regular promise's comes with F12
// (spec, "Not in this spec"). It shows only as the bell and the Remind me row (decision 2), so it has no friend of its
// own: the promise names who it's with.
import { allToCome, defaultPromisePings, reminderDay, shiftPings, type Ping } from "../../rules/reminders.js";
import { addPings, unique, type Db } from "./store.js";

// What the Remind me row says when the promise is made: left out, the default; `on: false`, switched off; or pings.
export interface ReminderChoice {
  on: boolean;
  // null: the default.
  pings: Ping[] | null;
}

export const DEFAULT_CHOICE: ReminderChoice = { on: true, pings: null };

// A reminder's WHAT holds 140 code points (the reminders_what check); a promise's title can be up to 160 (rules/title.ts).
const WHAT_MAX_CODE_POINTS = 140;
const graphemes = new Intl.Segmenter("en", { granularity: "grapheme" });

// A promise's title as its reminder's WHAT: whole characters, up to what a WHAT holds. Only a title of many emoji is
// longer; the ping reads the promise's own title.
export function whatOf(title: string): string {
  let what = "";
  for (const { segment } of graphemes.segment(title)) {
    if (Array.from(what + segment).length > WHAT_MAX_CODE_POINTS) break;
    what += segment;
  }
  return what;
}

export interface PromiseReminder {
  pings: Ping[];
  on: boolean;
}

// The promise's pings: the ones sent, or the default for its day and time. With the row on, a sent ping not still to
// come is refused (null); switched off, such a ping is left out, since it can never come (from the Claude review on
// #583). The row starts off with no ping to come (the default has passed, spec "Smaller rules").
export async function promiseReminderOf(
  db: Db,
  userId: string,
  now: Date,
  promise: { day: string; time: string | null },
  choice: ReminderChoice,
): Promise<PromiseReminder | null> {
  const timeZone = await timeZoneOf(db, userId);
  const asked = unique(choice.pings ?? defaultPromisePings(timeZone, now, promise));
  if (choice.on && choice.pings !== null && !allToCome(timeZone, asked, now)) return null;
  const pings = choice.on ? asked : asked.filter((ping) => allToCome(timeZone, [ping], now));
  return { pings, on: choice.on && pings.length > 0 };
}

// Saves a promise's reminder. A promise has at most one: a second is never made (the unique promise_id).
export async function savePromiseReminder(
  db: Db,
  userId: string,
  now: Date,
  promise: { id: string; text: string },
  reminder: PromiseReminder,
): Promise<void> {
  const inserted = await db.query<{ id: string }>(
    `insert into reminders (user_id, what, promise_id, switched_off_at, day, action_id)
     values ($1, $2, $3, $4, $5, gen_random_uuid())
     on conflict (promise_id) do nothing returning id`,
    [userId, whatOf(promise.text), promise.id, reminder.on ? null : now, reminderDay(null, reminder.pings)],
  );
  const id = inserted.rows[0]?.id;
  if (id !== undefined) await addPings(db, id, reminder.pings);
}

// A promise's reminder still to ping (not done, not deleted) and its pings not sent yet; null when it has none.
async function toPing(db: Db, userId: string, promiseId: string): Promise<{ id: string; pings: Ping[] } | null> {
  const found = await db.query<{ id: string; pings: Ping[] }>(
    `select r.id, coalesce((select json_agg(json_build_object('day', p.day::text, 'time', to_char(p.time, 'HH24:MI'))
                                            order by p.day, p.time)
                            from reminder_pings p where p.reminder_id = r.id and p.sent_at is null), '[]') as pings
     from reminders r where r.promise_id = $1 and r.user_id = $2 and r.deleted_at is null and r.done_at is null`,
    [promiseId, userId],
  );
  return found.rows[0] ?? null;
}

// Replaces a reminder's pings not sent yet, and works its day out again from them.
async function replacePings(db: Db, reminderId: string, pings: Ping[]): Promise<void> {
  await db.query("delete from reminder_pings where reminder_id = $1 and sent_at is null", [reminderId]);
  await addPings(db, reminderId, pings);
  await db.query("update reminders set day = $2 where id = $1", [reminderId, reminderDay(null, pings)]);
}

// "Move your reminder too?" Move it too (spec acceptance): every ping not sent yet shifted by as much as the promise
// moved (rules/reminders.ts shiftPings); one that would then be in the past is dropped. Answers the pings it replaced,
// for Undo; null when there was nothing to move.
export async function movePromiseReminder(
  db: Db,
  userId: string,
  now: Date,
  promiseId: string,
  from: { day: string; time: string | null },
  to: { day: string; time: string | null },
): Promise<Ping[] | null> {
  const reminder = await toPing(db, userId, promiseId);
  if (reminder === null || reminder.pings.length === 0) return null;
  const timeZone = await timeZoneOf(db, userId);
  const moved = shiftPings(reminder.pings, from, to).filter((ping) => allToCome(timeZone, [ping], now));
  await replacePings(db, reminder.id, unique(moved));
  return reminder.pings;
}

// Undo of a move: the pings it replaced, back. A reminder done or deleted since is left as it is.
export async function putPingsBack(db: Db, userId: string, promiseId: string, pings: Ping[]): Promise<void> {
  const reminder = await toPing(db, userId, promiseId);
  if (reminder !== null) await replacePings(db, reminder.id, pings);
}

async function timeZoneOf(db: Db, userId: string): Promise<string> {
  const found = await db.query<{ time_zone: string }>("select time_zone from users where id = $1", [userId]);
  const timeZone = found.rows[0]?.time_zone;
  if (timeZone === undefined) throw new Error("a promise's reminder needs your account");
  return timeZone;
}
