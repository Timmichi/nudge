// What's on a day's board and in which order (spec F3 "Order on Today", Q22 d; specs/004-today). Pure: plain values
// in, plain values out, no database and no clock. Days are local dates (YYYY-MM-DD) in your time zone; times are clock
// times (HH:MM).
import { dayOrderTime } from "./day.js";
import { sortTime, type PartOfDay } from "./part-of-day.js";

// caught_up: "We caught up", made already done (F4), so it's only ever on a board as done.
export type Kind = "nudge" | "promise" | "caught_up";
export type NudgeType = "rhythm" | "just_in_time" | "birthday";

export interface BoardBubble {
  id: string;
  kind: Kind;
  nudgeType: NudgeType | null;
  // A promise's day, or the day a nudge shows from.
  day: string | null;
  // A rhythm nudge's due day (F5); its words and rank read it. Absent where no rhythm nudge is read: then its day.
  dueOn?: string | null;
  time: string | null;
  // A promise's part of the day, when it has one instead of a time.
  partOfDay?: PartOfDay | null;
  // When it arrived: the one waiting longest goes first.
  createdAt: Date;
}

// Whether an open bubble is on the board for `date`. Today: promises and nudges for today (specs/006-nudges: the job
// makes a day's nudges before it starts). A later day: its promises. What you didn't get to stays on Today
// (staysOnToday). "Catch up with Leo" shows less often than this: modules/nudges/due-bubble.ts openToday. A
// just-in-time nudge with no day (a staging sample made before samples had one) stays on Today until answered. A
// hidden nudge (a break, birthday nudges off: rules/nudges.ts nudgeHidden) is on no board, but promises you made stay
// (specs/003-friends).
export function isOnBoard(bubble: BoardBubble, date: string, today: string, nudgeHidden: boolean): boolean {
  if (date === today && staysOnToday(bubble, today)) return bubble.kind === "promise" || !nudgeHidden;
  if (bubble.kind === "promise") return bubble.day === date && date >= today;
  return !nudgeHidden && date === today && (bubble.day === null || bubble.day === today);
}

// An open bubble from an earlier day that stays on Today, late, until it's answered (specs/008-stars-streak "The
// bubbles"): a promise, and "Catch up with Leo". Another nudge left is gone.
export const staysOnToday = (bubble: Pick<BoardBubble, "kind" | "nudgeType" | "day">, today: string): boolean =>
  bubble.day !== null && bubble.day < today && (bubble.kind === "promise" || (bubble.kind === "nudge" && bubble.nudgeType === "rhythm"));

// How many days late such a bubble is: from its promise's day, or a rhythm nudge's due day. Null while it isn't.
export function daysLateOf(bubble: Pick<BoardBubble, "kind" | "nudgeType" | "day" | "dueOn">, today: string): number | null {
  if (bubble.kind !== "promise" && bubble.nudgeType !== "rhythm") return null;
  const missed = bubble.kind === "promise" ? bubble.day : (bubble.dueOn ?? null);
  return missed !== null && missed < today ? dayNumber(today) - dayNumber(missed) : null;
}

// What it costs to leave it, soonest first: 1 your promises, 2 birthdays (and, in v1.1, what a person sent you),
// 3 rhythm nudges, 4 Nudge's other nudges, 5 what costs nothing (none in v1).
export function rankOf(bubble: BoardBubble, date: string): number {
  if (bubble.kind === "promise") return 1;
  if (bubble.nudgeType === "birthday") return 2;
  const due = bubble.dueOn ?? bubble.day;
  if (bubble.nudgeType === "rhythm" && due !== null && due <= date) return 3;
  return 4;
}

// Within a rank: a bubble with a time before one without (specs/004-today, question C), the earliest time in the
// day's order (12:30 AM comes after 11 PM: the day ends at 3 AM; a part of the day counts as its reminder's time), then
// the one waiting longest, then the id, so the same bubbles always come out in the same order.
export function boardOrder<T extends BoardBubble>(bubbles: T[], date: string): T[] {
  return [...bubbles].sort((a, b) => {
    const rank = rankOf(a, date) - rankOf(b, date);
    if (rank !== 0) return rank;
    const [timeA, timeB] = [sortTime(a), sortTime(b)];
    if (timeA !== timeB) {
      if (timeA === null) return 1;
      if (timeB === null) return -1;
      return dayOrderTime(timeA) < dayOrderTime(timeB) ? -1 : 1;
    }
    const waited = a.createdAt.getTime() - b.createdAt.getTime();
    if (waited !== 0) return waited;
    return a.id < b.id ? -1 : a.id > b.id ? 1 : 0;
  });
}

export const dayNumber = (date: string): number => Date.parse(`${date}T00:00:00Z`) / 86_400_000;

// The local date `days` after `date`.
export const addDays = (date: string, days: number): string =>
  new Date((dayNumber(date) + days) * 86_400_000).toISOString().slice(0, 10);

// The 1st of the month after `date`'s.
export const nextMonth = (date: string): string => `${addDays(`${date.slice(0, 7)}-01`, 31).slice(0, 7)}-01`;
