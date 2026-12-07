import { onBreakOn } from "./friends.js";

// Where a friend stands today: which "Who needs you" group they're in, and their row's one status line
// (nudge-rebuild-spec F2 "Who needs you" order; on-screen words from section 3: "Rhythm due Fri", "Rhythm due
// today", "Rhythm due tonight" from 6 pm, "Rhythm 9 days overdue"). Dates are local dates (YYYY-MM-DD) in your time zone.

export type Group = "needs_you" | "this_week" | "everyone_else" | "taking_a_break";
// Taking a break is last; the app shows it folded.
export const groups: Group[] = ["needs_you", "this_week", "everyone_else", "taking_a_break"];

export interface Rhythm {
  name: string;
  rhythmDays: number | null;
  lastCaughtUpOn: string | null;
  // The day you added them: a rhythm counts from there until the first catch-up.
  addedOn: string;
  // The latest break, if any (see StoredFriend).
  breakStartedOn: string | null;
  breakUntil: string | null;
}

export interface Today {
  date: string;
  hour: number;
}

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

// Today's date and hour in a time zone, from the clock.
export function todayIn(timeZone: string, now: Date): Today {
  const parts = new Intl.DateTimeFormat("en-CA", {
    timeZone,
    year: "numeric",
    month: "2-digit",
    day: "2-digit",
    hour: "2-digit",
    hourCycle: "h23",
  }).formatToParts(now);
  const part = (type: string): string => parts.find((p) => p.type === type)?.value ?? "";
  return { date: `${part("year")}-${part("month")}-${part("day")}`, hour: Number(part("hour")) };
}

export function standingOf(friend: Rhythm, today: Today): Standing {
  // On a break: never overdue, nothing due; ordered by name.
  if (onBreakOn(friend, today.date)) {
    const back = friend.breakUntil === null ? "" : ` until ${onDay(dayNumber(friend.breakUntil), { month: "short", day: "numeric" })}`;
    return { group: "taking_a_break", status: `Taking a break${back}`, rank: 0 };
  }
  const now = dayNumber(today.date);
  // The last catch-up (or the day you added them): "Caught up" and the Everyone else order use it as it is.
  const counted = friend.lastCaughtUpOn ?? friend.addedOn;
  const since = dayNumber(counted);
  // The rhythm counts from there, or from the day a break ended if that's later, so nobody is back overdue.
  const rhythmFrom = dayNumber(friend.breakUntil !== null && friend.breakUntil > counted ? friend.breakUntil : counted);
  if (friend.rhythmDays === null) {
    // Rhythm None: never overdue. Everyone else, longest since caught up first.
    const status =
      friend.lastCaughtUpOn === null ? "No rhythm" : `Caught up ${onDay(since, { month: "short", day: "numeric" })}`;
    return { group: "everyone_else", status, rank: since };
  }
  const due = rhythmFrom + friend.rhythmDays;
  const dueIn = due - now;
  // Needs you and This week: longest overdue, then soonest due, first.
  if (dueIn < 0) return { group: "needs_you", status: `Rhythm ${plural(-dueIn, "day")} overdue`, rank: dueIn };
  if (dueIn === 0) return { group: "needs_you", status: today.hour >= 18 ? "Rhythm due tonight" : "Rhythm due today", rank: 0 };
  // A weekday within the next 6 days; from 7 days on the date, so "due Sat" never means a week from today.
  const when = dueIn < 7 ? onDay(due, { weekday: "short" }) : onDay(due, { month: "short", day: "numeric" });
  if (dueIn <= 7) return { group: "this_week", status: `Rhythm due ${when}`, rank: dueIn };
  return { group: "everyone_else", status: `Rhythm due ${when}`, rank: since };
}
