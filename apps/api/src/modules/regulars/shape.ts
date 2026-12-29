// How a repeat reads in the API (specs/016-repeats, plan.md "Routes"), and what a request may say about one. Fields
// left out are left out, never null (the generated Swift client can't send null).
import { z } from "zod";
import { partsOfDay } from "../../rules/part-of-day.js";
import { nextUnmade, repeatWords, type Repeat } from "../../rules/repeats.js";
import { sentenceOf } from "../../rules/sentences.js";
import { countsAsKinds } from "../../rules/stars.js";
import { addDays } from "../../rules/today.js";
import { Clock, savedNames } from "../reminders/shape.js";
import type { Regular } from "./dates.js";

// The dates code counts past the day it is given, and a date after 9999 no longer reads as YYYY-MM-DD.
export const Day = z.iso.date().refine((day) => day < "9999");

export const RepeatShape = z
  .object({
    every: z.enum(["day", "week", "month"]),
    // With week only: 2 is every 2 weeks. Left out: 1.
    interval: z.int().min(1).max(2).optional(),
    // With week: 0 Sunday to 6 Saturday.
    weekdays: z.array(z.int().min(0).max(6)).min(1).max(7).optional(),
    // With month: 31 is the last day of a shorter month.
    monthDay: z.int().min(1).max(31).optional(),
    startsOn: Day,
    // The last day a date can fall on. Left out: never ends.
    endsOn: Day.optional(),
  })
  .meta({ id: "Repeat" });
export type SentRepeat = z.infer<typeof RepeatShape>;

// What was sent (or saved: dates.ts) as the rules know it; null for a week with no weekdays or a month with no day.
export function repeatOf({ every, interval, weekdays, monthDay, startsOn, endsOn }: SentRepeat): Repeat | null {
  const range = { startsOn, endsOn: endsOn ?? null };
  if (every === "day") return { ...range, every };
  if (every === "month") return monthDay === undefined ? null : { ...range, every, monthDay };
  return weekdays === undefined
    ? null
    : { ...range, every, interval: interval === 2 ? 2 : 1, weekdays: [...new Set(weekdays)].sort() };
}

// A repeat for the app: no last day is left out, never null.
export const sentRepeat = ({ endsOn, ...repeat }: Repeat): SentRepeat => ({ ...repeat, ...(endsOn === null ? {} : { endsOn }) });

// Up to 7 days before the date, as far ahead as dates are made (dates.ts).
export const RulePingShape = z.object({ daysBefore: z.int().min(0).max(7), time: Clock });

export const RegularShape = z
  .object({
    id: z.string(),
    friendIds: z.array(z.string()),
    text: z.string(),
    // Its line with its friends, on one line, as its dates have it ("Gym with Priya"). Always sent, but optional here so
    // the app's existing fixtures keep decoding.
    shortSentence: z.string().optional(),
    details: z.string(),
    // null on a reminder.
    countsAs: z.enum(countsAsKinds).nullable(),
    place: z.string().nullable(),
    time: z.string().nullable(),
    // A promise's part of the day, when it has one instead of a time (never both). Always sent, but optional here so the
    // app's existing fixtures keep decoding.
    partOfDay: z.enum(partsOfDay).nullable().optional(),
    repeat: RepeatShape,
    // "Every day", "Mon, Wed, Fri".
    words: z.string(),
    // The next date it is for, still to do; null once it has stopped or ended.
    next: z.string().nullable(),
    // `next` as it will be on each day up to 7 days from now, each date once: a phone with no connection still knows it
    // (specs/020-offline). Always sent, but optional here so the app's existing fixtures keep decoding.
    nextDates: z.array(z.string()).optional(),
    // pings null: each date's default, one at its time.
    remind: z.object({ on: z.boolean(), pings: z.array(RulePingShape).nullable() }),
    endedAt: z.string().nullable(),
    // How a reminder's last 7 dates went ("Done 5 of the last 7 days"); null before its first one is over or done, and
    // always for a promise.
    recent: z.object({ done: z.int(), of: z.int() }).nullable(),
  })
  .meta({ id: "Regular" });

// The first day with one still to do, on or after `from`, the day its dates were read from or a later one: the soonest
// already made (one you moved counts on its new day) or the first not made yet, which one skipped weeks ahead is; null
// once it has stopped or ended.
export function nextOf({ repeat, madeThrough, endedAt, dates, taken }: Regular, from: string): string | null {
  if (endedAt !== null) return null;
  const made = dates.find((date) => !date.done && date.day >= from)?.day ?? null;
  const notMadeFrom = madeThrough !== null && madeThrough >= from ? addDays(madeThrough, 1) : from;
  const toMake = nextUnmade(repeat, notMadeFrom, taken);
  if (made === null || toMake === null) return made ?? toMake;
  return made < toMake ? made : toMake;
}

// The same for that day and each of the 7 after it, each date once.
const nextDatesOf = (regular: Regular, from: string): string[] => [
  ...new Set([0, 1, 2, 3, 4, 5, 6, 7].flatMap((days) => nextOf(regular, addDays(from, days)) ?? [])),
];

// That day when its promise or reminder isn't made yet, such as next month's; null when it is, or there is none.
export function nextNotMade(regular: Regular, from: string): string | null {
  const next = nextOf(regular, from);
  return regular.dates.some(({ day }) => day === next) ? null : next;
}

export function present(regular: Regular, today: string): z.infer<typeof RegularShape> {
  const { id, friendIds, hiddenIds, text, details, countsAs, place, time, partOfDay, remind, endedAt, recent } = regular;
  return {
    id,
    friendIds: friendIds.filter((friendId) => !hiddenIds.includes(friendId)),
    text,
    shortSentence: sentenceOf(text, savedNames(regular.names), countsAs).shortSentence,
    details,
    countsAs,
    place,
    time,
    partOfDay,
    repeat: sentRepeat(regular.repeat),
    words: repeatWords(regular.repeat),
    next: nextOf(regular, today),
    nextDates: nextDatesOf(regular, today),
    remind: { on: remind.on, pings: remind.pings },
    endedAt: endedAt?.toISOString() ?? null,
    recent: recent.of === 0 ? null : recent,
  };
}
