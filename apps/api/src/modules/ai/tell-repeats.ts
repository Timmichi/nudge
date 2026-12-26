// The repeat a chat card's words say (specs/016-repeats, "Tell Nudge"). The answer's form has no room for a field of its
// own (test/tell-format.test.ts), so the model copies your repeat words as the card's day ("every Tuesday"), with the
// first date as its reading. Code makes the repeat and works out that first date.
import { isDay, miscounted, pingDayFor, weekdayOf } from "../../rules/day-words.js";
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
  // The open card's day, which a repeat added to it starts on.
  openDay: string | null;
  // The card's own time on its day, or its pings: once all have gone by today, the first date is a later one.
  timed: PingForm[];
}

// Whether the model's date is one of the repeat's. A start you said ("starting Monday") has to match too; with none,
// only the day of the week or month does, as the model may count from another day than the open card's.
function agrees(repeat: Repeat, start: string, modelDay: string, from: string, yours: string[]): boolean {
  if (repeat.startsOn !== start) return modelDay === repeat.startsOn || nextDate(repeat, modelDay) === modelDay;
  if (nextDate({ ...repeat, startsOn: modelDay }, modelDay) === modelDay) return true;
  return repeat.every === "week" && repeat.weekdays.some((day) => miscounted(modelDay, WEEKDAY[day] ?? "", yours, from));
}

export function repeatOnCard(said: Said, context: { today: string; timeZone: string; yours: string[] }, now: Date): RepeatOnCard {
  const { words, from, openDay, timed } = said;
  const { today, timeZone } = context;
  // A date the model wrote another way ("next Tue") is none.
  const modelDay = said.modelDay !== null && isDay(said.modelDay) ? said.modelDay : null;
  // The first date whose pings haven't all gone by.
  const firstMade = (repeat: Repeat, on: RepeatOnCard): string | null => {
    const pings = pingsOfRepeat(timed, on, from).flatMap(({ day, time }) => {
      const pingDay = pingDayFor(day, addDays(on.readDay, -DAYS_BEFORE_MAX), on.readDay) ?? on.readDay;
      return time === null ? [] : [{ daysBefore: Math.max(0, dayNumber(on.readDay) - dayNumber(pingDay)), time }];
    });
    return startingFrom(repeat, { time: null, on: true, pings }, timeZone, today, now)?.startsOn ?? null;
  };
  const day = [modelDay, openDay].find((d) => d !== null && d >= today) ?? today;
  const asks = { repeat: null, day, readDay: day };
  asks.day = firstMade({ every: "day", startsOn: day, endsOn: null }, asks) ?? day;
  const start = openDay !== null && openDay > from ? openDay : from;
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

// The pings of a card that repeats, said from its first date: a repeat's pings are a rule for every date, so "every day",
// "Tuesday" and "Thursday" are the day itself, and "Monday" for every Tuesday is the day before.
export function pingsOfRepeat(pings: PingForm[], { repeat, day: first, readDay }: RepeatOnCard, from: string): PingForm[] {
  const daysBefore = (day: string): number => {
    if (repeat?.every === "week") return Math.min(...repeat.weekdays.map((date) => (date - weekdayOf(day) + 7) % 7));
    const days = dayNumber(readDay) - dayNumber(day);
    return days >= 0 && days <= DAYS_BEFORE_MAX ? days : 0;
  };
  return pings.map((ping) => {
    const onIt = /morning/i.test(ping.day) ? "that morning" : first;
    if (saysRepeat(ping.day)) return { ...ping, day: onIt, dayAsDate: null };
    const day = pingDayFor(ping.day, from, null);
    // "The day before" and "an hour before" already count from the card's day.
    if (day === null) return { ...ping, dayAsDate: null };
    // 1 AM the next day is still that night's.
    const late = day === addDays(readDay, 1) && ping.time !== null && ping.time < "03:00";
    const back = late ? -1 : daysBefore(day);
    return { ...ping, day: back === 0 ? onIt : addDays(first, -back), dayAsDate: null };
  });
}
