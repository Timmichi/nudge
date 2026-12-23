// The days a question to Nudge asks about ("since September", "the last 30 days", "in November"), read by code against
// your today (specs/010-nudge-agent/tools.md, `when`). A note line's dates look ahead (line-dates.ts, which reads each
// day here); a question mostly looks back, so "in November" asked on Dec 22 is the November just gone.
import { addMonths, countOf, isDay } from "./day-words.js";
import { lineDate } from "./line-dates.js";
import { addDays, dayNumber } from "./today.js";

// The first and last day asked about, both counted.
export interface DayRange {
  from: string;
  to: string;
}
// Which one words with no year mean: the latest gone by, for notes and promises; or the nearest, for a look at your
// days, with a weekday always the one to come ("Am I free Friday?").
export type Toward = "past" | "nearest";

// Before anything in Nudge: where "before November" starts.
export const EARLIEST = "2020-01-01";
const WEEK_AHEAD = 7;
// The longest count read, about 100 years: past it a day's year could fall outside 0001 to 9999, which no date column takes.
const MOST_DAYS = 36_600;
const DAYS_IN: Record<string, number> = { day: 1, week: 7, month: 30, year: 365 };

const one = (day: string): DayRange => ({ from: day, to: day });
const yearOf = (year: number): DayRange => ({ from: `${String(year)}-01-01`, to: `${String(year)}-12-31` });

function lineRange(words: string, on: string): DayRange | null {
  const date = lineDate(words, on);
  return date === null ? null : { from: date.startsOn, to: date.endsOn ?? date.startsOn };
}

// The latest day or days gone by (or under way) with these words: read again as if said a week, a month and a year ago.
function gone(words: string, today: string): DayRange | null {
  for (const on of [today, addDays(today, -7), addMonths(today, -1), addMonths(today, -12)]) {
    const range = lineRange(words, on);
    if (range !== null && range.from <= today) return range;
  }
  return null;
}

// A day, week, month or span the words name.
function named(words: string, today: string, toward: Toward): DayRange | null {
  if (isDay(words)) return one(words);
  if (/^(today|tonight|now|this (morning|afternoon|evening))$/.test(words)) return one(today);
  if (words === "last night") return one(addDays(today, -1));
  const [thisYear = 0] = today.split("-").map(Number);
  const year = /^(?:(this|last|next) year|(20\d\d))$/.exec(words);
  if (year !== null) return yearOf(year[2] !== undefined ? Number(year[2]) : thisYear + { this: 0, last: -1, next: 1 }[year[1] as "this" | "last" | "next"]);
  // A year said: read from its start, so a date gone by is still that date.
  const said = /\b(20\d\d)\b|\/(\d\d)$/.exec(words);
  if (said !== null) return lineRange(words, `${said[1] ?? `20${said[2] ?? ""}`}-01-01`);
  const last = /^last (.+)$/.exec(words)?.[1];
  // "Last November", "last Christmas": lineDate knows only last weekdays, weeks and months.
  if (last !== undefined && lineRange(words, today) === null) return gone(last, addDays(today, -1));
  const ahead = lineRange(words, today);
  if (ahead === null || ahead.from <= today || /^(this|next|tomorrow|in \d|in an? )/.test(words) || /^in (\w+) (day|week|month)s?$/.test(words)) return ahead;
  const back = gone(words, today);
  if (back === null) return ahead;
  if (toward === "past") return back;
  const away = dayNumber(ahead.from) - dayNumber(today);
  return away <= WEEK_AHEAD || away <= dayNumber(today) - dayNumber(back.to) ? ahead : back;
}

// "the last 30 days", "past week", "next 2 weeks", "3 days ago", "rest of the week"; both ends counted.
function counted(words: string, today: string): DayRange | null {
  const many = (word: string | undefined, unit = "day"): number | undefined => {
    const count = word === undefined ? 1 : /^(few|couple|couple of)$/.test(word) ? (word === "few" ? 3 : 2) : countOf(word);
    return count === undefined || count * (DAYS_IN[unit] ?? 1) > MOST_DAYS ? undefined : count;
  };
  const by = (count: number, unit: string): string =>
    unit === "day" ? addDays(today, count) : unit === "week" ? addDays(today, 7 * count) : addMonths(today, count * (unit === "year" ? 12 : 1));
  const UNIT = "(day|week|month|year)s?";
  // "Last week" is the week before this one, but "the last week" and "past week" are the 7 days up to today.
  const back = new RegExp(`^(?:the )?(?:past|last) (?:([a-z]+|\\d+|couple of) )?${UNIT}$`).exec(words);
  if (back !== null && (back[1] !== undefined || /^the |past/.test(words))) {
    const count = many(back[1], back[2]);
    return count === undefined || count < 1 ? null : { from: addDays(by(-count, back[2] ?? "day"), 1), to: today };
  }
  const next = new RegExp(`^(?:the )?next ([a-z]+|\\d+|couple of) ${UNIT}$`).exec(words);
  if (next !== null) {
    const count = many(next[1], next[2]);
    return count === undefined || count < 1 ? null : { from: today, to: addDays(by(count, next[2] ?? "day"), -1) };
  }
  const ago = new RegExp(`^(?:an? )?([a-z]+|\\d+|couple of) ${UNIT} ago$`).exec(words);
  if (ago !== null) {
    const count = many(ago[1], ago[2]);
    if (count === undefined) return null;
    const day = by(-count, ago[2] ?? "day");
    if (ago[2] === "day") return one(day);
    return ago[2] === "year" ? yearOf(Number(day.slice(0, 4))) : lineRange(`this ${ago[2] ?? ""}`, day);
  }
  const rest = /^(?:the )?rest of (?:the|this) (week|month|year)$/.exec(words);
  if (rest === null) return null;
  const whole = named(`this ${rest[1] ?? ""}`, today, "nearest");
  return whole === null ? null : { from: today, to: whole.to };
}

const either = (words: string, today: string, toward: Toward): DayRange | null => counted(words, today) ?? named(words, today, toward);

// The days the words ask about, or null when code can't read them.
export function askedDays(said: string, today: string, toward: Toward): DayRange | null {
  const words = said
    .toLowerCase()
    .replace(/[‘’]/g, "'")
    .replace(/[^a-z0-9'/\- ]+/g, " ")
    .replace(/\s+/g, " ")
    .trim()
    .replace(/^between (.+) and (.+)$/, "$1 to $2")
    .replace(/^(?:(?:on|at|for|during|over|within|around|sometime|earlier|later|so far) )+/, "")
    .replace(/^in (?=the |this |last |past |20\d\d)/, "")
    .replace(/ so far$/, "");
  const upToNow = /^(?:from )?(.+) (?:to|until|till) (?:today|now)$/.exec(words) ?? /^since (.+)$/.exec(words);
  if (upToNow !== null) {
    const start = either(upToNow[1] ?? "", today, "past");
    return start === null || start.from > today ? null : { from: start.from, to: today };
  }
  const bound = /^(before|after|by|until|till|from) (.+)$/.exec(words);
  const day = either(bound?.[2] ?? words, today, toward);
  if (bound === null || day === null) return day;
  switch (bound[1]) {
    case "before":
      return { from: toward === "nearest" && day.from > today ? today : EARLIEST, to: addDays(day.from, -1) };
    case "after":
      return day.to < today ? { from: addDays(day.to, 1), to: today } : null;
    case "from":
      // "From Monday to Friday" is its own days; "from November" runs up to today. From a day to come, nobody said to when.
      return / (to|through|thru|until|till) /.test(words) ? day : day.from <= today ? { from: day.from, to: today } : null;
    default: {
      // "By Friday", "until Christmas": from today when it's to come.
      const end = either(bound[2] ?? "", today, "nearest") ?? day;
      return end.to >= today ? { from: today, to: end.to } : { from: EARLIEST, to: end.to };
    }
  }
}
