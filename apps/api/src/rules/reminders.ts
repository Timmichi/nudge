// Reminders' rules (specs/012-reminders, spec.md and plan.md "API"): the default pings of a reminder and of a promise.
// Pure: every rule takes the time zone and the moment it runs at. Pings ring at real moments, so these read the real
// day, never staging's pretend days (Next day).
//
// A ping is a calendar date and a clock time in the owner's current time zone (reminder_pings), never the Nudge day:
// a promise at 12:30 AM on its Monday is Tuesday 12:30 AM on the calendar, so its hour-before ping is Monday 11:30 PM.
import { dayAt, dayOrderTime } from "./day.js";
import { addDays, dayNumber } from "./today.js";

export interface Ping {
  // The calendar date (YYYY-MM-DD) and clock time (HH:MM) on the owner's clock.
  day: string;
  time: string;
}

// A reminder with no time pings at 9 AM (F11), as does New day and a promise with no time.
export const MORNING = "09:00";
// A promise more than this many days ahead also pings a week before.
const WEEK = 7;

const minutesOf = (time: string): number => Number(time.slice(0, 2)) * 60 + Number(time.slice(3, 5));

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

// The reminder card's default (F11a): with WHEN IT HAPPENS, a week before it at 9 AM, or today at 9 AM when that is
// sooner than a week; without it, the day picked at its time or 9 AM. Either way an hour from now once that has passed.
export function defaultReminderPings(
  timeZone: string,
  now: Date,
  card: { day?: string | undefined; time?: string | undefined; happensOn?: string | undefined },
): Ping[] {
  // Today is the Nudge day the app shows (at 1 AM, still yesterday), as for a promise.
  const today = dayAt(timeZone, now).date;
  if (card.happensOn !== undefined) {
    const weekBefore = addDays(card.happensOn, -WEEK);
    const day = dayNumber(weekBefore) < dayNumber(today) ? today : weekBefore;
    return [orAnHourFromNow(timeZone, { day, time: MORNING }, now)];
  }
  return [orAnHourFromNow(timeZone, { day: card.day ?? today, time: card.time ?? MORNING }, now)];
}

// A promise's default Remind me (spec, "Every promise reminds you", and "Smaller rules"): an hour before its time, or
// 9 AM on its day with no time. More than 7 days ahead: 7 days before at 9 AM and that morning (9 AM, or an hour before
// its time if that is earlier). Once the default has passed: with no time, an hour from now; with a time, at its time;
// past that too, none (the row starts off). `day` is the promise's Nudge day.
export function defaultPromisePings(timeZone: string, now: Date, promise: { day: string; time: string | null }): Ping[] {
  const today = dayAt(timeZone, now).date;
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
