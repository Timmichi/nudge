import { localAt, momentOf, promiseMoment, type Ping } from "./reminders.js";
import { addDays, dayNumber } from "./today.js";

// The day a few words mean (specs/010-nudge-agent, "The AI calls"; Tim's answers of 2026-12-17 in evals.md). The model
// copies the user's day words ("next Friday", "this weekend") and this code picks the date, so the same words give
// the same day every time. Days are Nudge days (YYYY-MM-DD); `today` is the user's.

// Maps, so a word like "constructor" is just an unknown word (from /code-review).
export const WEEKDAYS = new Map<string, number>(Object.entries({
  sunday: 0, sun: 0,
  monday: 1, mon: 1,
  tuesday: 2, tue: 2, tues: 2,
  wednesday: 3, wed: 3,
  thursday: 4, thu: 4, thur: 4, thurs: 4,
  friday: 5, fri: 5,
  saturday: 6, sat: 6,
}));
export const MONTHS = new Map<string, number>(
  ["january", "february", "march", "april", "may", "june", "july", "august", "september", "october", "november", "december"].flatMap(
    (name, i) => [[name, i + 1], [name.slice(0, 3), i + 1]] as [string, number][],
  ).concat([["sept", 9]]),
);
const COUNTS = new Map<string, number>(Object.entries({
  a: 1, an: 1, one: 1, two: 2, three: 3, four: 4, five: 5, six: 6, seven: 7, eight: 8, nine: 9, ten: 10, eleven: 11,
  twelve: 12,
}));
// The furthest ahead a day may be: a promise or reminder ten years out is a slip, and a bigger count breaks the date.
const MOST_DAYS = 3660;
// How many letters to add, take out, change or swap with the one beside it to turn one word into the other. Its own
// copy of the one in friend-names.ts, which the friend-picking change (#658) takes out.
function edits(a: string, b: string): number {
  const x = Array.from(a);
  const y = Array.from(b);
  // table[i][j]: the edits from the first i letters of a to the first j letters of b.
  const table = Array.from({ length: x.length + 1 }, (_, i) => Array.from({ length: y.length + 1 }, (_, j) => (i === 0 ? j : i)));
  const at = (i: number, j: number): number => table[i]?.[j] ?? 0;
  for (let i = 1; i <= x.length; i += 1) {
    for (let j = 1; j <= y.length; j += 1) {
      let best = Math.min(at(i - 1, j) + 1, at(i, j - 1) + 1, at(i - 1, j - 1) + (x[i - 1] === y[j - 1] ? 0 : 1));
      if (i > 1 && j > 1 && x[i - 1] === y[j - 2] && x[i - 2] === y[j - 1]) best = Math.min(best, at(i - 2, j - 2) + 1);
      const row = table[i];
      if (row !== undefined) row[j] = best;
    }
  }
  return at(x.length, y.length);
}

// The words a day is said with, each read as it is. A word that is none of them but a letter or two off one of the
// longer ones ("tomorow", "wensday", "Febuary") is that one (typoFixed).
const SAID_AS = new Set([
  ...WEEKDAYS.keys(), ...MONTHS.keys(), ...COUNTS.keys(),
  "today", "tonight", "tomorrow", "weekend", "this", "next", "the", "of", "on", "in",
  "day", "days", "week", "weeks", "month", "months", "night", "morning", "afternoon", "evening",
]);
const TYPO_TARGETS = [...SAID_AS].filter((word) => word.length >= 4);
// As people shorten them.
const SHORT = new Map(Object.entries({ tmrw: "tomorrow", tmr: "tomorrow", tmrow: "tomorrow", tonite: "tonight", nxt: "next" }));

// The word as said, or the one day word it's a slip of: from 6 letters up to 2 letters off, from 4 letters 1 (letters
// swapped count as 1), never under 4, and only when one word is closest ("munday" is as near Monday as Sunday, so neither).
export function typoFixed(word: string): string {
  const short = SHORT.get(word);
  if (short !== undefined) return short;
  if (SAID_AS.has(word) || word.length < 4 || !/^[a-z]+$/.test(word)) return word;
  // "tuesdays" and "weekends" mean every one, a regular promise: never the nearest one (from /code-review).
  if (word.endsWith("s") && SAID_AS.has(word.slice(0, -1))) return word;
  const allowed = (target: string): number => (Math.min(word.length, target.length) >= 6 ? 2 : 1);
  const near = TYPO_TARGETS.map((target) => ({ target, off: edits(word, target) })).filter(({ target, off }) => off <= allowed(target));
  const best = Math.min(...near.map(({ off }) => off));
  const closest = near.filter(({ off }) => off === best);
  return closest.length === 1 && closest[0] !== undefined ? closest[0].target : word;
}

// A month and a day of it, the next one to come: this year's if it's today or later, else next year's. Null if
// there's no such day ("Feb 30").
export function nextDate(month: number, date: number, today: string): string | null {
  const [year = 0] = today.split("-").map(Number);
  for (const y of [year, year + 1]) {
    const day = `${String(y)}-${String(month).padStart(2, "0")}-${String(date).padStart(2, "0")}`;
    if (isDay(day) && dayNumber(day) >= dayNumber(today)) return day;
  }
  return null;
}

// A day of the month alone ("the 3rd", "21st"), or a month and a day as people write them: "Jan 3", "January 3rd 2027", "3 Jan", "the 3rd of January", "1/3", "1/3/27"
// (month first), or a month and a year ("December 2027", its 1st). Without a year, the next one to come; with one,
// that day if it's today or later and within ten years. Undefined when the words aren't a written date at all; null
// when they are one but no such day ("Feb 30", one gone by).
export function writtenDate(words: string, today: string): string | null | undefined {
  const yearPart = "(?: (\\d{4}|\\d{2}))?";
  const dayFirst = new RegExp(`^(?:the )?(\\d{1,2})(?:st|nd|rd|th)?(?: of)? ([a-z]+)${yearPart}$`).exec(words);
  const monthFirst = new RegExp(`^([a-z]+)(?: the)? (\\d{1,2})(?:st|nd|rd|th)?${yearPart}$`).exec(words);
  const slashed = /^(\d{1,2})\/(\d{1,2})(?:\/(\d{4}|\d{2}))?$/.exec(words);
  const monthYear = /^([a-z]+) (\d{4})$/.exec(words);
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
  let parts: [string | undefined, string | undefined, string | undefined] | null = null;
  if (dayFirst !== null && MONTHS.has(dayFirst[2] ?? "")) parts = [String(MONTHS.get(dayFirst[2] ?? "")), dayFirst[1], dayFirst[3]];
  else if (monthFirst !== null && MONTHS.has(monthFirst[1] ?? "")) parts = [String(MONTHS.get(monthFirst[1] ?? "")), monthFirst[2], monthFirst[3]];
  else if (slashed !== null) parts = [slashed[1], slashed[2], slashed[3]];
  else if (monthYear !== null && MONTHS.has(monthYear[1] ?? "")) {
    const first = `${monthYear[2] ?? ""}-${String(MONTHS.get(monthYear[1] ?? "")).padStart(2, "0")}-01`;
    if (today.startsWith(first.slice(0, 7))) return today;
    return isDay(first) && dayNumber(first) > dayNumber(today) && dayNumber(first) - dayNumber(today) <= MOST_DAYS ? first : null;
  }
  if (parts === null) return undefined;
  const [month, date, yearWord] = parts.map(Number);
  if (month === undefined || date === undefined) return null;
  if (yearWord === undefined || Number.isNaN(yearWord)) return nextDate(month, date, today);
  const day = `${String(yearWord < 100 ? 2000 + yearWord : yearWord)}-${String(month).padStart(2, "0")}-${String(date).padStart(2, "0")}`;
  return isDay(day) && dayNumber(day) >= dayNumber(today) && dayNumber(day) - dayNumber(today) <= MOST_DAYS ? day : null;
}

export const countOf = (word: string): number | undefined => COUNTS.get(word) ?? (/^\d{1,4}$/.test(word) ? Number(word) : undefined);

export const weekdayOf = (day: string): number => new Date(`${day}T12:00:00Z`).getUTCDay();
// A real calendar date: "2026-02-30" and "2031-07-32" aren't.
export function isDay(day: string): boolean {
  const date = new Date(`${day}T12:00:00Z`);
  return /^\d{4}-\d{2}-\d{2}$/.test(day) && !Number.isNaN(date.getTime()) && date.toISOString().startsWith(day);
}

// The same day of the month `months` later, or that month's last day ("in a month" on Jan 31 is Feb 28).
export function addMonths(day: string, months: number): string {
  const [year = 0, month = 1, date = 1] = day.split("-").map(Number);
  const last = new Date(Date.UTC(year, month - 1 + months + 1, 0)).getUTCDate();
  return new Date(Date.UTC(year, month - 1 + months, Math.min(date, last))).toISOString().slice(0, 10);
}

// "Friday" and "this Friday" are the nearest one, today included; "next Friday" is the Friday of next week, weeks
// starting on Monday, so said on a Wednesday it's 9 days away (question 4). "tonight" is today and "tomorrow night"
// tomorrow (question 2); "this weekend" is Saturday, or today said on a weekend (question 3), and "next weekend" next
// week's Saturday. "in 2 weeks" counts from today. A date is taken as written, if it's today or later and within ten
// years (a wrong year copied is no day). Anything else is null: the card then asks which day.
// "by" or "before" a day is that day ("sign up before 1/9").
export function dayFor(said: string, today: string): string | null {
  const words = spoken(withoutBy(said));
  if (isDay(words)) return dayNumber(words) >= dayNumber(today) && dayNumber(words) - dayNumber(today) <= MOST_DAYS ? words : null;
  // A date as written, maybe after its weekday ("Friday Dec 18"): a weekday that isn't the date's is no day.
  const withWeekday = /^([a-z]+) (.+)$/.exec(words);
  const saidWeekday = withWeekday?.[1] === undefined ? undefined : WEEKDAYS.get(withWeekday[1]);
  const date = writtenDate(saidWeekday === undefined ? words : (withWeekday?.[2] ?? ""), today);
  if (date !== undefined) return date === null || saidWeekday === undefined || weekdayOf(date) === saidWeekday ? date : null;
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
  // A month alone ("in March") is its 1st, the next one to come; the month we're in is today (its 1st has passed).
  const month = MONTHS.get(words.replace(/^in /, ""));
  if (month !== undefined) {
    const [year = 0, now = 1] = today.split("-").map(Number);
    if (month === now) return today;
    return `${String(month > now ? year : year + 1)}-${String(month).padStart(2, "0")}-01`;
  }
  const later = /^in (\d+|[a-z]+) (day|week|month)s?$/.exec(words);
  const count = later?.[1] === undefined ? undefined : countOf(later[1]);
  if (later === null || count === undefined) return null;
  const days = count * (later[2] === "month" ? 31 : later[2] === "week" ? 7 : 1);
  if (days > MOST_DAYS) return null;
  return later[2] === "month" ? addMonths(today, count) : addDays(today, count * (later[2] === "week" ? 7 : 1));
}

// Day words as people type them, made plain: "on Friday", "nxt fri", "this wknd", "Friday next week", "just this Friday".
function spoken(said: string): string {
  return said
    .trim()
    .toLowerCase()
    .replace(/[.,]/g, " ")
    .trim()
    .replace(/\s+/g, " ")
    .replace(/\b(wknd|wkend|week-end)\b/, "weekend")
    .split(" ")
    .map(typoFixed)
    .join(" ")
    .replace(/^(?:just|only) (?:once )?| only$/g, "")
    .replace(/^on /, "")
    .replace(/^([a-z]+) (?:of )?next week$/, "next $1");
}

export const withoutBy = (said: string): string => said.trim().replace(/^(?:by|before)\s+/i, "");

// Words that cover more than one day, which dayFor reads as one: a weekend, a month alone, or weeks or months from now
// ("this weekend" is Saturday, "in March" its 1st, "December 2027" too). The day is Nudge's guess, and the card shows it with a "?" (spec
// 010, "A guessed day or time"). Words that name one day ("Saturday", "Dec 26", "in 3 days") aren't.
export function dayGuessed(said: string): boolean {
  const words = spoken(withoutBy(said));
  // A month alone or with its year ("in March", "December 2027").
  const month = MONTHS.has(words.replace(/^in /, "").replace(/ \d{4}$/, ""));
  return /^((this |the )?weekend|next weekend)$/.test(words) || month || /^in (\d+|[a-z]+) (week|month)s?$/.test(words);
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
// before", "2 days before", "a week before", "the month before", "that morning"), so a reminder for a plan lands where
// the plan is. Counted back past today it's today, as a reminder made by hand (defaultReminderPings). A card day that
// isn't one is null.
export function pingDayFor(said: string, today: string, cardDay: string | null): string | null {
  const words = said.trim().toLowerCase().replace(/\s+/g, " ").replace(/^(?:the|that) /, "");
  const sameDay = /^(same day|day|day of|morning|morning of|evening|afternoon)$/.test(words);
  const before = /^(?:(\d{1,2}|[a-z]+) (day|night|evening|week|month)s?|(day|night|evening|week|month)) before$/.exec(words);
  const count = before === null ? undefined : countOf(before[1] ?? "one");
  const unit = before?.[2] ?? before?.[3];
  if (!sameDay && count === undefined) return dayFor(words, today);
  if (cardDay === null || !isDay(cardDay)) return null;
  if (sameDay) return cardDay;
  const back = -(count ?? 0);
  const day = unit === "month" ? addMonths(cardDay, back) : addDays(cardDay, back * (unit === "week" ? 7 : 1));
  return dayNumber(day) < dayNumber(today) ? today : day;
}

// The date the model read a day's words as, with its year put right: near New Year it writes the year that is ending for
// a day in the next one ("Saturday" on Dec 30, 2026 as 2026-01-02; Dec 28's real-AI run). A date gone by that comes
// around again within a month of `from` is that one. Any other stays ("Noah had surgery March 5"), and so does one whose
// words say its year or that it's behind you ("Jan 5, 2026", "last January").
// A month alone ("2027-05" for "in 4 months") is code's day when that's in it.
export function inComingYear(date: string, words: string, from: string): string {
  if (/^\d{4}-\d{2}$/.test(date)) {
    const read = dayFor(words, from);
    return read?.startsWith(date) === true ? read : date;
  }
  if (!isDay(date) || date >= from || /\b(?:\d{4}|last|ago)\b/i.test(words)) return date;
  const yearOn = addMonths(date, 12);
  return yearOn >= from && yearOn <= addMonths(from, 1) ? yearOn : date;
}

// The day code read from the words, checked against the date the model read them as: code's when they agree or the
// model gave none; null when they disagree or code can't read the words, so the card asks which day (Tim, 2026-12-20:
// dates are worked out by code, and never silently one of two). The one exception is `miscounted`.
// A month alone said in that month is today for code and its 1st for the model (the prompt says a month alone is its
// 1st), so `alsoRead` (monthFirstIfThisMonth) is the one other date the model may have read.
export function agreedDay(read: string | null, modelRead: string | null, alsoRead: string | null = null): string | null {
  if (read === null) return null;
  return modelRead === null || modelRead === read || modelRead === alsoRead ? read : null;
}

// A message's words, plain ("1/8" stays one).
const wordsOf = (text: string): string[] => text.toLowerCase().split(/[^\p{L}\p{N}/]+/u).filter((word) => word !== "");

// A card's own day: the words for it, and the date the model read them as.
export interface CardDay {
  said: string;
  modelRead: string;
}

// The plain weekday a card's words are ("Friday", "on Friday", "this Friday"), its date by code, and how many days off
// the model's date is; null for any other words.
function weekdayRead({ said, modelRead }: CardDay, today: string) {
  const name = spoken(said).replace(/^this /, "");
  const weekday = WEEKDAYS.get(name);
  const day = weekday === undefined ? null : dayFor(name, today);
  return weekday === undefined || day === null ? null : { name, weekday, day, off: dayNumber(modelRead) - dayNumber(day) };
}

// The plain weekdays that aren't another day for this card: its own first, then each one with a card of its own that the
// model has right or off the same way ("help Noah move Saturday and Sunday" read as Sunday and Monday). Empty when this
// card's words aren't one.
export function weekdaysBeside(card: CardDay, cards: CardDay[], today: string) {
  const own = weekdayRead(card, today);
  if (own === null) return [];
  return [own, ...cards.flatMap((other) => weekdayRead(other, today) ?? [])].filter(({ off }) => off === 0 || off === own.off);
}

// Whether the model's date is its own miscount, so code's is kept (spec 010, "Days and times come from code"): it's the
// day right before or after code's ("Friday" on Wed, Dec 30, 2026 read as Jan 2), and `said` is one plain weekday
// ("Friday", "fri", "on Friday", "this Friday") typed in this message, the last of `yours`, with nothing else in it that
// names another day or moves this one, and no "the day after" in your messages up to it. A date further off may be right:
// "next week" was said a message ago (all from /code-review).
// `cards` are the days of every card in the answer (weekdaysBeside).
export function miscounted(modelRead: string, said: string, yours: string[], today: string, cards: CardDay[] = []): boolean {
  const days = weekdaysBeside({ said, modelRead }, cards, today);
  const own = days[0];
  if (own === undefined || Math.abs(own.off) !== 1) return false;
  // The model's own word counts too, for a typo it copied ("firday").
  const copied = wordsOf(said).at(-1);
  const isIt = (word: string): boolean => WEEKDAYS.get(word) === own.weekday || word === copied;
  const nameOf = (word: string): string | undefined => (isIt(word) ? own.name : days.find((read) => read.weekday === WEEKDAYS.get(word))?.name);
  const message = yours.at(-1) ?? "";
  const typed = wordsOf(message);
  if (!typed.some(isIt)) return false;
  // "before our Friday dinner", or "the day after the party", then "Friday" when Nudge asks when the party is.
  const upToIt = [...yours.slice(0, -1).flatMap(wordsOf), ...typed.slice(0, typed.findLastIndex((word) => nameOf(word) !== undefined))];
  if (upToIt.some((word) => ["before", "after", "prior", "later"].includes(word))) return false;
  // A date in figures: "2027-01-02", "1.2".
  if (/\d[-.]\d/.test(message)) return false;
  // "text" is a letter off "next" ("send Noah a text Friday").
  const words = typed.map((word) => nameOf(word) ?? (word === "text" ? word : typoFixed(word)));
  const name = `(${days.map((read) => read.name).join("|")})`;
  // More words the model may leave out of the day's: "a week from Friday", "the Friday after next", "the second", "New
  // Year's Eve". "Remind me the day before" is a ping, so it moves nothing.
  const moved = new RegExp(
    `\\b(from|last|following|not) (this )?${name}\\b|\\bthe ${name} after\\b|(?<!\\bremind me )\\bthe day (before|after)\\b|` +
      "(?<!\\bthis )\\b(week|month)s?\\b|\\beve\\b|\\b(first|second|third|fourth|fifth|sixth|seventh|eighth|ninth|tenth|eleventh|twelfth|\\w+(teenth|tieth))\\b",
  );
  if (moved.test(words.join(" "))) return false;
  // Up to 4 words in a row that code reads as another day ("next friday", "saturday", "the 8th", "in 2 weeks"). A month
  // alone isn't one: June is also a friend.
  const another = (part: string[]): boolean => {
    if (!part.every((word) => SAID_AS.has(word) || /^\d/.test(word)) || MONTHS.has(part.join(" "))) return false;
    const read = dayFor(part.join(" "), today);
    return read !== null && !days.some(({ day }) => day === read);
  };
  return !words.some((_, i) => [1, 2, 3, 4].some((count) => another(words.slice(i, i + count))));
}

// The 1st of this month when the words are the month we're in alone ("in December" said in December), else null.
export function monthFirstIfThisMonth(said: string, today: string): string | null {
  const month = MONTHS.get(withoutBy(said).toLowerCase().replace(/\s+/g, " ").replace(/^(?:in|on) /, ""));
  return month === Number(today.slice(5, 7)) ? `${today.slice(0, 8)}01` : null;
}

// Minutes as they're said after an hour ("seven thirty", "seven oh five").
const MINUTES = new Map<string, string>(Object.entries({
  "oh five": "05", ten: "10", fifteen: "15", twenty: "20", "twenty five": "25", thirty: "30", "thirty five": "35",
  forty: "40", "forty five": "45", fifty: "50", "fifty five": "55",
}));
const HOUR = [...COUNTS.keys()].filter((word) => word !== "a" && word !== "an").join("|");
const SPOKEN_TIME = new RegExp(`\\b(${HOUR})(?:[ -](${[...MINUTES.keys()].sort((a, b) => b.length - a.length).join("|")}))?\\b`);
const PAST_OR_TO = new RegExp(`\\b(half|quarter|a quarter) (past|to) (${HOUR}|\\d{1,2})\\b`);

// A time said in words, as dictation writes it, put in digits: "seven" is "7", "seven thirty" "7:30", "half past seven"
// "7:30", "quarter to seven" "6:45". Other words stay as they are.
function inDigits(words: string): string {
  const plain = words.replace(/twenty-five|thirty-five|forty-five|fifty-five/g, (minutes) => minutes.replace("-", " "));
  const part = PAST_OR_TO.exec(plain);
  const hour = countOf(part?.[3] ?? "") ?? 0;
  const before = part?.[2] === "to";
  // The hour before 12 and 5 is in another half of the day ("quarter to 12 pm" is in the morning, "quarter to five at
  // night" isn't 4 AM). Those, "half to seven" and "quarter past 15" are left for timeGuessed.
  const crosses = before && ((hour === 12 && !plain.endsWith(part[0])) || (hour === 5 && /night$/.test(plain)));
  if (part !== null && hour >= 1 && hour <= 12 && !(before && part[1] === "half") && !crosses) {
    return plain.replace(part[0], `${String(before ? (hour === 1 ? 12 : hour - 1) : hour)}:${part[1] === "half" ? "30" : before ? "45" : "15"}`);
  }
  return plain.replace(SPOKEN_TIME, (_, hour: string, minutes?: string) =>
    `${String(COUNTS.get(hour))}${minutes === undefined ? "" : `:${MINUTES.get(minutes) ?? "00"}`}`);
}

// The times some words can mean, as HH:MM: one with am or pm, a 24-hour time, "noon" or "midnight"; two for an hour
// from 1 to 11 said without am or pm ("7", "at 7:30", "7ish", "seven"), morning and evening; none for words that aren't
// a time.
export function timesIn(said: string): string[] {
  const words = inDigits(said.trim().toLowerCase().replace(/\s+/g, " ")).replace(/^(at|around|about) /, "").replace(/ ?(ish|o'clock)$/, "");
  if (words === "noon" || words === "midday") return ["12:00"];
  if (words === "midnight") return ["00:00"];
  const found = /^(\d{1,2})(?:[:.]([0-5]\d))? ?(a\.?m?\.?|p\.?m?\.?|in the morning|in the evening|at night|tonight)?$/.exec(words);
  if (found?.[1] === undefined) return [];
  const hours = Number(found[1]);
  const minutes = found[2] ?? "00";
  const at = (h: number): string => `${String(h).padStart(2, "0")}:${minutes}`;
  const half = found[3];
  if (half !== undefined) {
    if (hours < 1 || hours > 12) return [];
    // At night, 12 is midnight and 1 to 4 the small hours ("1 at night"); 5 to 11 the evening.
    if (half === "at night" || half === "tonight") return [at(hours === 12 ? 0 : hours <= 4 ? hours : hours + 12)];
    return [at((hours % 12) + (half.startsWith("p") || half === "in the evening" ? 12 : 0))];
  }
  if (hours > 23) return [];
  // "07:00" and "19:00" as written; "12" is noon.
  if (hours === 0 || hours >= 12 || found[1].length === 2 && found[1].startsWith("0")) return [at(hours)];
  return [at(hours), at(hours + 12)];
}

// Words that say how long, not when: "an hour later", "back 30 minutes".
export function saysHowLong(said: string): boolean {
  return /(?:\b|\d)(?:hours?|hrs?|minutes?|mins?)\b/i.test(said);
}

// Whether `to` is `from` moved by just what the words say, in one plain length and one way ("an hour later", "back half an
// hour"). False for any other words, those that don't say which way ("an hour"), and past midnight or the 3 AM your day
// ends at, where the day may change too: a time moved by those is the model's reading, Nudge's guess.
export function movedBy(said: string, from: string, to: string): boolean {
  // "1hr" and "30min" as "1 hr" and "30 min".
  const words = said.trim().toLowerCase().replace(/\s+/g, " ").replace(/(\d)(?=[a-z])/g, "$1 ");
  const found = /^(?:(back|up) )?(half an|\d{1,3}|[a-z]+) (hour|hr|minute|min)s?(?: (later|earlier))?$/.exec(words);
  if (found === null) return false;
  const [, push, count = "", unit = "", laterOrEarlier] = found;
  const way = laterOrEarlier ?? (push === undefined ? undefined : push === "back" ? "later" : "earlier");
  const number = count === "half an" ? 0.5 : /^\d/.test(count) ? Number(count) : Number(countOf(count) ?? MINUTES.get(count));
  const inMinutes = (time: string): number => Number(time.slice(0, 2)) * 60 + Number(time.slice(3));
  const moved = inMinutes(to) - inMinutes(from);
  const length = number * (unit.startsWith("h") ? 60 : 1);
  if (way === undefined || (from < "03:00") !== (to < "03:00")) return false;
  return moved === (way === "later" ? length : -length);
}

// Words with a number that code can't read as a time ("after 7", "by 7"): the time is the model's reading, Nudge's guess,
// and the card shows it with a "?" (spec 010, "A guessed day or time"). Not a bare clock time that can't exist ("25:00",
// "13pm", "0 pm"), which is no time at all.
export function timeGuessed(said: string): boolean {
  if (timesIn(said).length > 0) return false;
  const bare = /^(?:(?:at|around|about) )?\d{1,2}(?:[:.]\d{1,2})? ?(?:[ap]\.?m?\.?|in the (?:morning|evening)|at night|tonight)?(?: ?(?:ish|o'clock))?$/i;
  const words = inDigits(said.trim().toLowerCase().replace(/\s+/g, " "));
  return !bare.test(words) && /\d/.test(words);
}

// A card's time from the user's words for it and the model's reading (HH:MM): the one time the words mean, if the
// model's agrees or it gave none; for "7" with no am or pm, the model's pick of the two, or the evening one when it
// gave none (spec 010, "Days and times come from code"). Words with a number that code can't read ("after 7", "by
// 7") take the model's reading (timeGuessed). Null when the words aren't a time or the model read a time the words can't
// mean: the card then has no time.
export function agreedTime(said: string | null, modelRead: string | null): string | null {
  if (said === null) return null;
  const times = timesIn(said);
  // A bare clock time that can't exist ("25:00", "13pm", "0 pm") is no time, whatever the model read. Other words with a
  // number code can't read ("after 7", "by 7"): the model's reading, as with no words.
  if (times.length === 0) return timeGuessed(said) ? modelRead : null;
  if (modelRead === null) return times.at(-1) ?? null;
  return times.includes(modelRead) ? modelRead : null;
}
