// The repeat a chat card's words say (specs/016-repeats, "Tell Nudge"). The answer's form has no room for a field of its
// own (test/tell-format.test.ts), so the model copies your repeat words as the card's day ("every Tuesday"), with the
// first date as its reading. Code makes the repeat and works out that first date.
import { isDay, miscounted, pingDayFor, WEEKDAYS, weekdayOf } from "../../rules/day-words.js";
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

// Whether the model's date is one of the repeat's. A start you said ("starting Monday") has to match too; with none,
// only the day of the week or month does, as the model may count from another day than the open card's.
function agrees(repeat: Repeat, start: string, modelDay: string, from: string, yours: string[]): boolean {
  if (repeat.startsOn !== start) return modelDay === repeat.startsOn || nextDate(repeat, modelDay) === modelDay;
  if (nextDate({ ...repeat, startsOn: modelDay }, modelDay) === modelDay) return true;
  return repeat.every === "week" && repeat.weekdays.some((day) => miscounted(modelDay, WEEKDAY[day] ?? "", yours, from));
}

// The days a repeat falls on, whenever it starts and ends.
const daysOf = (repeat: Repeat | null): string | null => (repeat === null ? null : JSON.stringify({ ...repeat, startsOn: null, endsOn: null }));

// The day a new repeat counts from: today, or the open card's day. New days for a card that repeats already ("Mondays")
// start on the first of them, or on the model's date; "every week" names no day, so it still takes the card's.
function startOf({ words, from, openDay, openRepeats }: Said, modelDay: string | null): string {
  if (openDay === null || openDay <= from) return from;
  const at = (day: string) => repeatFor(words, from, day);
  if (!openRepeats || daysOf(at(from)) !== daysOf(at(addDays(from, 1)))) return openDay;
  if (modelDay === null || modelDay <= from) return from;
  const read = at(modelDay);
  return read !== null && nextDate(read, modelDay) === modelDay ? modelDay : from;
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

// The pings of a card that repeats, said from its first date: a repeat's pings are a rule for every date, so "every day",
// "Tuesday" and "Thursday" are the day itself, and "Monday" for every Tuesday is the day before.
export function pingsOfRepeat(pings: PingForm[], { repeat, day: first, readDay }: RepeatOnCard, from: string): PingForm[] {
  const daysBefore = (day: string): number => {
    if (repeat?.every === "week") return Math.min(...repeat.weekdays.map((date) => (date - weekdayOf(day) + 7) % 7));
    // "The 10th", for the 15th of every month, is before the next 15th from then.
    const date = (repeat === null ? null : nextDate(repeat, day)) ?? readDay;
    return Math.max(0, dayNumber(date) - dayNumber(day));
  };
  return pings.map((ping) => {
    const onIt = /morning/i.test(ping.day) ? "that morning" : first;
    const day = pingDayOf(ping.day, from);
    // "The day before" and "an hour before" already count from the card's day.
    if (day === null && ping.day !== DAY_AFTER) return { ...ping, day: saysRepeat(ping.day) ? onIt : ping.day, dayAsDate: null };
    // 1 AM the next day is still that night's.
    const late = day === null || (day === addDays(readDay, 1) && ping.time !== null && ping.time < "03:00");
    const back = late ? -1 : daysBefore(day);
    // Too early for the save: no day, so the card asks when.
    if (back > DAYS_BEFORE_MAX) return { ...ping, day: "", dayAsDate: null };
    return { ...ping, day: back === 0 ? onIt : addDays(first, -back), dayAsDate: null };
  });
}

// How an open card's ping after midnight is said to the model, and comes back (tell.ts).
export const DAY_AFTER = "the day after";

// The day a ping names: "Monday", and "every Monday" too. Null for one that counts from the card's day, or on every date.
function pingDayOf(said: string, from: string): string | null {
  if (!saysRepeat(said)) return pingDayFor(said, from, null);
  const words = said.trim().toLowerCase().replace(/^every /, "");
  return WEEKDAYS.has(words.split(" ")[0] ?? "") ? pingDayFor(words, from, null) : null;
}

// Whether the pings are on other days than the first one's words say ("every Monday at 9 and every Thursday at 5").
export function onOtherDays(pings: PingForm[], words: string, from: string): boolean {
  return pings.some(({ day }) => {
    const days = daysOf(repeatFor(saysRepeat(day) ? day : `every ${day}`, from, from));
    return (days !== null || saysRepeat(day)) && days !== daysOf(repeatFor(words, from, from));
  });
}
