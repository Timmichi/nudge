// Reminders' rules (specs/012-reminders, spec.md and plan.md "API"): the default pings of a reminder and of a promise,
// a reminder's day, the tray, "Still need it?", New day's dates and shifting pings when a promise moves. Pure: every
// rule takes the time zone and the moment it runs at. Pings ring at real moments, so these read the real day, never
// staging's pretend days (Next day).
//
// A ping is a calendar date and a clock time in the owner's current time zone (reminder_pings), never the Nudge day:
// a promise at 12:30 AM on its Monday is Tuesday 12:30 AM on the calendar, so its hour-before ping is Monday 11:30 PM.
import { DAY_ENDS_AT, dayAt, dayOrderTime } from "./day.js";
import { partEnds, partTime, type Timing } from "./part-of-day.js";
import { addDays, dayNumber } from "./today.js";

export interface Ping {
  // The calendar date (YYYY-MM-DD) and clock time (HH:MM) on the owner's clock.
  day: string;
  time: string;
}

// A ping asked for with no time is at 9 AM (F11), as is one-tap Remind me and a promise with no time.
export const MORNING = "09:00";
// "Still need it?" from the 3rd day after a reminder's day.
export const LATE_FROM = 3;
// A promise more than this many days ahead also pings a week before.
export const WEEK = 7;

const minutesOf = (time: string): number => Number(time.slice(0, 2)) * 60 + Number(time.slice(3, 5));
const clockOf = (minutes: number): string =>
  `${String(Math.floor(minutes / 60)).padStart(2, "0")}:${String(minutes % 60).padStart(2, "0")}`;

// The calendar date and clock time (to the minute) of a moment in a time zone.
export function localAt(timeZone: string, moment: Date): Ping {
  const parts = new Intl.DateTimeFormat("en-CA", {
    timeZone,
    year: "numeric",
    month: "2-digit",
    day: "2-digit",
    hour: "2-digit",
    minute: "2-digit",
    hourCycle: "h23",
  }).formatToParts(moment);
  const part = (type: string): string => parts.find((p) => p.type === type)?.value ?? "";
  return { day: `${part("year")}-${part("month")}-${part("day")}`, time: `${part("hour")}:${part("minute")}` };
}

// The moment a calendar date and clock time happen in a time zone; a time that happens twice (1:30 AM on a fall-back
// night), one of the two. A time the clock skips (2:30 AM on a spring-forward night) is an hour on (3:30 AM): the ping
// still comes.
export function momentOf(timeZone: string, ping: Ping): Date {
  const wall = Date.parse(`${ping.day}T${ping.time}:00Z`);
  const offsetAt = (moment: number): number => {
    const local = localAt(timeZone, new Date(moment));
    return Date.parse(`${local.day}T${local.time}:00Z`) - moment;
  };
  // Twice: the offset at the first guess can differ from the offset at the answer across a change.
  const first = wall - offsetAt(wall);
  const second = wall - offsetAt(first);
  const reads = localAt(timeZone, new Date(second));
  if (reads.day === ping.day && reads.time === ping.time) return new Date(second);
  // A skipped time: of the two guesses, one reads an hour early and one an hour late; the late one.
  return new Date(Math.max(first, second));
}

const isAfter = (timeZone: string, ping: Ping, now: Date): boolean => momentOf(timeZone, ping).getTime() > now.getTime();

// An hour from now, on the clock, rounded up to the minute (F11: "an hour from now if 9 AM has passed").
export function anHourFromNow(timeZone: string, now: Date): Ping {
  const minute = 60_000;
  return localAt(timeZone, new Date(Math.ceil((now.getTime() + 60 * minute) / minute) * minute));
}

// The ping, or an hour from now if its moment has passed.
const orAnHourFromNow = (timeZone: string, ping: Ping, now: Date): Ping =>
  isAfter(timeZone, ping, now) ? ping : anHourFromNow(timeZone, now);

// The calendar moment of a promise's day and time: a time before 3 AM is on the calendar day after its day.
export function promiseMoment(day: string, time: string): Ping {
  return minutesOf(dayOrderTime(time)) >= 24 * 60 ? { day: addDays(day, 1), time } : { day, time };
}

// The ping an hour before a moment, in real time (on a daylight-saving night, 3:30 AM's hour before is 1:30 AM).
function hourBefore(timeZone: string, ping: Ping): Ping {
  return localAt(timeZone, new Date(momentOf(timeZone, ping).getTime() - 60 * 60_000));
}

// A reminder's default pings (design A): a reminder pings only when it has a time (Tim, 2026-12-22), so WHEN IT HAPPENS
// with no time has none: it waits in the tray on its day. A time is that day at it (the day picked, else WHEN IT
// HAPPENS, else today); a ping asked for on a day with no time ("ping me Friday"), and one-tap Remind me with neither,
// are at 9 AM. Either way an hour from now once that has passed.
export function defaultReminderPings(
  timeZone: string,
  now: Date,
  card: { day?: string | undefined; time?: string | undefined; happensOn?: string | undefined },
): Ping[] {
  if (card.happensOn !== undefined && card.day === undefined && card.time === undefined) return [];
  // Today is the Nudge day the app shows (at 1 AM, still yesterday), as for a promise.
  const day = card.day ?? card.happensOn ?? dayAt(timeZone, now).date;
  return [orAnHourFromNow(timeZone, { day, time: card.time ?? MORNING }, now)];
}

// A promise's default Remind me (spec, "A promise with a time reminds you", and "Smaller rules"): an hour before its time, or
// 9 AM on its day with no time. More than 7 days ahead: 7 days before at 9 AM and that morning (9 AM, or an hour before
// its time if that is earlier). Once the default has passed: with no time, an hour from now; with a time, at its time;
// past that too, none (the row starts off). A part of the day reminds at its own time instead (9 AM, 1 PM, 5 PM). `day` is
// the promise's Nudge day.
export function defaultPromisePings(timeZone: string, now: Date, promise: { day: string } & Timing): Ping[] {
  const today = dayAt(timeZone, now).date;
  if (promise.partOfDay !== null) {
    const ping = { day: promise.day, time: partTime(promise.partOfDay) };
    if (dayNumber(promise.day) - dayNumber(today) > WEEK) return [{ day: addDays(promise.day, -WEEK), time: MORNING }, ping];
    if (isAfter(timeZone, ping, now)) return [ping];
    // Gone by: an hour from now while that part lasts, but never once the promise's day is over.
    const later = anHourFromNow(timeZone, now);
    return isAfter(timeZone, partEnds(promise.day, promise.partOfDay), now) && pingNudgeDay(later) === promise.day ? [later] : [];
  }
  const at = promise.time === null ? null : promiseMoment(promise.day, promise.time);
  const morning: Ping = { day: promise.day, time: MORNING };
  if (dayNumber(promise.day) - dayNumber(today) > WEEK) {
    const before = at === null ? null : hourBefore(timeZone, at);
    const early = before !== null && momentOf(timeZone, before) < momentOf(timeZone, morning);
    return [{ day: addDays(promise.day, -WEEK), time: MORNING }, early ? before : morning];
  }
  if (at === null) return [orAnHourFromNow(timeZone, morning, now)];
  const before = hourBefore(timeZone, at);
  if (isAfter(timeZone, before, now)) return [before];
  return isAfter(timeZone, at, now) ? [at] : [];
}

// Whether a promise's reminder starts on (Tim, 2026-12-21): with a time or a part of the day, yes; with neither it starts
// off, keeping its default pings for when it's switched on.
export const remindsByDefault = (promise: Timing): boolean => promise.time !== null || promise.partOfDay !== null;

// Whether every ping is one the default made for a promise's day and time when its reminder was made at `madeAt`, or
// would make for it at any moment (an hour before its time or the time; its part's own time; 9 AM on its day with
// neither). Any other was picked by hand: code leaves those as they are (Tim, 2026-12-21).
export function byDefault(timeZone: string, madeAt: Date, promise: { day: string } & Timing, pings: Ping[]): boolean {
  const at = promise.time === null ? null : promiseMoment(promise.day, promise.time);
  const made = defaultPromisePings(timeZone, madeAt, promise);
  const onItsDay = { day: promise.day, time: promise.partOfDay === null ? MORNING : partTime(promise.partOfDay) };
  made.push(...(at === null ? [onItsDay] : [hourBefore(timeZone, at), at]));
  return pings.every((ping) => made.some((d) => d.day === ping.day && d.time === ping.time));
}

// Whether you picked a promise's times: those not sent yet, or with none left (Morning's came at 9 AM, and now it's
// Evening), the ones sent.
export function timesByHand(timeZone: string, madeAt: Date, promise: { day: string } & Timing, pings: (Ping & { sent: boolean })[]): boolean {
  const toCome = pings.filter((ping) => !ping.sent);
  return !byDefault(timeZone, madeAt, promise, toCome.length === 0 ? pings : toCome);
}

// The Nudge day a ping comes on: before 3 AM on the clock is the day before.
export const pingNudgeDay = (ping: Ping): string =>
  minutesOf(ping.time) < DAY_ENDS_AT * 60 ? addDays(ping.day, -1) : ping.day;

const latest = (days: string[]): string | null => days.reduce<string | null>((a, d) => (a === null || d > a ? d : a), null);
const earliest = (days: string[]): string | null =>
  days.reduce<string | null>((a, d) => (a === null || d < a ? d : a), null);

// A reminder's day (F11a): WHEN IT HAPPENS, or with none its last ping's day; null (No day yet) with neither.
export function reminderDay(happensOn: string | null, pings: Ping[]): string | null {
  return happensOn ?? latest(pings.map(pingNudgeDay));
}

// Whether a reminder is in the tray on `today` (a Nudge day): from its day, or its first ping's day if that is earlier,
// ping or not (Tim, 2026-12-22), until it's ticked or deleted (the caller leaves those out; Keep it un-ticks it). One
// with No day yet is in it every day until it's done or given a day (Tim, 2026-12-22). One date of a repeat leaves when
// its day ends, done or not: the next date has its own (specs/016-repeats, 4). `regularDay` is the date its repeat made
// it for, there also once the repeat itself is gone.
export function inTray(reminder: { day: string | null; pings: Ping[]; regularDay?: string | null }, today: string): boolean {
  if (reminder.day === null) return true;
  if (reminder.regularDay != null && reminder.day < today) return false;
  const first = earliest([reminder.day, ...reminder.pings.map(pingNudgeDay)]);
  return first !== null && first <= today;
}

// Whether a reminder's day has moved later, from `before` to `after`, or been given after No day yet: it then leaves the
// tray until its new day, or the day of a ping before it.
export const movedLater = (before: string | null, after: string | null): boolean =>
  after !== null && (before === null || after > before);

// How late a reminder is on `today`, from the 3rd day after its day ("· 3 days late", "Still need it?"); null before.
export function daysLate(day: string | null, today: string): number | null {
  if (day === null) return null;
  const late = dayNumber(today) - dayNumber(day);
  return late >= LATE_FROM ? late : null;
}

export const newDayChoices = ["tomorrow", "this_weekend", "next_week"] as const;
export type NewDayChoice = (typeof newDayChoices)[number];

// New day's dates from `today` (a Nudge day): Tomorrow; This weekend, the coming Saturday, or the one after on a
// Saturday or Sunday; Next week, next Monday (a week on, on a Monday).
export function newDayDate(choice: NewDayChoice, today: string): string {
  const weekday = new Date(`${today}T00:00:00Z`).getUTCDay(); // 0 Sunday … 6 Saturday
  if (choice === "tomorrow") return addDays(today, 1);
  if (choice === "this_weekend") return addDays(today, weekday === 6 ? 7 : 6 - weekday);
  return addDays(today, weekday === 1 ? 7 : (8 - weekday) % 7);
}


// "Move it too" (spec acceptance): every ping shifted on the clock by as much as the promise moved. With a time on
// both sides, by days and minutes (Mon 7 PM to Tue 8 PM is a day and an hour); otherwise by whole days.
export function shiftPings(
  pings: Ping[],
  from: { day: string; time: string | null },
  to: { day: string; time: string | null },
): Ping[] {
  const days = dayNumber(to.day) - dayNumber(from.day);
  const minutes =
    from.time === null || to.time === null ? 0 : minutesOf(dayOrderTime(to.time)) - minutesOf(dayOrderTime(from.time));
  const shift = days * 24 * 60 + minutes;
  return pings.map((ping) => {
    const total = dayNumber(ping.day) * 24 * 60 + minutesOf(ping.time) + shift;
    const day = Math.floor(total / (24 * 60));
    return { day: addDays("1970-01-01", day), time: clockOf(total - day * 24 * 60) };
  });
}

// A reminder's day changed by New day: every ping, sent or not, moves with it, as many days before the new day as
// before the old one, at the same clock time (Tim, 2026-12-22: "a week before" stays a week before). A sent one stays
// too, as history, so an overdue reminder still pings on its new day. One whose shifted time has passed is left off,
// or the ping job, which sends up to an hour late, could send it at once. The card and the tray's Change the day do
// the same in the app (ReminderCardPings.moved) and send the pings with the day.
export function movedPings(timeZone: string, now: Date, pings: Ping[], from: string, to: string): Ping[] {
  const moved = shiftPings(pings, { day: from, time: null }, { day: to, time: null });
  return moved.filter((ping) => isAfter(timeZone, ping, now));
}

// Whether every ping is still to come: a reminder can't be saved with a ping in the past.
export const allToCome = (timeZone: string, pings: Ping[], now: Date): boolean =>
  pings.every((ping) => isAfter(timeZone, ping, now));
