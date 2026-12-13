import { isTonight, type Today } from "../../rules/day.js";
import { onBreakOn, stretchOf, type RhythmFriend } from "../../rules/rhythm.js";

// Where a friend stands today: which "Who needs you" group they're in, and their row's one status line
// (nudge-rebuild-spec F2 "Who needs you" order; on-screen words from section 3: "Rhythm due Fri", "Rhythm due
// today", "Rhythm due tonight" from 6 pm until the day ends at 3 AM, "Rhythm 9 days overdue"). Dates are Nudge days
// (YYYY-MM-DD) in your time zone (rules/day.ts).

export type Group = "needs_you" | "this_week" | "everyone_else" | "taking_a_break";
// Taking a break is last; the app shows it folded.
export const groups: Group[] = ["needs_you", "this_week", "everyone_else", "taking_a_break"];

export interface Standing {
  group: Group;
  status: string;
  // Order inside the group: smaller first.
  rank: number;
}

const dayNumber = (date: string): number => Date.parse(`${date}T00:00:00Z`) / 86_400_000;
const onDay = (day: number, options: Intl.DateTimeFormatOptions): string =>
  new Intl.DateTimeFormat("en-US", { ...options, timeZone: "UTC" }).format(new Date(day * 86_400_000));
const plural = (n: number, word: string): string => `${String(n)} ${word}${n === 1 ? "" : "s"}`;

// The due day is the rhythm rules' (stretchOf): a "more often" change, a break's end and "Sam cancelled" count.
export function standingOf(friend: RhythmFriend, today: Today): Standing {
  // On a break: never overdue, nothing due; ordered by name.
  if (onBreakOn(friend, today.date)) {
    const back = friend.breakUntil === null ? "" : ` until ${onDay(dayNumber(friend.breakUntil), { month: "short", day: "numeric" })}`;
    return { group: "taking_a_break", status: `Taking a break${back}`, rank: 0 };
  }
  const now = dayNumber(today.date);
  // The last catch-up (or the day you added them): "Caught up" and the Everyone else order use it as it is.
  const counted = friend.lastCaughtUpOn ?? friend.addedOn;
  const since = dayNumber(counted);
  const stretch = stretchOf(friend, today.date);
  if (stretch === null) {
    // Rhythm None: never overdue. Everyone else, longest since caught up first.
    const status =
      friend.lastCaughtUpOn === null ? "No rhythm" : `Caught up ${onDay(since, { month: "short", day: "numeric" })}`;
    return { group: "everyone_else", status, rank: since };
  }
  const due = dayNumber(stretch.dueOn);
  const dueIn = due - now;
  // Needs you and This week: longest overdue, then soonest due, first.
  if (dueIn < 0) return { group: "needs_you", status: `Rhythm ${plural(-dueIn, "day")} overdue`, rank: dueIn };
  if (dueIn === 0) return { group: "needs_you", status: isTonight(today) ? "Rhythm due tonight" : "Rhythm due today", rank: 0 };
  // A weekday within the next 6 days; from 7 days on the date, so "due Sat" never means a week from today.
  const when = dueIn < 7 ? onDay(due, { weekday: "short" }) : onDay(due, { month: "short", day: "numeric" });
  if (dueIn <= 7) return { group: "this_week", status: `Rhythm due ${when}`, rank: dueIn };
  return { group: "everyone_else", status: `Rhythm due ${when}`, rank: since };
}
