// The part of the day a promise is for, when it has one instead of an exact time (specs/012-reminders, point 7 and
// "Smaller rules"). Pure.
import { DAY_ENDS_AT } from "./day.js";
import { addDays } from "./today.js";

export const partsOfDay = ["morning", "afternoon", "evening"] as const;
export type PartOfDay = (typeof partsOfDay)[number];

// When a promise is on its day: at a time, in a part of the day, or neither (any time). Never both.
export interface Timing {
  time: string | null;
  partOfDay: PartOfDay | null;
}

// When its reminder comes, which is also where it goes among the day's times.
const REMINDS_AT: Record<PartOfDay, string> = { morning: "09:00", afternoon: "13:00", evening: "17:00" };
export const partTime = (part: PartOfDay): string => REMINDS_AT[part];

// "Evening"
export const partWord = (part: PartOfDay): string => part.charAt(0).toUpperCase() + part.slice(1);

// The calendar date and clock time a part of `day` is over: noon, 5 PM, and for Evening the end of the day.
export function partEnds(day: string, part: PartOfDay): { day: string; time: string } {
  if (part === "evening") return { day: addDays(day, 1), time: `0${String(DAY_ENDS_AT)}:00` };
  return { day, time: part === "morning" ? "12:00" : "17:00" };
}

// The time it sorts by among a day's promises; null: any time.
export const sortTime = ({ time, partOfDay }: { time: string | null; partOfDay?: PartOfDay | null }): string | null =>
  time ?? (partOfDay == null ? null : partTime(partOfDay));

// What a change says about its time and part: undefined leaves one as it is, null empties it.
export interface TimingChange {
  time?: string | null | undefined;
  partOfDay?: PartOfDay | null | undefined;
}

// Its time and part after a change: setting one empties the other, and emptying one leaves the other. So an app from
// before parts, which only knows about the time, never wipes a part by saying there's no time.
export function timingAfter(before: Timing, sent: TimingChange): Timing {
  if (sent.partOfDay != null) return { time: null, partOfDay: sent.partOfDay };
  if (sent.time != null) return { time: sent.time, partOfDay: null };
  return {
    time: sent.time === undefined ? before.time : null,
    partOfDay: sent.partOfDay === undefined ? before.partOfDay : null,
  };
}

export const sameTiming = (a: Timing, b: Timing): boolean => a.time === b.time && a.partOfDay === b.partOfDay;

// Whether a request sets both at once, which is refused.
export const setsBoth = ({ time, partOfDay }: TimingChange): boolean => time != null && partOfDay != null;
