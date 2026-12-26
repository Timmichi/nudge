// The flame (specs/008-stars-streak "The streak"): days in a row that nobody was late. It grows by 1 a day as soon as
// nobody is late, waits while someone is 1 or 2 days late, and goes out on the third day, or at once when you let go of
// a missed promise or take a due or late friend off your days. Pure: plain values in, no database and no clock.
import { daysLateFrom, lateFrom, lateFromAtStart, type LateDays, type PutOut } from "./late.js";
import { addDays } from "./today.js";

// Three strikes: 1 and 2 days late pause the flame, the third puts it out.
export const OUT_AFTER_DAYS = 3;

export interface FlameFriend extends LateDays {
  friendId: string;
  catchUps: string[];
}

// Whose lateness put the flame out, and why.
export interface OutCause {
  friendId: string;
  why: "far_away" | PutOut["why"];
}

// One day of the flame as it ended, or as it stands for today. While it's out the count is 0 and the cause stays the
// one that put it out. A day nobody was late and nobody had a rhythm is a pause: the number stays.
export type FlameDay = { day: string; count: number } & ({ change: "grew" | "paused"; cause: null } | { change: "out"; cause: OutCause });

// The friend who has waited longest as `day` starts, if that's the third day or later.
function farAway(friends: FlameFriend[], day: string): OutCause | null {
  let longest: { friendId: string; from: string } | null = null;
  for (const { friendId, misses } of friends) {
    const from = lateFromAtStart(misses, day);
    if (from !== null && (longest === null || from < longest.from)) longest = { friendId, from };
  }
  if (longest === null || daysLateFrom(longest.from, day) < OUT_AFTER_DAYS) return null;
  return { friendId: longest.friendId, why: "far_away" };
}

function putOutOn(friends: FlameFriend[], day: string): OutCause | null {
  for (const { friendId, putOuts } of friends) {
    const putOut = putOuts.find((p) => p.on === day);
    if (putOut !== undefined) return { friendId, why: putOut.why };
  }
  return null;
}

const hadRhythm = (friend: FlameFriend, day: string): boolean =>
  friend.rhythm.some((r) => r.from <= day && (r.to === null || day < r.to));

// Each day from `from` to today, after `before` (the last day before `from`, or null if the flame hadn't started). It
// starts with your first catch-up, so days before that aren't here.
export function flameDays(friends: FlameFriend[], from: string, today: string, before: FlameDay | null): FlameDay[] {
  const firstCatchUp = friends.flatMap((f) => f.catchUps).sort()[0];
  const days: FlameDay[] = [];
  let last = before;
  for (let day = from; day <= today; day = addDays(day, 1)) {
    if (last === null && (firstCatchUp === undefined || day < firstCatchUp)) continue;
    const next = flameOn(friends, day, last);
    if (next === null) continue;
    days.push(next);
    last = next;
  }
  return days;
}

function flameOn(friends: FlameFriend[], day: string, last: FlameDay | null): FlameDay | null {
  const count = last?.count ?? 0;
  const alreadyOut = last?.change === "out" ? last.cause : null;
  const tooLate = farAway(friends, day);
  const outAtStart = alreadyOut ?? tooLate;
  const putOut = putOutOn(friends, day);
  const someoneLate = friends.some((f) => lateFrom(f.misses, day) !== null);
  const grows = putOut === null && !someoneLate && friends.some((f) => hadRhythm(f, day));
  if (grows) return { day, change: "grew", count: outAtStart === null ? count + 1 : 1, cause: null };
  // Not started yet: it can't pause or go out.
  if (last === null) return null;
  const cause = outAtStart ?? putOut;
  return cause === null ? { day, change: "paused", count, cause: null } : { day, change: "out", count: 0, cause };
}
