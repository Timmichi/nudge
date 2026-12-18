// A promise's own reminder (specs/012-reminders, "Every promise reminds you"; plan.md "Changed"): made with the promise,
// in its transaction: by POST /v1/bubbles, promising a nudge, and Pick a new day's make-up. A make-up from the check-in
// ("Did it another day") is kept the moment it's made, so it has nothing to remind; a regular promise's comes with F12
// (spec, "Not in this spec"). It shows only as the bell and the Remind me row (decision 2), so it has no friend of its
// own: the promise names who it's with.
import { allToCome, defaultPromisePings, reminderDay, type Ping } from "../../rules/reminders.js";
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

async function timeZoneOf(db: Db, userId: string): Promise<string> {
  const found = await db.query<{ time_zone: string }>("select time_zone from users where id = $1", [userId]);
  const timeZone = found.rows[0]?.time_zone;
  if (timeZone === undefined) throw new Error("a promise's reminder needs your account");
  return timeZone;
}
