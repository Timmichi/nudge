// What the chat's friend_numbers look-up counts about a friend (specs/010-nudge-agent/tools.md). Pure: plain values in,
// plain values out. Days are Nudge days (YYYY-MM-DD).
import { countOutcomes, type Outcome, type PromiseCounts } from "./promise-counts.js";
import type { CountsAs } from "./stars.js";
import { addDays } from "./today.js";

export interface NumbersOf {
  // Each bubble done with them, ever: the day, and what it counts as.
  done: { on: string; countsAs: CountsAs }[];
  // Each promise with them: its day and how their part stands.
  promises: { day: string; outcome: Outcome }[];
}
export interface FriendNumbers {
  lastDid: string | null;
  lastMetUp: string | null;
  // Days, so two things done together on one day count once.
  done: number;
  metUp: number;
  promises: PromiseCounts;
}

// The first of the last `days` days, today counted, as "the last 30 days" is read (asked-days.ts).
export const sinceDay = (today: string, days: number): string => addDays(today, 1 - days);

export function friendNumbers({ done, promises }: NumbersOf, today: string, days: number): FriendNumbers {
  const since = sinceDay(today, days);
  const did = daysOf(done);
  const metUp = daysOf(done.filter((d) => d.countsAs === "meet_up"));
  const recent = (all: string[]) => all.filter((day) => day >= since && day <= today).length;
  return {
    lastDid: did.at(-1) ?? null,
    lastMetUp: metUp.at(-1) ?? null,
    done: recent(did),
    metUp: recent(metUp),
    promises: countOutcomes(promises.filter((p) => p.day >= since && p.day <= today).map((p) => p.outcome)),
  };
}

const daysOf = (done: NumbersOf["done"]): string[] => [...new Set(done.map((d) => d.on))].sort();

export type NumbersSort = "most_done" | "most_met_up" | "on_time" | "longest_since";
export interface Ranked extends FriendNumbers {
  name: string;
  addedOn: string;
  // Their page's "13 of 16" (rules/tag.ts onTime); null when nothing has counted yet.
  onTime: { good: number; of: number } | null;
}

// Best or longest first; ties by name. A friend with nothing to be on time for comes after the rest, and a friend you've done nothing with yet
// counts from the day you added them.
export function byNumbers(sort: NumbersSort): (a: Ranked, b: Ranked) => number {
  const share = ({ onTime }: Ranked) => (onTime === null ? -1 : onTime.good / onTime.of);
  const since = (friend: Ranked) => friend.lastDid ?? friend.addedOn;
  const order: Record<NumbersSort, (a: Ranked, b: Ranked) => number> = {
    most_done: (a, b) => b.done - a.done,
    most_met_up: (a, b) => b.metUp - a.metUp,
    on_time: (a, b) => share(b) - share(a),
    longest_since: (a, b) => (since(a) < since(b) ? -1 : since(a) > since(b) ? 1 : 0),
  };
  return (a, b) => order[sort](a, b) || a.name.localeCompare(b.name);
}

// A rhythm as the app says it (iOS Rhythm.words): "every 2 weeks", "none".
const named: Record<number, string> = { 1: "every day", 7: "every week", 14: "every 2 weeks", 30: "every month", 90: "every 3 months", 182: "twice a year", 365: "once a year" };
export const rhythmWords = (days: number | null): string => (days === null ? "none" : (named[days] ?? `every ${String(days)} days`));
