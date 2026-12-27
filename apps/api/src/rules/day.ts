// Nudge's day ends at 3 AM, not midnight (spec F3, decided 2026-12-09; specs/006-nudges "The rules"): a call at
// 12:40 AM Tuesday counts for Monday, and Monday's board stays up until 3 AM. Every rule and route reads "today" from
// todayFor, never the computer's clock or a bare local date. Pure, except daySql, which is the same rule in SQL.

// The hour the day ends, on your local clock.
export const DAY_ENDS_AT = 3;

// Your Nudge day (YYYY-MM-DD) and the hour on your local clock (0 to 23).
export interface Today {
  date: string;
  hour: number;
}

// The Nudge day of a moment in a time zone: the local date, or the day before while the local clock reads before
// 3 AM. Read on the local clock, never by taking 3 hours off the moment, so a daylight-saving night (a 2 AM that never
// happens, or a 1 AM that happens twice) still lands on the right day.
export function dayAt(timeZone: string, moment: Date): Today {
  const parts = new Intl.DateTimeFormat("en-CA", {
    timeZone,
    year: "numeric",
    month: "2-digit",
    day: "2-digit",
    hour: "2-digit",
    hourCycle: "h23",
  }).formatToParts(moment);
  const part = (type: string): string => parts.find((p) => p.type === type)?.value ?? "";
  const hour = Number(part("hour"));
  const back = hour < DAY_ENDS_AT ? 1 : 0;
  const date = new Date(Date.UTC(Number(part("year")), Number(part("month")) - 1, Number(part("day")) - back));
  return { date: date.toISOString().slice(0, 10), hour };
}

// Today for a person, at `now`: their Nudge day plus their pretend days (`days_ahead`, Next day on staging and the
// Mac; always 0 in production, where the user store never reads it). The hour stays the real one.
export function todayFor(user: { timeZone: string; daysAhead?: number }, now: Date): Today {
  const today = dayAt(user.timeZone, now);
  const ahead = user.daysAhead ?? 0;
  if (ahead === 0) return today;
  const date = new Date(Date.parse(`${today.date}T00:00:00Z`) + ahead * 86_400_000);
  return { date: date.toISOString().slice(0, 10), hour: today.hour };
}

// The day a note's new words were written, when the app sends them late (specs/015-notes, "One running list"): the day it
// says, or `today` for a day still to come or more than 30 days back, as from a phone with its clock set wrong.
export function writtenDay(said: string | undefined, today: string): string {
  if (said === undefined || said > today) return today;
  return Date.parse(today) - Date.parse(said) > 30 * 86_400_000 ? today : said;
}

// "Due tonight" from 6 PM until the day ends at 3 AM.
export const isTonight = (today: Today): boolean => today.hour >= 18 || today.hour < DAY_ENDS_AT;

// A clock time (HH:MM) in the day's order: 12 AM to 2:59 AM is the end of the day, after 11 PM ("00:30" → "24:30").
// So a promise on Monday at 00:30 means 12:30 AM on the calendar Tuesday; anything that turns a day and time into a
// real moment (reminder pings, F11) must add that day.
export function dayOrderTime(time: string): string {
  const hour = Number(time.slice(0, 2));
  return hour < DAY_ENDS_AT ? `${String(hour + 24)}${time.slice(2)}` : time;
}

// SQL: the Nudge day (a date) of `moment` (a timestamptz) in `timeZone`. `at time zone` gives the reading on the local
// clock; taking 3 hours off that reading (not off the moment) is "the day before while the clock reads before 3 AM".
export const daySql = (moment: string, timeZone: string): string =>
  `((${moment} at time zone ${timeZone}) - interval '${String(DAY_ENDS_AT)} hours')::date`;
