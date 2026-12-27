import { isTonight, type Today } from "../../rules/day.js";
import { onBreakOn, stretchOf, type RhythmFriend } from "../../rules/rhythm.js";
import { standingOf, type Standing } from "../../rules/tag.js";
import { addDays } from "../../rules/today.js";
import type { FriendCount } from "../streak/standings.js";

// Where a friend stands today (specs/008-stars-streak "The tag"), the section of Friends they're in, and their row's
// one status line (on-screen words from nudge-rebuild-spec section 3: "Rhythm due Fri", "Rhythm due today", "Rhythm
// due tonight" from 6 pm until the day ends at 3 AM, "Rhythm 9 days overdue"). Dates are Nudge days (YYYY-MM-DD) in
// your time zone (rules/day.ts).

export type Group = "needs_you" | "this_week" | "everyone_else" | "taking_a_break";
// In the order of Friends (rules/tag.ts byStanding), so one list after another is that order. Taking a break is last;
// the app shows it folded.
export const groups: Group[] = ["needs_you", "this_week", "everyone_else", "taking_a_break"];

const dayNumber = (date: string): number => Date.parse(`${date}T00:00:00Z`) / 86_400_000;
const onDay = (day: number, options: Intl.DateTimeFormatOptions): string =>
  new Intl.DateTimeFormat("en-US", { ...options, timeZone: "UTC" }).format(new Date(day * 86_400_000));
const plural = (n: number, word: string): string => `${String(n)} ${word}${n === 1 ? "" : "s"}`;

// count: what the flame's count found of them (modules/streak/standings.ts).
export function standingNow(friend: RhythmFriend, count: Pick<FriendCount, "misses" | "lastCounted">, today: string): Standing {
  const onBreak = onBreakOn(friend, today);
  const dueOn = stretchOf(friend, today)?.dueOn ?? null;
  return standingOf({ onBreak, dueOn, lastCaughtUpOn: count.lastCounted, misses: count.misses }, today);
}

export function groupOf({ tag, dueOn }: Standing, today: string): Group {
  if (tag === "on_break") return "taking_a_break";
  if (tag !== "caught_up") return "needs_you";
  return dueOn !== null && dueOn <= addDays(today, 7) ? "this_week" : "everyone_else";
}

// The due day is the rhythm rules' (stretchOf): a "more often" change, a break's end and "Sam cancelled" count.
export function statusOf(friend: RhythmFriend, today: Today): string {
  if (onBreakOn(friend, today.date)) {
    const back = friend.breakUntil === null ? "" : ` until ${onDay(dayNumber(friend.breakUntil), { month: "short", day: "numeric" })}`;
    return `Taking a break${back}`;
  }
  const stretch = stretchOf(friend, today.date);
  if (stretch === null) {
    if (friend.lastCaughtUpOn === null) return "No rhythm";
    return `Caught up ${onDay(dayNumber(friend.lastCaughtUpOn), { month: "short", day: "numeric" })}`;
  }
  const due = dayNumber(stretch.dueOn);
  const dueIn = due - dayNumber(today.date);
  if (dueIn < 0) return `Rhythm ${plural(-dueIn, "day")} overdue`;
  if (dueIn === 0) return isTonight(today) ? "Rhythm due tonight" : "Rhythm due today";
  // A weekday within the next 6 days; from 7 days on the date, so "due Sat" never means a week from today.
  return `Rhythm due ${dueIn < 7 ? onDay(due, { weekday: "short" }) : onDay(due, { month: "short", day: "numeric" })}`;
}
