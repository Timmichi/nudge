// What the chat's friend_numbers look-up counts about a friend (specs/010-nudge-agent/tools.md). Pure: plain values in,
// plain values out. Days are Nudge days (YYYY-MM-DD).
import { countOutcomes, type Outcome, type PromiseCounts } from "./promise-counts.js";
import { clockStart, daysOverdue, stretchOf, type RhythmFriend } from "./rhythm.js";
import type { CountsAs } from "./stars.js";
import { addDays } from "./today.js";

export interface NumbersOf {
  friend: RhythmFriend;
  // Each bubble done with them, ever: the day, and what it counts as.
  done: { on: string; countsAs: CountsAs }[];
  // Each promise with them: its day and how their part stands.
  promises: { day: string; outcome: Outcome }[];
}
export interface FriendNumbers {
  rhythmKept: { days: number; of: number } | null;
  lastDid: string | null;
  lastMetUp: string | null;
  // Days, so two things done together on one day count once.
  done: number;
  metUp: number;
  promises: PromiseCounts;
}

// The first of the last `days` days, today counted, as "the last 30 days" is read (asked-days.ts).
export const sinceDay = (today: string, days: number): string => addDays(today, 1 - days);

export function friendNumbers({ friend, done, promises }: NumbersOf, today: string, days: number): FriendNumbers {
  const since = sinceDay(today, days);
  const did = daysOf(done);
  const metUp = daysOf(done.filter((d) => d.countsAs === "meet_up"));
  const recent = (all: string[]) => all.filter((day) => day >= since && day <= today).length;
  return {
    rhythmKept: rhythmKept(friend, did, today, days),
    lastDid: did.at(-1) ?? null,
    lastMetUp: metUp.at(-1) ?? null,
    done: recent(did),
    metUp: recent(metUp),
    promises: countOutcomes(promises.filter((p) => p.day >= since && p.day <= today).map((p) => p.outcome)),
  };
}

const daysOf = (done: NumbersOf["done"]): string[] => [...new Set(done.map((d) => d.on))].sort();

// Of the last `days` days, today included, those their rhythm wasn't overdue: each day is judged by the catch-ups and
// "Sam cancelled" days up to it, with today's rhythm. Days before they were added or on their latest break don't count.
// null with rhythm None, or when no day counts.
function rhythmKept(friend: RhythmFriend, did: string[], today: string, days: number): { days: number; of: number } | null {
  let kept = 0;
  let of = 0;
  // The app's own last catch-up too: its bubble may be in Recently deleted, but it still renewed the rhythm.
  const caughtUp = friend.lastCaughtUpOn === null ? did : [...did, friend.lastCaughtUpOn];
  for (let day = sinceDay(today, days); day <= today; day = addDays(day, 1)) {
    if (day < friend.addedOn) continue;
    const onBreakYet = friend.breakStartedOn !== null && friend.breakStartedOn <= day;
    const then: RhythmFriend = {
      ...friend,
      lastCaughtUpOn: caughtUp.reduce<string | null>((last, on) => (on <= day && (last === null || on > last) ? on : last), null),
      cancelledOn: friend.cancelledOn.filter((on) => on <= day),
      breakStartedOn: onBreakYet ? friend.breakStartedOn : null,
      breakUntil: onBreakYet ? friend.breakUntil : null,
    };
    // A due day set by changing the rhythm is only for the stretch running now, not the ones before it.
    const stretch = stretchOf(clockStart(then) === clockStart(friend) ? then : { ...then, rhythmDueOn: null }, day);
    if (stretch === null) continue;
    of += 1;
    if (daysOverdue(stretch, day) === 0) kept += 1;
  }
  return of === 0 ? null : { days: kept, of };
}

export type NumbersSort = "most_done" | "most_met_up" | "rhythm_kept" | "longest_since";
export interface Ranked extends FriendNumbers {
  name: string;
  addedOn: string;
}

// Best or longest first; ties by name. No rhythm comes after every rhythm, and a friend you've done nothing with yet
// counts from the day you added them.
export function byNumbers(sort: NumbersSort): (a: Ranked, b: Ranked) => number {
  const share = ({ rhythmKept: kept }: Ranked) => (kept === null ? -1 : kept.days / kept.of);
  const since = (friend: Ranked) => friend.lastDid ?? friend.addedOn;
  const order: Record<NumbersSort, (a: Ranked, b: Ranked) => number> = {
    most_done: (a, b) => b.done - a.done,
    most_met_up: (a, b) => b.metUp - a.metUp,
    rhythm_kept: (a, b) => share(b) - share(a),
    longest_since: (a, b) => (since(a) < since(b) ? -1 : since(a) > since(b) ? 1 : 0),
  };
  return (a, b) => order[sort](a, b) || a.name.localeCompare(b.name);
}

// A rhythm as the app says it (iOS Rhythm.words): "every 2 weeks", "none".
const named: Record<number, string> = { 1: "every day", 7: "every week", 14: "every 2 weeks", 30: "every month", 90: "every 3 months", 182: "twice a year", 365: "once a year" };
export const rhythmWords = (days: number | null): string => (days === null ? "none" : (named[days] ?? `every ${String(days)} days`));
