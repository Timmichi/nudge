// What's on a day's board and in which order (spec F3 "Order on Today", Q22 d; specs/004-today). Pure: plain values
// in, plain values out, no database and no clock. Days are local dates (YYYY-MM-DD) in your time zone; times are clock
// times (HH:MM).
import { dayOrderTime } from "./day.js";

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
  // When it arrived: the one waiting longest goes first.
  createdAt: Date;
}

// Whether an open bubble is on the board for `date`. Today: promises and nudges for today (specs/006-nudges: the job
// makes a day's nudges before it starts), except a rhythm nudge sent to a later day with Not today, which is on that
// day's board instead. A later day: its promises and those rhythm nudges. What you didn't get to stays on Today
// (staysOnToday). A just-in-time nudge with no day (only staging's samples make one) stays on Today until answered.
// A hidden nudge (a break, birthday nudges off: rules/nudges.ts nudgeHidden) is on no board, but promises you made
// stay (specs/003-friends).
export function isOnBoard(bubble: BoardBubble, date: string, today: string, nudgeHidden: boolean): boolean {
  if (date === today && staysOnToday(bubble, today)) return bubble.kind === "promise" || !nudgeHidden;
  if (bubble.kind === "promise") return bubble.day === date && date >= today;
  if (nudgeHidden) return false;
  if (bubble.day === null) return date === today;
  if (date === today) return bubble.day === today;
  return bubble.nudgeType === "rhythm" && bubble.day === date;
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

// Going with the old check-in, which still settles by it: a rhythm nudge from an earlier day that was already overdue on that day: "once overdue, it is the same bubble every
// day until something is done for that friend … the streak is hit once, on the due day" (F5). It stays on Today and
// never waits in the old check-in. One shown before or on its due day still does (F7: Yes or Move to today).
export const stillOverdue = (bubble: { nudgeType: NudgeType | null; day: string | null; dueOn?: string | null }, today: string): boolean =>
  bubble.nudgeType === "rhythm" && bubble.day !== null && bubble.day < today && bubble.dueOn != null && bubble.dueOn < bubble.day;

// What it costs to leave it, soonest first: 1 your promises, 2 birthdays (and, in v1.1, what a person sent you),
// 3 rhythm nudges due that day or overdue, 4 Nudge's other nudges, 5 what costs nothing (none in v1).
export function rankOf(bubble: BoardBubble, date: string): number {
  if (bubble.kind === "promise") return 1;
  if (bubble.nudgeType === "birthday") return 2;
  const due = bubble.dueOn ?? bubble.day;
  if (bubble.nudgeType === "rhythm" && due !== null && due <= date) return 3;
  return 4;
}

// Within a rank: a bubble with a time before one without (specs/004-today, question C), the earliest time in the
// day's order (12:30 AM comes after 11 PM: the day ends at 3 AM), then the one waiting longest, then the id, so the
// same bubbles always come out in the same order.
export function boardOrder<T extends BoardBubble>(bubbles: T[], date: string): T[] {
  return [...bubbles].sort((a, b) => {
    const rank = rankOf(a, date) - rankOf(b, date);
    if (rank !== 0) return rank;
    if (a.time !== b.time) {
      if (a.time === null) return 1;
      if (b.time === null) return -1;
      return dayOrderTime(a.time) < dayOrderTime(b.time) ? -1 : 1;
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
