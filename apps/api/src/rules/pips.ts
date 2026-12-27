// Pips (nudge-rebuild-spec F7 "Each friend has five pips", Q34; specs/008-stars-streak "The rules"): what one settled
// day does to one friend's pips. Pure: plain values in, no database and no clock. Days are your local dates.
import { stretchOf, type RhythmFriend } from "./rhythm.js";
import { addDays, dayNumber } from "./today.js";

export const MIN_PIPS = 1;
export const MAX_PIPS = 5;
// Up one for every three separate days you did something for them.
export const DAYS_FOR_A_PIP = 3;

export type LossReason = "broken_promise" | "rhythm_ran_out" | "overdue";
export type PipReason = LossReason | "earned" | "made_up";

export interface PipChange {
  from: number;
  to: number;
  reason: PipReason;
  // The broken promise it was for, or the one made up.
  bubbleId: string | null;
}

export interface FriendDay {
  pips: number;
  // What went wrong with them on the day, in the order the check-in names them: broken promises first.
  losses: { reason: LossReason; bubbleId: string | null }[];
  // Something done for them on the day (a done, "We caught up").
  didSomething: boolean;
  // Days that counted toward their next pip since their pips last changed, before this day.
  progress: number;
  // Broken promises whose pip comes back today: made up by a promise kept on one of the next 7 days, or Did it
  // another day. Only ones that took a pip.
  madeUp: string[];
}

// The day's changes for one friend, in order. At most one change up or down a day: a loss beats a gain, and a day with
// a loss doesn't count toward the next pip (Q34 e); several losses (a promise dated on the rhythm's due day that breaks
// as the rhythm runs out) cost one. Never below 1 or above 5. A made-up promise cancels its own loss: not a gain, so
// the one-a-day limit never blocks it.
export function pipsForDay(day: FriendDay): { changes: PipChange[]; progress: number } {
  const changes: PipChange[] = [];
  let pips = day.pips;
  let progress = day.progress;
  const loss = day.losses[0];
  if (loss !== undefined) {
    if (pips > MIN_PIPS) {
      changes.push({ from: pips, to: pips - 1, reason: loss.reason, bubbleId: loss.bubbleId });
      pips -= 1;
      progress = 0;
    }
  } else if (day.didSomething) {
    progress += 1;
    if (progress >= DAYS_FOR_A_PIP && pips < MAX_PIPS) {
      changes.push({ from: pips, to: pips + 1, reason: "earned", bubbleId: null });
      pips += 1;
      progress = 0;
    }
  }
  for (const bubbleId of day.madeUp) {
    if (pips >= MAX_PIPS) break;
    changes.push({ from: pips, to: pips + 1, reason: "made_up", bubbleId });
    pips += 1;
  }
  return { changes, progress };
}

// What their rhythm costs on `day`, as it stood at the end of that day (`friend` read with the catch-ups up to then):
// running out on its due day, then one more every rhythm length while overdue (at least 7 days; weekly every week,
// monthly every month). Nothing during a break, with rhythm None, or while an open promise covers it ("A promise made
// for it hides it and stops the pips until that promise's day"). `promiseDays` are their open promises' days.
export function rhythmLoss(friend: RhythmFriend, day: string, promiseDays: string[]): LossReason | null {
  // Empty during a break and with rhythm None.
  const stretch = stretchOf(friend, day);
  if (stretch === null) return null;
  const late = dayNumber(day) - dayNumber(stretch.dueOn);
  if (late === 0) return "rhythm_ran_out";
  if (late < 0 || late % Math.max(friend.rhythmDays ?? 0, 7) !== 0) return null;
  return promiseDays.some((p) => p >= day && p <= addDays(day, 7)) ? null : "overdue";
}
