// The dates a repeat names, and its words (specs/016-repeats, "Dates, time zones and daylight saving"). A repeat is a
// rule that makes one promise or reminder for each date. Pure: days are Nudge days (YYYY-MM-DD, rules/day.ts), so a
// clock change or a flight never moves a date; only the caller's "today" knows the time zone.
import { isDeepStrictEqual } from "node:util";
import { weekdayOf } from "./day-words.js";
import type { Timing } from "./part-of-day.js";
import { allToCome, defaultPromisePings, promiseMoment, remindsByDefault, shiftPings, type Ping } from "./reminders.js";
import { addDays, dayNumber } from "./today.js";
import { clockWord, onDay } from "./words.js";

// `startsOn` is the first date asked for; the first one made is the first the repeat names on or after it. `endsOn` is
// the last day it can fall on (null: never ends). Weekdays are 0 Sunday to 6 Saturday.
export type Repeat = { startsOn: string; endsOn: string | null } & (
  | { every: "day" }
  | { every: "week"; interval: 1 | 2; weekdays: number[] }
  | { every: "month"; monthDay: number }
);

// The Monday that starts a day's week, as the star week does.
const mondayOf = (day: string): string => addDays(day, -((weekdayOf(day) + 6) % 7));

// The first date it names, before any end date. Every 2 weeks counts from this one's week, not from `startsOn`'s: set
// for Tuesdays on a Friday, it starts next Tuesday and then every second week from there.
function firstNamed(repeat: Repeat): string {
  let day = repeat.startsOn;
  while (!fits(repeat, day)) day = addDays(day, 1);
  return day;
}

// Whether a day is one of its weekdays or its day of the month, whichever week it is. The 31st is the last day of a
// shorter month (Tim, 2026-12-23).
function fits(repeat: Repeat, day: string): boolean {
  if (repeat.every === "day") return true;
  if (repeat.every === "week") return repeat.weekdays.includes(weekdayOf(day));
  const lastOfMonth = addDays(day, 1).endsWith("-01");
  const date = Number(day.slice(8));
  return date === repeat.monthDay || (lastOfMonth && date < repeat.monthDay);
}

// Every date it names from one day to another, both included, in order. None from the year 9999 on: the day after its
// last isn't written YYYY-MM-DD and sorts first, so the count would never end.
export function datesBetween(repeat: Repeat, from: string, to: string): string[] {
  if (repeat.every === "week" && repeat.weekdays.length === 0) return [];
  const first = firstNamed(repeat);
  const last = repeat.endsOn !== null && repeat.endsOn < to ? repeat.endsOn : to;
  const dates: string[] = [];
  for (let day = from > first ? from : first; day <= last && day < "9999"; day = addDays(day, 1)) {
    if (!fits(repeat, day)) continue;
    const weeks = (dayNumber(mondayOf(day)) - dayNumber(mondayOf(first))) / 7;
    if (repeat.every === "week" && weeks % repeat.interval !== 0) continue;
    dates.push(day);
  }
  return dates;
}

// The first date on or after a day, or null when it has ended. The longest gap between two dates is 31 days.
export function nextDate(repeat: Repeat, onOrAfter: string): string | null {
  const from = onOrAfter > repeat.startsOn ? onOrAfter : repeat.startsOn;
  return datesBetween(repeat, from, addDays(from, 31))[0] ?? null;
}

// The first date on or after a day that isn't one of the days already made, or null when it has ended.
export function nextUnmade(repeat: Repeat, onOrAfter: string, made: string[]): string | null {
  let day = nextDate(repeat, onOrAfter);
  while (day !== null && made.includes(day)) day = nextDate(repeat, addDays(day, 1));
  return day;
}

// A list, sorted by day, with only the first date of each repeat, and any that `stays`. `repeatId` says which repeat an
// item is a date of; one that doesn't repeat always stays.
export function oneOfEachRepeat<T>(sorted: T[], repeatId: (item: T) => string | undefined, stays: (item: T) => boolean = () => false): T[] {
  const seen = new Set<string>();
  return sorted.filter((item) => {
    const id = repeatId(item);
    if (id === undefined) return true;
    if (seen.has(id)) return stays(item);
    seen.add(id);
    return true;
  });
}

// A repeating reminder's time and Remind me: `pings` are its own, each some days before the date at a clock time; null
// is the default, one at its time.
export interface RulePing {
  daysBefore: number;
  time: string;
}
export interface Remind {
  time: string | null;
  on: boolean;
  pings: RulePing[] | null;
}

// The pings of one of its dates. With Remind me off, or no time and none of its own, there are none.
export function pingsOn(day: string, { time, on, pings }: Remind): Ping[] {
  if (!on) return [];
  const own = pings ?? (time === null ? [] : [{ daysBefore: 0, time }]);
  return own.map((ping) => promiseMoment(addDays(day, -ping.daysBefore), ping.time));
}

// A repeating promise's own pings, or null when they are what its time or part of the day gives anyway: put back to the
// usual one, a reminder is the usual one again and moves with the next change (Tim, 2026-12-27). With neither, one you
// switched on at 9 AM is yours.
export function pickedPings(remind: Remind, timing: Timing): RulePing[] | null {
  if (remind.on && !remindsByDefault(timing)) return remind.pings;
  const day = "2000-01-01";
  const usual = defaultPromisePings("UTC", new Date("1999-12-31T12:00:00Z"), { day, ...timing });
  return isDeepStrictEqual(pingsOn(day, { ...remind, on: true }), usual) ? null : remind.pings;
}

// A repeating promise's own pings when its time changes: they move by as much, as a one-time promise's do. Each stays
// from 7 days before to the day itself, all a repeat's ping can be.
export function movedWithTime({ time: from, pings }: Remind, to: string | null): RulePing[] | null {
  if (pings === null) return null;
  const day = "2000-01-01";
  return shiftPings(pingsOn(day, { time: from, on: true, pings }), { day, time: from }, { day, time: to }).map((ping) => {
    // A ping in the small hours belongs to the day before (promiseMoment).
    const calendar = dayNumber(day) - dayNumber(ping.day);
    const before = promiseMoment(day, ping.time).day === day ? calendar : calendar + 1;
    return { daysBefore: Math.min(7, Math.max(0, before)), time: ping.time };
  });
}

// A repeating reminder as it is saved at `now`. After today's last ping it starts on its next date ("Every day at 9",
// saved at 10 AM, starts tomorrow), and Every 2 weeks counts from there. null when it names no date before it ends.
export function startingFrom(repeat: Repeat, remind: Remind, timeZone: string, today: string, now: Date): Repeat | null {
  const pings = datesBetween(repeat, today, today).flatMap((day) => pingsOn(day, remind));
  const tooLate = pings.length > 0 && pings.every((ping) => !allToCome(timeZone, [ping], now));
  const first = nextDate(repeat, tooLate ? addDays(today, 1) : today);
  if (first === null) return null;
  return tooLate ? { ...repeat, startsOn: first } : repeat;
}

const SHORT = ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"];

// "22nd", "1st", "13th".
function ordinal(n: number): string {
  const teen = n >= 11 && n <= 13;
  return `${String(n)}${teen ? "th" : (["th", "st", "nd", "rd"][n % 10] ?? "th")}`;
}

// How it reads on a card or a row: "Every day", "Weekdays", "Every Tue", "Mon, Wed, Fri", "Every 2 weeks on Tue",
// "Every month on the 22nd".
export function repeatWords(repeat: Repeat): string {
  if (repeat.every === "day") return "Every day";
  if (repeat.every === "month") return `Every month on the ${ordinal(repeat.monthDay)}`;
  // Monday first, Sunday last, each once.
  const days = [1, 2, 3, 4, 5, 6, 0].filter((day) => repeat.weekdays.includes(day));
  const names = days.map((day) => SHORT[day]).join(", ");
  if (repeat.interval === 2) return `Every 2 weeks on ${names}`;
  if (days.length === 7) return "Every day";
  if (names === "Mon, Tue, Wed, Thu, Fri") return "Weekdays";
  return days.length === 1 ? `Every ${names}` : names;
}

// "A", "A and B", "A, B and C".
const listed = (names: string): string => names.replace(/, (?=[^,]*$)/, " and ");

// The Repeats tray's footer, what saving will do: "Pings at 9 AM on Mon, Wed and Fri, starting Wed, Dec 23." `times`
// are its pings' clock times; with none, "Repeats every Tue, starting Tue, Dec 22."
export function previewLine(repeat: Repeat, times: string[], firstDay: string): string {
  const words = listed(repeatWords(repeat));
  const days = words.startsWith("Every") ? words.replace("Every", "every") : `on ${words.replace("Weekdays", "weekdays")}`;
  const clock = listed([...new Set(times)].sort().map(clockWord).join(", "));
  const start = onDay(firstDay, { weekday: "short", month: "short", day: "numeric" });
  return `${clock === "" ? "Repeats" : `Pings at ${clock}`} ${days}, starting ${start}.`;
}
