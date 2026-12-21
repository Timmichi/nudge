// The check-in (nudge-rebuild-spec F7 "Settling a day"; specs/008-stars-streak "The rules" and "Settling"): which of a
// day's open things need an answer, the answers each offers, when a shown day closes, and which days settle now. Pure:
// plain values in, no database. Days are your local dates (YYYY-MM-DD); moments are Dates.
import { DAY_ENDS_AT, dayAt } from "./day.js";
import { addDays } from "./today.js";

const MINUTE = 60_000;
const HOUR = 60 * MINUTE;
// A shown day stays open for 12 hours, but never past 7 days after the day ended.
export const OPEN_FOR_MS = 12 * HOUR;
export const WAITS_FOR_DAYS = 7;
// A day answered by tap settles only once its last answer is this old (specs/008-stars-streak "Each tap counts"): on
// the read of Today the app makes when you leave the sheet, 10 seconds; on every other read and the hourly job, 15
// minutes, so an answer can still be changed while the sheet is open.
export const ANSWERED_WAIT_ON_TODAY_MS = 10_000;
export const ANSWERED_WAIT_MS = 15 * MINUTE;

// One open thing from a day, for one friend (null: a promise to yourself).
export interface WaitingRow {
  kind: "promise" | "nudge";
  nudgeType: "rhythm" | "just_in_time" | "birthday" | null;
  friendId: string | null;
  // When the bubble was made, and when the check-in last re-dated it (to today, on closing or Move to today): a nudge
  // made or re-dated after its day started needs no answer.
  createdAt: Date;
  movedAt: Date | null;
}

export type Answer = "yes" | "no" | "move_to_today" | "skip";

// Two answers a row: a promise Yes (counts) or No (breaks it), a rhythm nudge Yes or Move to today, a just-in-time
// or birthday nudge Yes or Skip.
export function answersFor(row: Pick<WaitingRow, "kind" | "nudgeType">): [Answer, Answer] {
  if (row.kind === "promise") return ["yes", "no"];
  return row.nudgeType === "rhythm" ? ["yes", "move_to_today"] : ["yes", "skip"];
}

// Whether a row must be answered for its day to clear. A promise to yourself never stops a day clearing, nor does a
// nudge Nudge made after the day had started (you may not have seen it).
export function needsAnswer(row: WaitingRow, dayStartedAt: Date): boolean {
  if (row.kind === "promise") return row.friendId !== null;
  return row.createdAt < dayStartedAt && (row.movedAt === null || row.movedAt < dayStartedAt);
}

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

// The latest a day's check-in can stay open: 7 days after the day ended.
export const lastChanceOf = (timeZone: string, day: string): Date =>
  new Date(dayEndsAt(timeZone, day).getTime() + WAITS_FOR_DAYS * 24 * HOUR);

// First shown at `shownAt`: 12 hours on, but never past the day's last chance.
export const closesAt = (timeZone: string, day: string, shownAt: Date): Date =>
  new Date(Math.min(shownAt.getTime() + OPEN_FOR_MS, lastChanceOf(timeZone, day).getTime()));

// The clock the check-in runs on: Next day counts as 24 hours passing (staging and the Mac; production's days_ahead is
// always 0), so a shown day closes at the next Next day, and a day nobody came back to settles after 7.
export const clockFor = (user: { daysAhead?: number }, now: Date): Date => new Date(now.getTime() + (user.daysAhead ?? 0) * 24 * HOUR);

// An unsettled day, oldest first: how many of its open rows need an answer, how many don't, and its check-in clock.
export interface UnsettledDay {
  day: string;
  required: number;
  optional: number;
  firstShownAt: Date | null;
  closesAt: Date | null;
  // The check-in clock at its latest tap; null if nothing on it was answered by tap.
  lastAnswerAt?: Date | null;
}

// Whether a day's check-in has closed at `now`: 12 hours after it was first shown (closesAt), or, never shown, at its
// last chance (nobody came back within 7 days). Its open rows then settle as they stand.
export function closedBy(
  timeZone: string,
  day: Pick<UnsettledDay, "day" | "firstShownAt" | "closesAt">,
  now: Date,
): "closed" | "unvisited" | null {
  if (day.closesAt !== null) return now >= day.closesAt ? "closed" : null;
  return day.firstShownAt === null && now >= lastChanceOf(timeZone, day.day) ? "unvisited" : null;
}

// A day to settle now (its result: the streak and pips), and how its rows that need an answer closed, if they did.
export interface Step {
  day: string;
  close: "closed" | "unvisited" | null;
}

// Which days settle at `now`, oldest first. A day can't settle before it has ended (3 AM), or before every earlier
// day: days settle in date order, so a later day with nothing waiting waits for an earlier check-in. A day with nothing
// that needs an answer settles at once; one with something that does settles when its check-in closes, or when Submit
// answers it (not here). One all answered by tap waits until its last answer is `waitFor` old. Optional rows (promises
// to yourself, late nudges) never hold a day up: they stay in the check-in until it closes (closedBy).
export function stepsAt(timeZone: string, days: UnsettledDay[], now: Date, waitFor = ANSWERED_WAIT_MS): Step[] {
  const steps: Step[] = [];
  for (const d of days) {
    if (now < dayEndsAt(timeZone, d.day)) break;
    const close = d.required > 0 ? closedBy(timeZone, d, now) : null;
    if (d.required > 0 && close === null) break;
    if (d.required === 0 && d.lastAnswerAt != null && now.getTime() - d.lastAnswerAt.getTime() < waitFor) break;
    steps.push({ day: d.day, close });
  }
  return steps;
}
