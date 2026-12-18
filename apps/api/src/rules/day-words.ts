import { localAt, momentOf, promiseMoment, type Ping } from "./reminders.js";
import { addDays, dayNumber } from "./today.js";

// The day a few words mean (specs/010-nudge-agent, "The AI calls"; Tim's answers of 2026-12-17 in evals.md). The model
// copies the user's day words ("next Friday", "this weekend") and this code picks the date, so the same words give
// the same day every time. Days are Nudge days (YYYY-MM-DD); `today` is the user's.

// Maps, so a word like "constructor" is just an unknown word (from /code-review).
const WEEKDAYS = new Map<string, number>(Object.entries({
  sunday: 0, sun: 0,
  monday: 1, mon: 1,
  tuesday: 2, tue: 2, tues: 2,
  wednesday: 3, wed: 3,
  thursday: 4, thu: 4, thur: 4, thurs: 4,
  friday: 5, fri: 5,
  saturday: 6, sat: 6,
}));
const MONTHS = new Map<string, number>(
  ["january", "february", "march", "april", "may", "june", "july", "august", "september", "october", "november", "december"].flatMap(
    (name, i) => [[name, i + 1], [name.slice(0, 3), i + 1]] as [string, number][],
  ),
);
const COUNTS = new Map<string, number>(Object.entries({
  a: 1, an: 1, one: 1, two: 2, three: 3, four: 4, five: 5, six: 6, seven: 7, eight: 8, nine: 9, ten: 10, eleven: 11,
  twelve: 12,
}));
// The furthest ahead a day may be: a promise or reminder ten years out is a slip, and a bigger count breaks the date.
const MOST_DAYS = 3660;
const countOf = (word: string): number | undefined => COUNTS.get(word) ?? (/^\d{1,4}$/.test(word) ? Number(word) : undefined);

const weekdayOf = (day: string): number => new Date(`${day}T12:00:00Z`).getUTCDay();
// A real calendar date: "2026-02-30" and "2031-07-32" aren't.
function isDay(day: string): boolean {
  const date = new Date(`${day}T12:00:00Z`);
  return /^\d{4}-\d{2}-\d{2}$/.test(day) && !Number.isNaN(date.getTime()) && date.toISOString().startsWith(day);
}

// The same day of the month `months` later, or that month's last day ("in a month" on Jan 31 is Feb 28).
function addMonths(day: string, months: number): string {
  const [year = 0, month = 1, date = 1] = day.split("-").map(Number);
  const last = new Date(Date.UTC(year, month - 1 + months + 1, 0)).getUTCDate();
  return new Date(Date.UTC(year, month - 1 + months, Math.min(date, last))).toISOString().slice(0, 10);
}

// "Friday" and "this Friday" are the nearest one, today included; "next Friday" is the Friday of next week, weeks
// starting on Monday, so said on a Wednesday it's 9 days away (question 4). "tonight" is today and "tomorrow night"
// tomorrow (question 2); "this weekend" is Saturday, or today said on a weekend (question 3), and "next weekend" next
// week's Saturday. "in 2 weeks" counts from today. A date is taken as written, if it's today or later and within ten
// years (a wrong year copied is no day). Anything else is null: the card then asks which day.
export function dayFor(said: string, today: string): string | null {
  // As people type them: "on Friday", "nxt fri", "this wknd", "Friday next week".
  const words = said
    .trim()
    .toLowerCase()
    .replace(/\s+/g, " ")
    .replace(/^on /, "")
    .replace(/^nxt /, "next ")
    .replace(/\b(wknd|wkend|week-end)\b/, "weekend")
    .replace(/^([a-z]+) (?:of )?next week$/, "next $1");
  if (isDay(words)) return dayNumber(words) >= dayNumber(today) && dayNumber(words) - dayNumber(today) <= MOST_DAYS ? words : null;
  const part = "(?: (?:night|morning|afternoon|evening))?";
  if (new RegExp(`^(today|tonight|this (?:morning|afternoon|evening))$`).test(words)) return today;
  if (new RegExp(`^tomorrow${part}$`).test(words)) return addDays(today, 1);
  const nearest = (weekday: number): string => addDays(today, (weekday - weekdayOf(today) + 7) % 7);
  // Next week's day: from this week's Monday, a week on, then that many days into the week (Monday 0, Sunday 6).
  const nextWeeks = (weekday: number): string => addDays(today, 7 - ((weekdayOf(today) + 6) % 7) + ((weekday + 6) % 7));
  if (/^(this |the )?weekend$/.test(words)) return weekdayOf(today) === 0 ? today : nearest(6);
  if (words === "next weekend") return nextWeeks(6);
  const weekday = new RegExp(`^(this |next )?([a-z]+)${part}$`).exec(words);
  const named = weekday?.[2] === undefined ? undefined : WEEKDAYS.get(weekday[2]);
  if (named !== undefined) return weekday?.[1] === "next " ? nextWeeks(named) : nearest(named);
  // A month alone ("in March") is its 1st, the next one to come; the month we're in is today.
  const month = MONTHS.get(words.replace(/^in /, ""));
  if (month !== undefined) {
    const [year = 0, now = 1] = today.split("-").map(Number);
    if (month === now) return today;
    return `${String(month > now ? year : year + 1)}-${String(month).padStart(2, "0")}-01`;
  }
  // A day of the month ("the 3rd", "21st"): the next one to come, this month if it hasn't passed (and exists).
  const ordinal = /^(?:the )?(\d{1,2})(?:st|nd|rd|th)$/.exec(words);
  if (ordinal?.[1] !== undefined) {
    const [year = 0, now = 1, date = 1] = today.split("-").map(Number);
    const wanted = Number(ordinal[1]);
    for (let ahead = 0; ahead < 13; ahead += 1) {
      const m = ((now - 1 + ahead) % 12) + 1;
      const y = year + Math.floor((now - 1 + ahead) / 12);
      const day = `${String(y)}-${String(m).padStart(2, "0")}-${String(wanted).padStart(2, "0")}`;
      if (isDay(day) && (ahead > 0 || wanted >= date)) return day;
    }
    return null;
  }
  const later = /^in (\d+|[a-z]+) (day|week|month)s?$/.exec(words);
  const count = later?.[1] === undefined ? undefined : countOf(later[1]);
  if (later === null || count === undefined) return null;
  const days = count * (later[2] === "month" ? 31 : later[2] === "week" ? 7 : 1);
  if (days > MOST_DAYS) return null;
  return later[2] === "month" ? addMonths(today, count) : addDays(today, count * (later[2] === "week" ? 7 : 1));
}

// A ping counted back from the plan's own time ("an hour before", "30 minutes before"), as a calendar ping in real
// time: a plan at 1 AM on its Nudge day Friday is Saturday 1 AM, so 2 hours before is Friday 11 PM, and across a clock
// change it's the real hours back (rules/reminders.ts). Once that has passed, the plan's own time, and once that has
// passed too, none, as a promise made by hand (defaultPromisePings). Null when the words aren't that or the plan has no
// day and time.
export function pingBefore(said: string, cardDay: string | null, cardTime: string | null, timeZone: string, now: Date): Ping | null {
  const words = said.trim().toLowerCase().replace(/\s+/g, " ");
  // "an hour", "2 hours", and as typed, "1h", "1hr", "30m", "30 mins".
  const found = /^(an?|\d{1,3}|[a-z]+) ?(hour|hr|h|minute|min|m)s? before$/.exec(words);
  const count = found?.[1] === undefined ? undefined : countOf(found[1]);
  if (found === null || count === undefined || cardDay === null || cardTime === null) return null;
  if (!isDay(cardDay) || !/^([01]\d|2[0-3]):[0-5]\d$/.test(cardTime)) return null;
  const at = promiseMoment(cardDay, cardTime);
  const atMoment = momentOf(timeZone, at).getTime();
  const before = atMoment - count * (found[2]?.startsWith("h") === true ? 60 : 1) * 60_000;
  if (before > now.getTime()) return localAt(timeZone, new Date(before));
  return atMoment > now.getTime() ? at : null;
}

// A ping's day: the words for a day (dayFor), or a day counted from the card's own day ("the day before", "the night
// before", "2 days before", "a week before", "that morning"), so a reminder for a plan lands where the plan is. Counted
// back past today it's today, as a reminder made by hand (defaultReminderPings). A card day that isn't one is null.
export function pingDayFor(said: string, today: string, cardDay: string | null): string | null {
  const words = said.trim().toLowerCase().replace(/\s+/g, " ").replace(/^(?:the|that) /, "");
  const sameDay = /^(same day|day|day of|morning|morning of|evening|afternoon)$/.test(words);
  const dayBefore = /^(day|night|evening) before$/.test(words);
  const before = /^(\d{1,2}|[a-z]+) (day|week)s? before$/.exec(words);
  const count = before?.[1] === undefined ? undefined : countOf(before[1]);
  if (!sameDay && !dayBefore && count === undefined) return dayFor(words, today);
  if (cardDay === null || !isDay(cardDay)) return null;
  if (sameDay) return cardDay;
  const back = dayBefore ? 1 : (count ?? 0) * (before?.[2] === "week" ? 7 : 1);
  const day = addDays(cardDay, -back);
  return dayNumber(day) < dayNumber(today) ? today : day;
}
