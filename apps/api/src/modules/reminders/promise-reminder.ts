// A promise's own reminder (specs/012-reminders, "A promise with a time reminds you"; plan.md "Changed"): made with the promise,
// in its transaction: by POST /v1/bubbles, promising a nudge, and Pick a new day's make-up. A make-up from the check-in
// ("Did it another day") is kept the moment it's made, so it has nothing to remind; each date of a repeating promise gets
// one from its repeat's Remind me (specs/016-repeats, 11). It shows only as the bell and the Remind me row (decision 2), so it has no friend of its
// own: the promise names who it's with.
import { dayAt } from "../../rules/day.js";
import type { Tap } from "../../rules/late.js";
import type { Timing } from "../../rules/part-of-day.js";
import {
  allToCome,
  byDefault,
  defaultPromisePings,
  reminderDay,
  remindsByDefault,
  shiftPings,
  timesByHand,
  type Ping,
} from "../../rules/reminders.js";
import { addPings, unique, type Db, type SavedPing } from "./store.js";

// What the Remind me row says when the promise is made: left out, the default; `on: false`, switched off; or pings.
export interface ReminderChoice {
  on: boolean;
  // null: the default.
  pings: Ping[] | null;
}

// The row as it starts with nothing said: on at the default pings with a time or a part of the day, off with neither (Tim,
// 2026-12-21).
export const defaultChoice = (promise: Timing): ReminderChoice => ({
  on: remindsByDefault(promise),
  pings: null,
});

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
  // Switched away from how the row starts for the promise's time or part of the day (on with one, off with neither): the
  // user's own choice, which a change of either never overwrites (Tim, 2026-12-21).
  byHand: boolean;
}

// The promise's pings: the ones sent, or the default for its day and timing. With the row on, a sent ping not still to
// come is refused (null); switched off, such a ping is left out, since it can never come (from the Claude review on
// #583). The row starts off with no ping to come (the default has passed, spec "Smaller rules"). `tappedAt` is when you
// chose them: one still to come then and passed since is left out too, and a promise whose day has passed gets no default.
export async function promiseReminderOf(
  db: Db,
  userId: string,
  now: Date,
  promise: { day: string } & Timing,
  choice: ReminderChoice,
  tappedAt: Date = now,
): Promise<PromiseReminder | null> {
  const timeZone = await timeZoneOf(db, userId);
  const passed = promise.day < dayAt(timeZone, now).date;
  const asked = unique(choice.pings ?? (passed ? [] : defaultPromisePings(timeZone, now, promise)));
  if (choice.on && choice.pings !== null && !allToCome(timeZone, asked, tappedAt)) return null;
  const pings = asked.filter((ping) => allToCome(timeZone, [ping], now));
  return { pings, on: choice.on && pings.length > 0, byHand: choice.on !== remindsByDefault(promise) };
}

// Whether a promise's day ended between your tap and now: nothing new pings about it.
const endedSince = (timeZone: string, now: Date, day: string, tappedOn: string): boolean =>
  day >= tappedOn && day < dayAt(timeZone, now).date;

// Saves a promise's reminder. A promise has at most one: a second is never made (the unique promise_id).
export async function savePromiseReminder(
  db: Db,
  userId: string,
  now: Date,
  promise: { id: string; text: string },
  reminder: PromiseReminder,
): Promise<void> {
  const inserted = await db.query<{ id: string }>(
    // Made at `now`, the moment its default pings were worked out from (byDefault reads it back).
    `insert into reminders (user_id, what, promise_id, switched_off_at, switched_by_hand, day, action_id, created_at)
     values ($1, $2, $3, $4, $5, $6, gen_random_uuid(), $7)
     on conflict (promise_id) do nothing returning id`,
    [userId, whatOf(promise.text), promise.id, reminder.on ? null : now, reminder.byHand, reminderDay(null, reminder.pings), now],
  );
  const id = inserted.rows[0]?.id;
  if (id !== undefined) await addPings(db, id, reminder.pings);
}

// A promise's reminder still to ping (not done, not deleted): whether it's on and switched by hand, when it was made, and
// its pings, sent or not.
interface ToPing {
  id: string;
  on: boolean;
  byHand: boolean;
  madeAt: Date;
  pings: SavedPing[];
}
async function toPing(db: Db, userId: string, promiseId: string): Promise<ToPing | null> {
  const found = await db.query<ToPing>(
    `select r.id, r.switched_off_at is null as on, r.switched_by_hand as "byHand", r.created_at as "madeAt",
            coalesce((select json_agg(json_build_object('day', p.day::text, 'time', to_char(p.time, 'HH24:MI'),
                                                        'sent', p.sent_at is not null) order by p.day, p.time)
                      from reminder_pings p where p.reminder_id = r.id), '[]') as pings
     from reminders r where r.promise_id = $1 and r.user_id = $2 and r.deleted_at is null and r.done_at is null`,
    [promiseId, userId],
  );
  return found.rows[0] ?? null;
}

const notSent = (pings: SavedPing[]): Ping[] => pings.filter((p) => !p.sent).map(({ day, time }) => ({ day, time }));

// What a move replaced: the pings not sent yet, and whether the row was on.
export interface PingsBefore {
  pings: Ping[];
  on: boolean;
}

// Replaces a reminder's pings not sent yet with those still to come, works its day out again from all its pings, and
// switches the row on as `on` says, or off with no ping still to come (as a new promise's row starts, spec "Smaller
// rules").
async function replacePings(db: Db, userId: string, now: Date, reminder: { id: string; pings: SavedPing[] }, pings: Ping[], on: boolean) {
  const timeZone = await timeZoneOf(db, userId);
  const toCome = unique(pings).filter((ping) => allToCome(timeZone, [ping], now));
  const sent = reminder.pings.filter((p) => p.sent).map(({ day, time }) => ({ day, time }));
  await db.query("delete from reminder_pings where reminder_id = $1 and sent_at is null", [reminder.id]);
  await addPings(db, reminder.id, toCome);
  await db.query(
    // It ends the reminder's own Undo (reminders/answers.ts), which would put back what this replaced.
    `update reminders set day = $2, switched_off_at = case when $3 then null else coalesce(switched_off_at, $4) end,
       undo = undo || '{"ended": true}'
     where id = $1`,
    [reminder.id, reminderDay(null, [...sent, ...toCome]), on && toCome.length > 0, now],
  );
}

// "Move your reminder too?" Move it too (spec acceptance): every ping not sent yet shifted by as much as the promise
// moved (rules/reminders.ts shiftPings). One that changes between a time, a part of the day and neither, or to another part,
// gets the default pings for its new moment instead, there being no "as much" between them, and its row turns on with a
// time or a part and off with neither (Tim, 2026-12-21), unless it was switched by hand; a row with a ping picked by hand
// is left as it is. One that keeps its part and moves to another day gets that day's default too, while nobody picked its
// pings: 5 PM again, where "an hour from now" would have been carried along. A ping then in the past is dropped. Answers
// what it replaced, for Undo; null when there was nothing to move.
export async function movePromiseReminder(
  db: Db,
  userId: string,
  now: Date,
  promiseId: string,
  from: { day: string } & Timing,
  to: { day: string } & Timing,
  tappedOn?: string,
): Promise<PingsBefore | null> {
  const reminder = await toPing(db, userId, promiseId);
  if (reminder === null) return null;
  const before = notSent(reminder.pings);
  const hasPart = from.partOfDay !== null || to.partOfDay !== null;
  if (before.length === 0 && !hasPart) return null;
  const timeZone = await timeZoneOf(db, userId);
  const isDefault = !timesByHand(timeZone, reminder.madeAt, from, reminder.pings);
  const staysAlike = (from.time === null) === (to.time === null) && from.partOfDay === to.partOfDay;
  if (staysAlike && !(hasPart && isDefault)) {
    if (before.length === 0) return null;
    await replacePings(db, userId, now, reminder, shiftPings(before, from, to), reminder.on);
    return { pings: before, on: reminder.on };
  }
  if (!isDefault) return null;
  const on = reminder.byHand ? reminder.on : remindsByDefault(to);
  const ended = tappedOn !== undefined && endedSince(timeZone, now, to.day, tappedOn);
  await replacePings(db, userId, now, reminder, ended ? [] : defaultPromisePings(timeZone, now, to), on);
  // Its defaults were worked out now, so the next change can tell they're not yours ("an hour from now": byDefault).
  await db.query("update reminders set created_at = $2 where id = $1", [reminder.id, now]);
  return { pings: before, on: reminder.on };
}

// A repeat's Remind me changed, on one of its dates (specs/016-repeats, 11): its pings not sent yet are the repeat's own,
// or the default (null), and its switch is the repeat's. One that has already pinged gets the default it was made with,
// so switching off and on never pings it again ("an hour from now").
export async function remindAgain(
  db: Db,
  userId: string,
  now: Date,
  promise: { id: string; day: string } & Timing,
  { on, pings }: ReminderChoice,
): Promise<void> {
  const reminder = await toPing(db, userId, promise.id);
  if (reminder === null) return;
  const madeAt = reminder.pings.some((ping) => ping.sent) ? reminder.madeAt : now;
  await replacePings(db, userId, now, reminder, pings ?? defaultPromisePings(await timeZoneOf(db, userId), madeAt, promise), on);
  await db.query("update reminders set switched_by_hand = $2 where id = $1", [reminder.id, on !== remindsByDefault(promise)]);
}

// Switched on with no ping still to come, a row holding only its default (kept for switching on, or made once the
// default had passed) gets the default for now: 9 AM, or an hour from now once that has passed (Tim, 2026-12-21).
// With none for now, or the promise's day over since the tap, the default as you tapped, whose pings have passed.
// null when a ping is still to come or none is kept, one was picked by hand, or that default is none too.
export async function defaultsToSwitchOn(
  db: Db,
  userId: string,
  timeZone: string,
  now: Date,
  promiseId: string,
  tap: Tap,
): Promise<Ping[] | null> {
  const reminder = await toPing(db, userId, promiseId);
  const found = await db.query<{ day: string } & Timing>(
    `select day::text, to_char(time, 'HH24:MI') as time, part_of_day as "partOfDay" from bubbles where id = $1`,
    [promiseId],
  );
  const promise = found.rows[0];
  if (reminder === null || promise === undefined) return null;
  const before = notSent(reminder.pings);
  // None kept (each sent, or none made): nothing to bring up to date.
  if (before.length === 0 || before.some((ping) => allToCome(timeZone, [ping], now))) return null;
  if (!byDefault(timeZone, reminder.madeAt, promise, before)) return null;
  const fresh = endedSince(timeZone, now, promise.day, tap.tappedOn) ? [] : defaultPromisePings(timeZone, now, promise);
  const pings = fresh.length > 0 ? fresh : defaultPromisePings(timeZone, tap.at, promise);
  return pings.length === 0 ? null : pings;
}

// Undo of a move: the pings it replaced, back, those still to come; and the row on or off as it was. A reminder done or
// deleted since is left as it is.
export async function putPingsBack(db: Db, userId: string, now: Date, promiseId: string, before: PingsBefore): Promise<void> {
  const reminder = await toPing(db, userId, promiseId);
  if (reminder !== null) await replacePings(db, userId, now, reminder, before.pings, before.on);
}

// Whether every part of yours on a promise is answered (kept, called off, missed): nothing left to remind you of.
async function settled(db: Db, userId: string, promiseId: string): Promise<boolean> {
  const open = await db.query("select 1 from bubble_members where bubble_id = $1 and user_id = $2 and state = 'open'", [
    promiseId,
    userId,
  ]);
  return open.rowCount === 0;
}

// Kept: once nothing of the promise is open, its pings are done too, quietly, ping still to come or not (Tim,
// 2026-12-22: a promise's pings are notifications on the promise, so finishing it stops them; nothing is asked). Answers
// whether it was marked, for Undo.
export async function doneWithPromise(db: Db, userId: string, now: Date, promiseId: string): Promise<boolean> {
  const reminder = await toPing(db, userId, promiseId);
  if (reminder === null || !(await settled(db, userId, promiseId))) return false;
  // It ends the reminder's own Undo, which would un-tick it. Never in the tray, it isn't listed under its Done.
  await db.query(
    `update reminders set done_at = $2, undo = coalesce(undo, '{}') || '{"ended": true, "withPromise": true}' where id = $1`,
    [reminder.id, now],
  );
  return true;
}

// Undo of the keep that marked it done at `doneAt`: a reminder ticked again or deleted since is left as it is.
export async function notDoneWithPromise(db: Db, userId: string, promiseId: string, doneAt: Date): Promise<void> {
  await db.query(
    "update reminders set done_at = null where promise_id = $1 and user_id = $2 and done_at = $3 and deleted_at is null",
    [promiseId, userId, doneAt],
  );
}

// Called off (plan.md "Changed"): once nothing of the promise is open, its pings not sent yet go, and its row is off.
// Answers what it replaced, kept in the call-off's change row so Undo puts it back (putPingsBack); null when nothing
// went.
export async function silencePromiseReminder(db: Db, userId: string, now: Date, promiseId: string): Promise<PingsBefore | null> {
  const reminder = await toPing(db, userId, promiseId);
  const before = reminder === null ? [] : notSent(reminder.pings);
  if (reminder === null || before.length === 0 || !(await settled(db, userId, promiseId))) return null;
  await replacePings(db, userId, now, reminder, [], false);
  return { pings: before, on: reminder.on };
}

// The promise's reminder's pings still to come, when it's on; [] when it's off or has none.
export async function promisePingsToCome(db: Db, userId: string, now: Date, promiseId: string): Promise<Ping[]> {
  const reminder = await toPing(db, userId, promiseId);
  if (reminder === null || !reminder.on) return [];
  const timeZone = await timeZoneOf(db, userId);
  return notSent(reminder.pings).filter((ping) => allToCome(timeZone, [ping], now));
}

async function timeZoneOf(db: Db, userId: string): Promise<string> {
  const found = await db.query<{ time_zone: string }>("select time_zone from users where id = $1", [userId]);
  const timeZone = found.rows[0]?.time_zone;
  if (timeZone === undefined) throw new Error("a promise's reminder needs your account");
  return timeZone;
}
