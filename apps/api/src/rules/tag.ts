// The one word per friend that says how things stand (specs/008-stars-streak "The tag"), the order of Friends, and "On
// time" on a friend's page. Worked out each time and never stored. Pure: plain values in, no database and no clock.
import { asKept, daysLateFrom, lateFrom, type Miss, type PromiseDay } from "./late.js";
import { OUT_AFTER_DAYS } from "./flame.js";
import { addDays } from "./today.js";

export const TAGS = ["caught_up", "due", "drifting", "far_away", "on_break"] as const;
export type Tag = (typeof TAGS)[number];

export interface Standing {
  tag: Tag;
  // 0 while nobody is waiting.
  daysLate: number;
  // The next due day, or the one that passed; empty with rhythm None and during a break.
  dueOn: string | null;
}

// Whether a missed promise you let go of still keeps them drifting: until you catch up (specs/008-stars-streak waiting 3).
export const letGoStands = (misses: Miss[], lastCaughtUpOn: string | null): boolean =>
  misses.some((m) => m.ended?.by === "let_go" && (lastCaughtUpOn === null || lastCaughtUpOn < m.ended.on));

export function standingOf(
  // lastCaughtUpOn: the last day you caught up, or they cancelled, which counts the same.
  friend: { onBreak: boolean; dueOn: string | null; lastCaughtUpOn: string | null; misses: Miss[] },
  today: string,
): Standing {
  const daysLate = daysLateFrom(lateFrom(friend.misses, today), today);
  const { dueOn, lastCaughtUpOn } = friend;
  if (friend.onBreak) return { tag: "on_break", daysLate, dueOn: null };
  if (daysLate >= OUT_AFTER_DAYS) return { tag: "far_away", daysLate, dueOn };
  if (daysLate > 0 || letGoStands(friend.misses, lastCaughtUpOn)) return { tag: "drifting", daysLate, dueOn };
  return { tag: dueOn === today ? "due" : "caught_up", daysLate, dueOn };
}

// Friends: far away first, then drifting, then whoever is due soonest; no due day after those, and breaks last. Two the
// same are as far along as each other, for the caller to put by name.
const ORDER: Record<Tag, number> = { far_away: 0, drifting: 1, due: 2, caught_up: 2, on_break: 3 };
export function byStanding(a: Standing, b: Standing): number {
  const tag = ORDER[a.tag] - ORDER[b.tag];
  if (tag !== 0) return tag;
  if (a.daysLate !== b.daysLate) return b.daysLate - a.daysLate;
  if (a.dueOn === b.dueOn) return 0;
  if (a.dueOn === null) return 1;
  if (b.dueOn === null) return -1;
  return a.dueOn < b.dueOn ? -1 : 1;
}

export const ON_TIME_DAYS = 90;

// "13 of 16" over the last 90 days, today included. Counted: every promise whose day came, every due day missed, and
// every other day you caught up. Good: the ones that weren't late. A catch-up that ended a missed due day is that miss,
// never a second line.
export function onTime(
  friend: { promises: PromiseDay[]; misses: Miss[]; catchUps: string[] },
  today: string,
): { good: number; of: number } {
  const first = addDays(today, -(ON_TIME_DAYS - 1));
  const counts = (day: string): boolean => day >= first && day <= today;
  const promises = friend.promises.map(asKept);
  const kept = promises.flatMap((p) => (p.state === "kept" ? [p] : []));
  // One kept before its day counts on the day you did it.
  const keptOnTime = kept.filter((p) => p.on <= p.day && counts(p.on)).length;
  const keptLate = kept.filter((p) => p.on > p.day && counts(p.day)).length;
  const notKept = promises.filter((p) => p.state !== "kept" && counts(p.day) && (p.state === "let_go" || p.day < today)).length;
  const dueMissed = friend.misses.filter((m) => m.reason === "due_day" && counts(m.day)).length;
  const already = new Set([
    ...kept.map((p) => p.on),
    ...friend.misses.flatMap((m) => (m.reason === "due_day" ? (m.ended?.on ?? []) : (m.dueDayEndedOn ?? []))),
  ]);
  const others = [...new Set(friend.catchUps)].filter((day) => counts(day) && !already.has(day)).length;
  const good = keptOnTime + others;
  return { good, of: good + keptLate + notKept + dueMissed };
}

// A tag as the app says it (iOS FriendTag).
export const tagWords: Record<Tag, string> = { caught_up: "Caught up", due: "Due", drifting: "Drifting", far_away: "Far away", on_break: "On a break" };

// The five pips the TestFlight app still draws, worked out from the tag until no build in use reads them.
export function pipsOf(tag: Tag): number {
  if (tag === "far_away") return 1;
  return tag === "drifting" ? 2 : 5;
}
