// Patterns in What Nudge knows (specs/015-notes, "What Nudge knows"): counted by code from your done, skipped and
// expired bubbles with one friend in the last 90 days, never guessed by the AI. Pure: plain values in, plain values
// out. Days are your local dates (YYYY-MM-DD). Thresholds agreed for S6 on 2026-12-21.
import type { CountsAs } from "./stars.js";
import { addDays, dayNumber } from "./today.js";

export const PATTERN_DAYS = 90;
const AT_LEAST_DONE = 4;
const AT_LEAST_SKIPPED = 3;

// One bubble row with the friend: done counts by its done day, skipped and expired by the bubble's day.
export interface Answered {
  countsAs: CountsAs;
  state: "done" | "skipped" | "expired";
  on: string;
}

export interface Pattern {
  // Its key in friends.hidden_patterns once removed: "mostly:text", "skips:call", "usually:saturday".
  key: string;
  text: string;
}

// Only kinds with a plain sentence; "You mostly give Priya" or "You mostly think of them" don't read.
const mostlyWords: Partial<Record<CountsAs, (name: string) => string>> = {
  text: (name) => `You mostly text ${name}`,
  call: (name) => `You mostly call ${name}`,
  meet_up: (name) => `You mostly meet up with ${name}`,
};
const skipsWords: Partial<Record<CountsAs, (name: string) => string>> = {
  text: (name) => `You often skip texting ${name}`,
  call: (name) => `You often skip calls with ${name}`,
  meet_up: (name) => `You often skip meeting up with ${name}`,
};
// Day 0 of dayNumber (Jan 1 1970) was a Thursday.
const weekdays = ["thursday", "friday", "saturday", "sunday", "monday", "tuesday", "wednesday"] as const;
const weekdayOf = (date: string) => weekdays[((dayNumber(date) % 7) + 7) % 7] ?? "monday";
const capital = (word: string) => word.charAt(0).toUpperCase() + word.slice(1);

const KEY = new RegExp(
  `^(?:mostly:(?:${Object.keys(mostlyWords).join("|")})|skips:(?:${Object.keys(skipsWords).join("|")})|usually:(?:${weekdays.join("|")}))$`,
);

// A key DELETE /friends/:id/patterns/:key may hide: one of the three kinds, with a kind or weekday that has words.
export const isPatternKey = (key: string): boolean => KEY.test(key);

// The thing that's more than half of `items`, if any.
function most<T>(items: T[]): T | null {
  const counts = new Map<T, number>();
  for (const item of items) counts.set(item, (counts.get(item) ?? 0) + 1);
  for (const [item, count] of counts) if (count * 2 > items.length) return item;
  return null;
}

// The friend's patterns, in the order mostly, usually, skips; `name` is their plain name; `hidden` the keys removed.
export function patternsFor(rows: Answered[], name: string, hidden: string[], today: string): Pattern[] {
  const since = addDays(today, -PATTERN_DAYS);
  const recent = rows.filter((r) => r.on >= since && r.on <= today);
  const done = recent.filter((r) => r.state === "done");
  const found: Pattern[] = [];
  if (done.length >= AT_LEAST_DONE) {
    const kind = most(done.map((r) => r.countsAs));
    const words = kind === null ? undefined : mostlyWords[kind];
    if (kind !== null && words !== undefined) found.push({ key: `mostly:${kind}`, text: words(name) });
  }
  // By days, so three catch-ups on one Saturday are one Saturday (from /code-review).
  const doneDays = [...new Set(done.map((r) => r.on))];
  if (doneDays.length >= AT_LEAST_DONE) {
    const weekday = most(doneDays.map(weekdayOf));
    if (weekday !== null) found.push({ key: `usually:${weekday}`, text: `Usually ${capital(weekday)}s` });
  }
  for (const [kind, words] of Object.entries(skipsWords) as [CountsAs, (name: string) => string][]) {
    const ofKind = recent.filter((r) => r.countsAs === kind);
    const skips = ofKind.filter((r) => r.state !== "done").length;
    if (skips >= AT_LEAST_SKIPPED && skips * 2 >= ofKind.length) found.push({ key: `skips:${kind}`, text: words(name) });
  }
  return found.filter((p) => !hidden.includes(p.key));
}
