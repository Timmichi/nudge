// The repeat a chat card's words say (specs/016-repeats, "Tell Nudge"). The answer's form has no room for a field of its
// own (test/tell-format.test.ts), so the model copies your repeat words as the card's day ("every Tuesday"), with the
// first date as its reading. Code makes the repeat and works out that first date.
import { dayFor, isDay, miscounted, pingDayFor, weekdayOf, type CardDay } from "../../rules/day-words.js";
import { repeatFor, saysRepeat } from "../../rules/repeat-words.js";
import { nextDate, startingFrom, type Repeat } from "../../rules/repeats.js";
import { addDays, dayNumber } from "../../rules/today.js";
import type { PingForm } from "./tell-cards.js";

// The save takes pings up to a week before each date (regulars/shape.ts).
export const DAYS_BEFORE_MAX = 7;
const WEEKDAY = ["sunday", "monday", "tuesday", "wednesday", "thursday", "friday", "saturday"];

export interface RepeatOnCard {
  // Null when code can't read the words, or the model read them another way: the card asks "Repeats?".
  repeat: Repeat | null;
  // The first date it makes. With no repeat, the day the card had or the model read, to go on from.
  day: string;
  // The first date before a time gone by today moved it: the one the model's words for a ping count from.
  readDay: string;
}

interface Said {
  words: string;
  modelDay: string | null;
  // The day the words count from: today, or the day of the note they're in.
  from: string;
  // The open card's day, which a repeat added to it starts on, and whether it repeats already.
  openDay: string | null;
  openRepeats: boolean;
  // The card's own time on its day, or its pings: once all have gone by today, the first date is a later one.
  timed: PingForm[];
}

const onItsDays = (repeat: Repeat, day: string): boolean => nextDate({ ...repeat, startsOn: day }, day) === day;
const countedOff = (repeat: Repeat, modelDay: string, yours: string[], from: string): boolean =>
  repeat.every === "week" && repeat.weekdays.some((day) => miscounted(modelDay, WEEKDAY[day] ?? "", yours, from));

// Whether the model miscounted the day a card's words say (rules/day-words.ts, miscounted), also one of a repeat's:
// "friday", "every other Friday".
export function dayMiscounted(modelDay: string, words: string, yours: string[], from: string, cards: CardDay[]): boolean {
  const repeat = saysRepeat(words) ? repeatFor(words, from, from) : null;
  return repeat === null ? miscounted(modelDay, words, yours, from, cards) : countedOff(repeat, modelDay, yours, from) && !onItsDays(repeat, modelDay);
}

// Whether the model's date is one of the repeat's. A start you said ("starting Monday") has to match too; with none,
// only the day of the week or month does, as the model may count from another day than the open card's.
function agrees(repeat: Repeat, start: string, modelDay: string, from: string, yours: string[]): boolean {
  if (repeat.startsOn !== start) return modelDay === repeat.startsOn || nextDate(repeat, modelDay) === modelDay;
  return onItsDays(repeat, modelDay) || countedOff(repeat, modelDay, yours, from);
}

// The days a repeat falls on, whenever it starts and ends.
const daysOf = (repeat: Repeat | null): string | null => (repeat === null ? null : JSON.stringify({ ...repeat, startsOn: null, endsOn: null }));

// The day a new repeat counts from: today, or the open card's day. A card that repeats already keeps its first date
// through a change it still falls on ("every week", "until Dec 31"); new days ("Mondays") start on the first of them, or
// on the model's date.
function startOf({ words, from, openDay, openRepeats }: Said, modelDay: string | null): string {
  if (openDay === null || openDay <= from) return from;
  const fallsOn = (day: string) => {
    const read = repeatFor(words, from, day);
    return read !== null && nextDate(read, day) === day;
  };
  if (!openRepeats || fallsOn(openDay)) return openDay;
  return modelDay !== null && modelDay > from && fallsOn(modelDay) ? modelDay : from;
}

// How many days before one of the repeat's dates a named day is: Monday is 1 before every Tuesday, the 10th 5 before
// every 15th. 1 AM on Wednesday is still Tuesday night's, so -1.
function daysBefore(repeat: Repeat, day: string, time: string | null): number {
  const to = (from: string) => {
    const next = nextDate({ ...repeat, ...(repeat.every === "week" ? { interval: 1 } : {}), startsOn: from, endsOn: null }, from);
    return next === null ? 0 : dayNumber(next) - dayNumber(from);
  };
  return to(day) > 0 && time !== null && time < "03:00" && to(addDays(day, -1)) === 0 ? -1 : to(day);
}

export function repeatOnCard(said: Said, context: { today: string; timeZone: string; yours: string[] }, now: Date): RepeatOnCard {
  const { words, from, openDay, timed } = said;
  const { today, timeZone } = context;
  // A date the model wrote another way ("next Tue") is none.
  const modelDay = said.modelDay !== null && isDay(said.modelDay) ? said.modelDay : null;
  // The first date whose pings haven't all gone by.
  const firstMade = (repeat: Repeat, on: RepeatOnCard, asked = timed): string | null => {
    const pings = pingsOfRepeat(asked, on, from).flatMap(({ day, time }) => {
      const pingDay = pingDayFor(day, addDays(on.readDay, -DAYS_BEFORE_MAX), on.readDay) ?? on.readDay;
      return time === null ? [] : [{ daysBefore: Math.max(0, dayNumber(on.readDay) - dayNumber(pingDay)), time }];
    });
    return startingFrom(repeat, { time: null, on: true, pings }, timeZone, today, now)?.startsOn ?? null;
  };
  // "Every weekend" waits on a Saturday or Sunday while it asks: the open card's, the model's, or the coming one.
  const weekendDays = [openDay, modelDay].filter((d) => d !== null && [0, 6].includes(weekdayOf(d)));
  const everyWeekend = /^(?:on )?(?:(?:every|each)(?: other)? weekend|weekends)$/i.test(words.trim());
  const day = (everyWeekend ? [...weekendDays, openDay, dayFor("weekend", today)] : [modelDay, openDay]).find((d) => d !== null && d >= today) ?? today;
  const asks = { repeat: null, day, readDay: day };
  // Asked how often, the card goes on from a day with every ping still to come, so no time you gave is lost.
  const toCome = timed.map((ping) => firstMade({ every: "day", startsOn: day, endsOn: null }, asks, [ping]) ?? day);
  asks.day = [day, ...toCome].sort().at(-1) ?? day;
  const start = startOf(said, modelDay);
  const read = repeatFor(words, from, start);
  if (read === null || (modelDay !== null && !agrees(read, start, modelDay, from, context.yours))) return asks;
  const readDay = nextDate(read, today);
  const startsOn = readDay === null ? null : firstMade(read, { repeat: read, day: readDay, readDay });
  // "For 2 weeks" counts from the first date made.
  const again = startsOn === null ? null : repeatFor(words, from, start, startsOn);
  if (readDay === null || startsOn === null || again === null) return asks;
  const repeat = { ...read, endsOn: again.endsOn };
  const first = nextDate(repeat, startsOn > today ? startsOn : today);
  // One date left is no repeat.
  if (first === null || nextDate(repeat, addDays(first, 1)) === null) return asks;
  return { repeat: { ...repeat, startsOn: first }, day: first, readDay };
}

// The pings of a card that repeats, said from its first date: a repeat's pings are a rule for every date, so "every day"
// and "Tuesday" are the day itself, and "Monday" for every Tuesday is the day before.
export function pingsOfRepeat(pings: PingForm[], { repeat, day: first, readDay }: RepeatOnCard, from: string): PingForm[] {
  return pings.map((ping) => {
    const onIt = /morning/i.test(ping.day) ? "that morning" : first;
    const day = pingDayOf(ping.day, from);
    // "The day before" and "an hour before" already count from the card's day.
    if (day === null) return { ...ping, day: saysRepeat(ping.day) ? onIt : ping.day, dayAsDate: null };
    // With no repeat yet, a day just before the card's stays there; any other goes on the card's day.
    const gap = dayNumber(readDay) - dayNumber(day);
    const back = repeat !== null ? daysBefore(repeat, day, ping.time) : gap <= DAYS_BEFORE_MAX ? Math.max(0, gap) : 0;
    return { ...ping, day: back === 0 ? onIt : addDays(first, -back), dayAsDate: null };
  });
}

// How an open card's ping after midnight is said to the model (tell.ts), and read back (tell-cards.ts).
export const DAY_AFTER = "the day after";

// The next day a ping names: "Monday", "Mondays" and "every month on the 10th" too. Null for one that counts from the
// card's day, or names no one day ("every week", "weekdays").
function pingDayOf(said: string, from: string): string | null {
  if (!saysRepeat(said)) return pingDayFor(said, from, null);
  const repeat = repeatFor(said, from, from);
  if (repeat === null || repeat.every === "day" || (repeat.every === "week" && repeat.weekdays.length > 1)) return null;
  return daysOf(repeat) === daysOf(repeatFor(said, from, addDays(from, 1))) ? nextDate(repeat, from) : null;
}

// Whether the pings are on other days than the first one's words say ("every Monday at 9 and every Thursday at 5"). A
// day named alone is that day each time: "Monday" is on the days of "every other Monday".
export function onOtherDays(pings: PingForm[], words: string, from: string): boolean {
  const repeat = repeatFor(words, from, from);
  const eachTime = repeat?.every === "week" ? { ...repeat, interval: 1 as const } : repeat;
  return pings.some(({ day }) => {
    if (saysRepeat(day)) return daysOf(repeatFor(day, from, from)) !== daysOf(repeat);
    const named = repeatFor(`every ${day}`, from, from);
    return named !== null && daysOf(named) !== daysOf(eachTime);
  });
}
