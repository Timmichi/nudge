// The streak's milestones, the flame's colour and the moment it goes up (specs/008-stars-streak). Counting its days is
// flame.ts. Pure: plain values in, no database and no clock.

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

// The header chip: on hold while the check-in asks something, none at 0, going otherwise.
export type StreakState = "going" | "at_risk" | "on_hold" | "none";
