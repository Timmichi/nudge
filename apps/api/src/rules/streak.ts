// The streak (nudge-rebuild-spec F7; specs/008-stars-streak "The rules"): a settled day's result, and the streak, best,
// days showed up, at risk, the month ring, milestones and the flame's colour from the settled days. Pure: plain values
// in, no database and no clock. Days are your local dates (YYYY-MM-DD).

export type DayResult = "showed_up" | "quiet" | "missed";

// What settling a day found. Nudges Nudge made, re-dated or reopened after the day started are left out before this: they never stop a day clearing.
export interface DayFacts {
  // Things on the day that still needed an answer when it settled.
  unanswered: number;
  // Promises with a friend that broke on the day.
  broken: number;
  // Something done for someone on the day (a done, "We caught up", "I went anyway").
  didSomething: boolean;
}

// Cleared (nothing left, nothing broken) with something done for someone adds one; cleared with nothing done is
// quiet; anything else is a missed day, however many things were left.
export function dayResult(facts: DayFacts): DayResult {
  if (facts.unanswered > 0 || facts.broken > 0) return "missed";
  return facts.didSomething ? "showed_up" : "quiet";
}

export interface Settled {
  day: string;
  result: DayResult;
}

export interface Streak {
  days: number;
  best: number;
  daysShowedUp: number;
  // The last day counted was a miss, so one more miss in a row ends it: the at-risk flame.
  atRisk: boolean;
  // The day the streak last ended and what it was, if it ever ended one above 0.
  lastLost: { on: string; from: number } | null;
}

// Never miss twice: a showed-up day adds one; a quiet day changes nothing and isn't a miss, so missed, quiet, missed is
// not two in a row; a second missed day in a row starts the streak over at 0. Judged by date, so days are taken in
// date order, whatever order they settled in. Days with no row are quiet (nothing was on them).
export function streakOf(settled: Settled[]): Streak {
  const days = [...settled].sort((a, b) => a.day.localeCompare(b.day));
  let streak = 0;
  let best = 0;
  let showedUp = 0;
  let missedLast = false;
  let lastLost: Streak["lastLost"] = null;
  let previous: string | null = null;
  for (const { day, result } of days) {
    // A day with no row between two rows was quiet, so it breaks a run of misses.
    if (previous !== null && dayGap(previous, day) > 1) missedLast = false;
    previous = day;
    if (result === "showed_up") {
      streak += 1;
      showedUp += 1;
      missedLast = false;
    } else if (result === "quiet") {
      missedLast = false;
    } else if (missedLast) {
      if (streak > 0) lastLost = { on: day, from: streak };
      streak = 0;
      missedLast = false;
    } else {
      missedLast = true;
    }
    best = Math.max(best, streak);
  }
  return { days: streak, best, daysShowedUp: showedUp, atRisk: streak > 0 && missedLast, lastLost };
}

const dayGap = (from: string, to: string): number => (Date.parse(`${to}T00:00:00Z`) - Date.parse(`${from}T00:00:00Z`)) / 86_400_000;

// The white-gold ring: "a calendar month with no missed day" (F7): the month `today` is in has a settled day and no
// missed day so far.
// Settled days are all before today.
export function monthRing(settled: Settled[], today: string): boolean {
  const month = today.slice(0, 7);
  const inMonth = settled.filter((s) => s.day.slice(0, 7) === month);
  return inMonth.length > 0 && !inMonth.some((s) => s.result === "missed");
}

// 3, 7, 14, 30, 50, 100, 200 and 365 days, then every 100 (400, 500, …).
const MILESTONES = [3, 7, 14, 30, 50, 100, 200, 365];

export const isMilestone = (days: number): boolean => MILESTONES.includes(days) || (days > 365 && days % 100 === 0);

export function nextMilestone(days: number): number {
  const next = MILESTONES.find((m) => m > days);
  return next ?? (Math.floor(days / 100) + 1) * 100;
}

// The flame's colour: the smaller starter flame for 0 to 6, orange from 7, gold from 30, blue from 100, violet from 365.
export type Flame = "starter" | "orange" | "gold" | "blue" | "violet";

export function flameOf(days: number): Flame {
  if (days >= 365) return "violet";
  if (days >= 100) return "blue";
  if (days >= 30) return "gold";
  if (days >= 7) return "orange";
  return "starter";
}

// The full-screen moment when the number went up since the app last showed it: from, to, and the milestone reached on
// the way, if any (the biggest, when several days settled at once). A number well below the last one shown is a flame
// that went out and started again, so it goes up from 0; one below is an Undo of the day.
export function wentUp(seen: number, days: number): { from: number; to: number; milestone: number | null } | null {
  const from = days < seen - 1 ? 0 : seen;
  if (days <= from) return null;
  let milestone: number | null = null;
  for (let d = from + 1; d <= days; d += 1) if (isMilestone(d)) milestone = d;
  return { from, to: days, milestone };
}

// The header chip: on hold while a day waits in the check-in (nothing is decided yet), at risk the day after a miss,
// none at 0, going otherwise.
export type StreakState = "going" | "at_risk" | "on_hold" | "none";

export function stateOf(streak: Streak, onHold: boolean): StreakState {
  if (onHold) return "on_hold";
  if (streak.days === 0) return "none";
  return streak.atRisk ? "at_risk" : "going";
}

// What's at stake on a waiting day (the to-settle pill, the closing notification): settling it as missed, after every
// earlier waiting day settles missed too, ends the streak. `between`: the days before it that wait for nothing but
// haven't settled yet, as they will settle. A day that has already settled can't change: never at stake.
export function atStake(settled: Settled[], between: Settled[], waiting: string[], day: string): boolean {
  if (settled.some((s) => s.day === day)) return false;
  const missed = waiting
    .filter((d) => d <= day && !settled.some((s) => s.day === d))
    .map((d) => ({ day: d, result: "missed" as const }));
  return streakOf([...settled, ...between.filter((b) => b.day < day), ...missed]).lastLost?.on === day;
}
