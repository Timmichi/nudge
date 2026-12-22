// Nudge's own notifications (specs/012-reminders, spec 9): when each is due and what it says. Plain values: no database
// and no clock. The words follow docs/copy.md: what happened and what to do, a title of a few words.
import { pingNudgeDay, type Ping } from "./reminders.js";
import { addDays } from "./today.js";
import { clockWord, onDay } from "./words.js";

// Nudge's own notifications go quiet 3 days after the app last opened, until the next open (spec 9).
export const QUIET_AFTER_HOURS = 72;

// Within the hour after `at` (HH:MM) on your clock, `time` (HH:MM) included, across midnight too. A run missed at
// 8:00 is caught up by 8:01's, and none after 9:00.
export function inTheHourAfter(at: string, time: string): boolean {
  const minutes = (clock: string) => {
    const [hours = 0, mins = 0] = clock.split(":").map(Number);
    return hours * 60 + mins;
  };
  return (minutes(time) - minutes(at) + 24 * 60) % (24 * 60) < 60;
}

// The Nudge day a notification set for `at` belongs to, when `now` (your clock) is in the hour after it; else null.
// From the moment it was due, not from now: a review at 2:30 AM is still Monday's at 3:10 AM, after the day changed,
// so it isn't sent again for Tuesday (from /code-review).
export function dueDay(at: string, now: Ping): string | null {
  if (!inTheHourAfter(at, now.time)) return null;
  const dueOn = now.time >= at ? now.day : addDays(now.day, -1);
  return pingNudgeDay({ day: dueOn, time: at });
}

// What a notification names: each promise or nudge's one-line line ("Basketball with Sam", "Gym"; docs/copy.md, "Names
// in sentences").
type Lines = [string, ...string[]];

// "Basketball with Sam, and 2 more plans": the count says what it counts, not people (docs/copy.md). `counted` is
// "plan" or "plans" for the review; the check-in's nudges aren't plans, so it says "to answer".
const andMore = (lines: Lines, counted: (more: number) => string): string => {
  const more = lines.length - 1;
  return more === 0 ? lines[0] : `${lines[0]}, and ${String(more)} more ${counted(more)}`;
};

export interface OwnNote {
  title: string;
  body: string;
  open: "today" | "tomorrow" | "check_in";
}

// The evening before: tomorrow's promises, while moving or calling one off still won't count against you.
export const reviewNote = (tomorrow: Lines): OwnNote => ({
  title: `Tomorrow: ${andMore(tomorrow, (more) => (more === 1 ? "plan" : "plans"))}`,
  body: "Moving or calling one off tonight won't count against you.",
  open: "tomorrow",
});

// 6 PM, with something on Today still open: the first, and how many more, to answer before the day ends at 3 AM.
export const stillOpenNote = (open: Lines): OwnNote => ({
  title: `${open[0]} is still open`,
  body: open.length > 1 ? `And ${String(open.length - 1)} more · answer by 3 AM` : "Answer by 3 AM",
  open: "today",
});

// About an hour before a check-in closes (`closesAt` HH:MM on your clock): what's left from that day.
export const checkInNote = (closesAt: string, day: string, left: Lines): OwnNote => ({
  title: `Check-in closes at ${clockWord(closesAt)}`,
  body: `${andMore(left, () => "to answer")} from ${onDay(day, { weekday: "long" })}`,
  open: "check_in",
});
