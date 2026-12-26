// When your day ends, and the clock the check-in and Undo run on. Pure: plain values in, no database. Days are your local
// dates (YYYY-MM-DD); moments are Dates.
import { DAY_ENDS_AT, dayAt } from "./day.js";
import { addDays } from "./today.js";

const MINUTE = 60_000;
const HOUR = 60 * MINUTE;

// The moment your day `day` ends: 3 AM on your local clock the next calendar day. The offset is read twice, the second
// time at the first answer, so a daylight-saving night between midnight UTC and 3 AM local doesn't throw it off. Where
// the clock jumps past 3 AM (Chatham, 2:45 to 3:45), the day ends at the jump: the first minute dayAt calls the next day.
export function dayEndsAt(timeZone: string, day: string): Date {
  const target = Date.parse(`${addDays(day, 1)}T0${String(DAY_ENDS_AT)}:00:00Z`);
  const offsetAt = (moment: number): number => {
    const parts = new Intl.DateTimeFormat("en-CA", {
      timeZone,
      hourCycle: "h23",
      year: "numeric",
      month: "2-digit",
      day: "2-digit",
      hour: "2-digit",
      minute: "2-digit",
    }).formatToParts(new Date(moment));
    const part = (type: string): string => parts.find((p) => p.type === type)?.value ?? "00";
    return Date.parse(`${part("year")}-${part("month")}-${part("day")}T${part("hour")}:${part("minute")}:00Z`) - moment;
  };
  let hi = target - offsetAt(target - offsetAt(target));
  if (dayAt(timeZone, new Date(hi - MINUTE)).date !== day) {
    let lo = hi - 3 * HOUR;
    while (hi - lo > MINUTE) {
      const mid = lo + Math.floor((hi - lo) / 2 / MINUTE) * MINUTE;
      if (dayAt(timeZone, new Date(mid)).date === day) lo = mid;
      else hi = mid;
    }
  }
  return new Date(hi);
}

// Next day counts as 24 hours passing (staging and the Mac; production's days_ahead is always 0).
export const clockFor = (user: { daysAhead?: number }, now: Date): Date => new Date(now.getTime() + (user.daysAhead ?? 0) * 24 * HOUR);
