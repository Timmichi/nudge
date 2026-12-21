// A note line's dates (specs/015-notes, "What a note is": its date, and "A "?" only on a guess"). Code reads the words
// against the day the line was written, never today, and never the AI. lineDate reads words already picked out (the
// reading call's date words); datesIn finds them in a line as typed, when the page is saved. Days are Nudge days
// (YYYY-MM-DD). dayFor (day-words.ts) reads one day for chat cards; a note line can also hold a span, a week, a month
// or a day gone by.
import { addMonths, countOf, isDay, MONTHS, nextDate, typoFixed, WEEKDAYS, weekdayOf, writtenDate } from "./day-words.js";
import { addDays, dayNumber } from "./today.js";

export type DateSpan = "day" | "days" | "week" | "month";
export interface LineDate {
  startsOn: string;
  // The last day of a span, week or month; null for one day.
  endsOn: string | null;
  span: DateSpan;
  // False when the words were vague and the day is Nudge's guess: the chip shows "?".
  sure: boolean;
}
export interface FoundDate extends LineDate {
  // The words as they are in the line, so a typo fixed elsewhere keeps the date.
  words: string;
  // Where the words start in the line.
  at: number;
}

// The furthest ahead a date may be, as for chat cards.
const MOST_DAYS = 3660;
// The longest date words looked for in a line: "the 3rd of January 2027 to the 10th" is 8.
const MOST_WORDS = 9;
// A line shows up to 2 date chips; a third date is left off.
const MOST_DATES = 2;
const FULL_WEEKDAYS = new Set(["monday", "tuesday", "wednesday", "thursday", "friday", "saturday", "sunday"]);
const FULL_MONTHS = new Set(["january", "february", "march", "april", "may", "june", "july", "august", "september", "october", "november", "december"]);
// Words before a date that don't change it: "on Friday", "at Christmas", "sometime next month".
const LEADS = new Set(["on", "at", "by", "until", "till", "from", "sometime", "around", "for", "over"]);
// The ones that make a short weekday or a day of the month a date in a typed line ("on sat", "by the 7th"); never
// "for the 3rd time".
const DATE_LEADS = new Set(["on", "by", "until", "till", "from"]);
// Words after "the 3rd" that make it a count, not a day: "the 2nd floor", "the 3rd time".
const COUNTED = new Set(["time", "times", "floor", "try", "attempt", "place", "grade", "round", "row", "day", "week", "month", "year", "go", "level", "step", "one", "kid", "child"]);
const SHORT = new Map(Object.entries({ tmrw: "tomorrow", tmr: "tomorrow", nxt: "next", wknd: "weekend", wkend: "weekend", xmas: "christmas" }));
// A few fixed days, the next one to come (after "'s" is taken off: "New Year's Eve" is "new year eve").
const FIXED_DAYS: [RegExp, number, number][] = [
  [/^christmas eve$/, 12, 24],
  [/^christmas(?: day)?$/, 12, 25],
  [/^(?:new year eve|nye)$/, 12, 31],
  [/^new years?(?: day)?$/, 1, 1],
  [/^halloween$/, 10, 31],
  [/^valentines?(?: day)?$/, 2, 14],
];

// Lowercase words with single spaces: "'s" and punctuation out, "3-10" and "Mon - Fri" as "to", short forms written out.
// With `typos`, a word a letter or two off a day word is that word ("tomorow"), as the chat reads it: only for date
// words already picked out, since in a typed line "monkey" would be Monday.
function plain(said: string, typos = false): string {
  return said
    .toLowerCase()
    .replace(/[‘’]/g, "'")
    .replace(/'s\b/g, "")
    .replace(/(\d)\s*[-–]\s*(\d)/g, "$1 to $2")
    .replace(/\s[-–]\s/g, " to ")
    .replace(/[^a-z0-9'/ ]+/g, " ")
    .trim()
    .split(/\s+/)
    .map((word) => SHORT.get(word) ?? (typos ? typoFixed(word) : word))
    .join(" ");
}

function withoutLeads(words: string): string {
  const parts = words.split(" ");
  while (parts.length > 1 && LEADS.has(parts[0] ?? "")) parts.shift();
  return parts.join(" ");
}

const monday = (day: string): string => addDays(day, -((weekdayOf(day) + 6) % 7));
const weekOf = (day: string) => ({ startsOn: monday(day), endsOn: addDays(monday(day), 6), span: "week" as const });
const weekendOf = (day: string) => ({ startsOn: addDays(monday(day), 5), endsOn: addDays(monday(day), 6), span: "days" as const });
function monthOf(day: string) {
  const first = `${day.slice(0, 8)}01`;
  return { startsOn: first, endsOn: addDays(addMonths(first, 1), -1), span: "month" as const };
}

// Vague words: the date is Nudge's guess. The chat's dayGuessed (#709, "A guessed day or time") marks the same words on
// a card (a weekend, a month alone, weeks or months from now); a note also guesses at "next week" and "next month".
// Once #709 is on main this is dayGuessed(words) || /^((this|next|last) (week|month)|the week after next)$/.
function guessed(words: string): boolean {
  const month = MONTHS.has(words.replace(/^(in|this|next) /, "").replace(/ \d{4}$/, ""));
  return (
    month ||
    /^(this |the |next |last )?weekend$/.test(words) ||
    /^in (\d+|[a-z]+) (week|month)s?$/.test(words) ||
    /^((this|next|last) (week|month)|the week after next)$/.test(words)
  );
}

// One day the words name, or null.
function oneDay(words: string, on: string): string | null {
  const read = readPlain(words, on);
  return read?.span === "day" ? read.startsOn : null;
}

// "Jan 3 to 10", "Dec 28 to Jan 3", "3 to 10 Jan", "Friday to Sunday": both ends one day each, the end after the start.
function span(words: string, on: string): Omit<LineDate, "sure"> | null {
  const ends = /^(.+?) (?:to|through|thru|until|till) (.+)$/.exec(words);
  if (ends?.[1] === undefined || ends[2] === undefined) return null;
  const bare = (part: string) => /^(?:the )?(\d{1,2})(?:st|nd|rd|th)?$/.exec(part)?.[1];
  const [from, to] = [bare(ends[1]), bare(ends[2])];
  let startsOn: string | null;
  let endsOn: string | null;
  if (from !== undefined) {
    endsOn = oneDay(ends[2], on);
    // The end's month, or the month before when the start's day is later ("28 to 3 Jan" starts Dec 28).
    const inMonth = (day: string) => `${day.slice(0, 8)}${from.padStart(2, "0")}`;
    startsOn = endsOn === null ? null : inMonth(endsOn);
    if (endsOn !== null && startsOn !== null && (!isDay(startsOn) || startsOn >= endsOn)) startsOn = inMonth(addMonths(`${endsOn.slice(0, 8)}01`, -1));
  } else {
    startsOn = oneDay(ends[1], on);
    const after = startsOn === null ? null : addDays(startsOn, 1);
    endsOn = after === null ? null : to !== undefined ? (writtenDate(`the ${to}th`, after) ?? null) : oneDay(ends[2], after);
  }
  if (startsOn === null || endsOn === null || !isDay(startsOn)) return null;
  const length = dayNumber(endsOn) - dayNumber(startsOn);
  return length > 0 && length <= 366 ? { startsOn, endsOn, span: "days" } : null;
}

// The date words already made plain (plain, withoutLeads) name.
function readPlain(words: string, on: string): Omit<LineDate, "sure"> | null {
  const day = (d: string | null) => (d === null ? null : { startsOn: d, endsOn: null, span: "day" as const });
  for (const [pattern, month, date] of FIXED_DAYS) if (pattern.test(words)) return day(nextDate(month, date, on));
  const part = "(?: (?:night|morning|afternoon|evening))?";
  if (new RegExp(`^tomorrow${part}$`).test(words)) return day(addDays(on, 1));
  if (new RegExp(`^yesterday${part}$`).test(words)) return day(addDays(on, -1));
  // A weekday: this one (the written day included), next week's, or the last one before the written day.
  const weekday = new RegExp(`^(this |next |last )?([a-z]+)(?: (?:of )?next week)?${part}$`).exec(words);
  const named = weekday?.[2] === undefined ? undefined : WEEKDAYS.get(weekday[2]);
  if (named !== undefined) {
    const which = words.includes("next week") ? "next " : weekday?.[1];
    if (which === "next ") return day(addDays(on, 7 - ((weekdayOf(on) + 6) % 7) + ((named + 6) % 7)));
    if (which === "last ") return day(addDays(on, -((weekdayOf(on) - named + 7) % 7 || 7)));
    return day(addDays(on, (named - weekdayOf(on) + 7) % 7));
  }
  const ahead = { this: 0, the: 0, next: 1, last: -1 };
  const weekend = /^(this |the |next |last )?weekend$/.exec(words);
  if (weekend !== null) return weekendOf(addDays(on, 7 * ahead[(weekend[1]?.trim() ?? "this") as keyof typeof ahead]));
  const week = /^(this|next|last) (week|month)$/.exec(words);
  if (week?.[1] !== undefined) {
    const by = ahead[week[1] as keyof typeof ahead];
    return week[2] === "week" ? weekOf(addDays(on, 7 * by)) : monthOf(addMonths(`${on.slice(0, 8)}01`, by));
  }
  if (words === "the week after next") return weekOf(addDays(on, 14));
  const later = /^in (\d+|[a-z]+) (day|week|month)s?$/.exec(words);
  const count = later?.[1] === undefined ? undefined : countOf(later[1]);
  if (later !== null && count !== undefined && count * 31 <= MOST_DAYS) {
    if (later[2] === "day") return day(addDays(on, count));
    return later[2] === "week" ? weekOf(addDays(on, 7 * count)) : monthOf(addMonths(on, count));
  }
  // A month alone ("in March", "December 2027"): the next one to come, the written day's own month included, apart from
  // "next December" said in December.
  const alone = /^(in |this |next )?([a-z]+)(?: (\d{4}))?$/.exec(words);
  const month = alone?.[2] === undefined ? undefined : MONTHS.get(alone[2]);
  if (month !== undefined) {
    const [year = 0, now = 1] = on.split("-").map(Number);
    const y = alone?.[3] !== undefined ? Number(alone[3]) : month > now || (month === now && alone?.[1] !== "next ") ? year : year + 1;
    const first = `${String(y)}-${String(month).padStart(2, "0")}-01`;
    return y * 12 + month >= year * 12 + now && dayNumber(first) - dayNumber(on) <= MOST_DAYS ? monthOf(first) : null;
  }
  const between = span(words, on);
  if (between !== null) return between;
  // A date as written, maybe after its weekday ("Friday Dec 18"): a weekday that isn't the date's is no date.
  const withWeekday = /^([a-z]+) (.+)$/.exec(words);
  const saidWeekday = withWeekday?.[1] === undefined ? undefined : WEEKDAYS.get(withWeekday[1]);
  const date = writtenDate(saidWeekday === undefined ? words : (withWeekday?.[2] ?? ""), on);
  if (date === undefined || date === null) return null;
  return saidWeekday === undefined || weekdayOf(date) === saidWeekday ? day(date) : null;
}

// The date some words name, read against `writtenOn`, or null. "Today" and "tonight" are null: the written day is
// already the line's day.
export function lineDate(said: string, writtenOn: string): LineDate | null {
  return dated(withoutLeads(plain(said, true)), writtenOn);
}

function dated(words: string, writtenOn: string): LineDate | null {
  const read = readPlain(words, writtenOn);
  return read === null ? null : { ...read, sure: !guessed(words) };
}

// Whether words found in a typed line are a date there, and not an everyday word or a name: "June said hi", "this
// may take a while", "I sat down", "the 3rd time" aren't. A month alone needs its full name and "in" or a year; a
// short weekday or a day of the month needs "on" or another date lead ("on sat", "by the 7th", "next fri"). `next`
// is the word after the date words, if any.
function standsAlone(words: string, next: string | undefined): boolean {
  const core = withoutLeads(words);
  const led = DATE_LEADS.has(words.split(" ")[0] ?? "") && core !== words;
  if (/^(?:the )?\d{1,2}(?:st|nd|rd|th)$/.test(core)) return led && (next === undefined || !COUNTED.has(next.toLowerCase()));
  const weekday = /^(this |next |last )?([a-z]+)(?: (?:night|morning|afternoon|evening))?$/.exec(core);
  if (weekday?.[2] !== undefined && WEEKDAYS.has(weekday[2]) && !FULL_WEEKDAYS.has(weekday[2])) return led || weekday[1] === "next ";
  const month = /^(in |this |next )?([a-z]+)( \d{4})?$/.exec(core);
  if (month?.[2] !== undefined && MONTHS.has(month[2])) {
    if (!FULL_MONTHS.has(month[2])) return false;
    return month[3] !== undefined || month[1] === "in " || (month[1] !== undefined && month[2] !== "may");
  }
  if (!core.includes(" ")) return FULL_WEEKDAYS.has(core) || ["tomorrow", "yesterday", "christmas", "halloween"].includes(core);
  return true;
}

// The date words without their lead word, made plain: "on Friday" and "friday" are the same date words.
export const dateCore = (words: string): string => withoutLeads(plain(words));

// The dates in a line as typed, up to `most` (a line shows 2), in the order the words come: at each word, the longest
// words from there that are a date.
export function datesIn(text: string, writtenOn: string, most = MOST_DATES): FoundDate[] {
  const tokens = [...text.matchAll(/[A-Za-z0-9]+(?:['‘’][A-Za-z]+)?|[-–]/g)];
  const found: FoundDate[] = [];
  for (let i = 0; i < tokens.length && found.length < most; ) {
    let taken = 0;
    for (let n = Math.min(MOST_WORDS, tokens.length - i); n >= 1 && taken === 0; n -= 1) {
      const first = tokens[i];
      const last = tokens[i + n - 1];
      if (first === undefined || last === undefined) break;
      const words = text.slice(first.index, last.index + last[0].length);
      const typed = plain(words);
      const read = standsAlone(typed, tokens[i + n]?.[0]) ? dated(withoutLeads(typed), writtenOn) : null;
      if (read !== null) {
        found.push({ ...read, words, at: first.index });
        taken = n;
      }
    }
    i += Math.max(taken, 1);
  }
  return found;
}
