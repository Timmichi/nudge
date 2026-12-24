// The repeat a few words mean (specs/016-repeats, "Tell Nudge"), as day-words.ts does for a day. The model copies the
// words ("every other Tuesday until Dec 31") and this code makes the repeat, so the same words give the same dates every
// time. Words that could mean two things ("every weekend", "every second Tuesday") give null: the card then asks.
import { countOf, dayFor, dayGuessed, typoFixed, WEEKDAYS, weekdayOf } from "./day-words.js";
import { nextDate, type Repeat } from "./repeats.js";
import { addDays } from "./today.js";

type Rule = { every: "day" } | { every: "week"; interval: 1 | 2; weekdays: number[] } | { every: "month"; monthDay: number };

// The repeat as people say it, in one plain form: "Daily" is "every day".
function spoken(said: string): string {
  return said
    .replace(/[.,/&]/g, " ")
    .replace(/\beveryday\b|\bdaily\b/, "every day")
    .replace(/\bweekly\b/, "every week")
    .replace(/\bmonthly\b/, "every month")
    .replace(/\beach\b|\bonce an?\b/g, "every")
    // Before the typos: "midday" is two letters from "monday".
    .replace(/\bmidday\b/, "noon")
    .trim()
    .split(/\s+/)
    .map(typoFixed)
    .join(" ")
    .replace(/^on /, "");
}

// When in the day it is, at the words' end: the card's time says that.
const PART = / (?:morning|noon|afternoon|evening|night)(s?)$/;

// The days of the week listed ("tuesday and thursday", "mon wed fri"), or null when another word is in there. `every`:
// whether they're said as every one ("tuesdays"), or there are two or more; "Tuesday" alone is one day.
function weekdaysIn(words: string): { days: number[]; every: boolean } | null {
  const names = words.split(" ").filter((word) => word !== "and" && word !== "every");
  const days = names.map((name) => WEEKDAYS.get(name) ?? WEEKDAYS.get(name.replace(/s$/, "")));
  const known = days.filter((day) => day !== undefined);
  if (known.length === 0 || known.length < days.length) return null;
  return { days: [...new Set(known)].sort((a, b) => a - b), every: known.length > 1 || names.some((name) => !WEEKDAYS.has(name)) };
}

// `from`: the day "every week" and "every month" take their day from.
function ruleFor(words: string, from: string): Rule | null {
  if (/^every (day|morning|noon|afternoon|evening|night)$/.test(words)) return { every: "day" };

  if (words === "every month") return { every: "month", monthDay: Number(from.slice(8)) };
  if (/^(the )?last day of (every|the) month$/.test(words)) return { every: "month", monthDay: 31 };
  const date = /^every month on (?:the )?(\d{1,2})(?:st|nd|rd|th)?$/.exec(words) ?? /^(?:the )?(\d{1,2})(?:st|nd|rd|th)? of (?:every|the) month$/.exec(words);
  if (date !== null) {
    const monthDay = Number(date[1]);
    return monthDay >= 1 && monthDay <= 31 ? { every: "month", monthDay } : null;
  }

  // "every tuesday night" and "tuesday nights" are every Tuesday.
  const part = PART.exec(words);
  const days = part === null ? words : words.slice(0, part.index);
  if (/^(every )?weekdays$|^every weekday$/.test(days)) return { every: "week", interval: 1, weekdays: [1, 2, 3, 4, 5] };

  const weeks = /^every (?:([a-z]+|\d+) )?weeks?(?: on (.+))?$/.exec(days);
  if (weeks !== null) {
    const interval = weeks[1] === undefined ? 1 : weeks[1] === "other" ? 2 : countOf(weeks[1]);
    const weekdays = weeks[2] === undefined ? [weekdayOf(from)] : weekdaysIn(weeks[2])?.days;
    return weekdays !== undefined && (interval === 1 || interval === 2) ? { every: "week", interval, weekdays } : null;
  }

  const other = /^every other (.+)$/.exec(days);
  const listed = weekdaysIn(other?.[1] ?? days);
  if (listed === null || !(listed.every || part?.[1] === "s" || days.startsWith("every "))) return null;
  return { every: "week", interval: other === null ? 1 : 2, weekdays: listed.days };
}

// `cardDay`: the first date asked for, the card's own day; today when it has none. "For 2 weeks" counts from it.
export function repeatFor(said: string, today: string, cardDay: string | null): Repeat | null {
  const all = said
    .trim()
    .toLowerCase()
    .replace(/\s+/g, " ")
    .replace(/\b(mon|monday)s? ?(?:to|through|thru|-|–) ?(fri|friday)s?\b/, "weekdays");
  const ending = /^(.+?) (until|till|til|through|thru|for)(?: the next)? (.+)$/.exec(all);
  const words = spoken(ending?.[1] ?? all);
  const startsOn = cardDay ?? today;
  const rule = ruleFor(words, startsOn);
  if (rule === null) return null;
  const repeat: Repeat = { ...rule, startsOn, endsOn: null };
  if (ending === null) return repeat;

  const [, , how = "", end = ""] = ending;
  // "Tuesday through Friday" is four days a week, not Tuesdays that end on a Friday.
  const lastWord = words.replace(PART, "").split(" ").at(-1) ?? "";
  if (how.startsWith("thr") && weekdaysIn(lastWord) !== null && weekdaysIn(spoken(end).replace(PART, "")) !== null) return null;

  // "for 4 weeks" counts from the first date, so every Tuesday for 4 weeks is 4 Tuesdays. "until March" doesn't say
  // which day, so it's no end.
  const first = nextDate(repeat, startsOn);
  if (first === null || dayGuessed(end)) return null;
  const after = how === "for" ? dayFor(`in ${end}`, first) : null;
  const endsOn = how === "for" ? (after === null ? null : addDays(after, -1)) : dayFor(end, today);
  if (endsOn === null) return null;
  // One date is no repeat: "until Thursday" said on a Thursday.
  const ended: Repeat = { ...repeat, endsOn };
  return nextDate(ended, addDays(first, 1)) === null ? null : ended;
}
