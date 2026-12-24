// How a repeat reads in the API (specs/016-repeats, plan.md "Routes"), and what a request may say about one. Fields
// left out are left out, never null (the generated Swift client can't send null).
import { z } from "zod";
import type { Repeat } from "../../rules/repeats.js";

// The dates code counts past the day it is given, and a date after 9999 no longer reads as YYYY-MM-DD.
const Day = z.iso.date().refine((day) => day < "9999");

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
