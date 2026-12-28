// The flame (specs/008-stars-streak "The streak"): days in a row that nobody was late. It grows by 1 a day as soon as
// nobody is late, waits while someone is 1 or 2 days late, and goes out on the third day, or at once when you let go of
// a missed promise or take a due or late friend off your days. Once a calendar month you can save it on that third day.
// Pure: plain values in, no database and no clock.
import { daysLateFrom, lateFrom, lateFromAtStart, type LateDays, type Miss, type PutOut } from "./late.js";
import { addDays } from "./today.js";

// 1 and 2 days late pause the flame, the third puts it out.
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
// one that put it out. A day nobody was late and nobody had a rhythm is a pause: the number stays. `save` is for a third
// day late: "open" while today can still save it, "used" once it did.
export type FlameDay = { day: string; count: number } & (
  | { change: "grew"; cause: null }
  | { change: "paused"; cause: null; save?: "open" | "used" }
  | { change: "out"; cause: OutCause }
);

// The friend who has waited longest, if that's the third day or later. `lateOn` says whether it's as `day` starts
// (lateFromAtStart) or as it ends (lateFrom).
function farAway(friends: FlameFriend[], day: string, lateOn: (misses: Miss[], day: string) => string | null): (OutCause & { days: number }) | null {
  let longest: { friendId: string; from: string } | null = null;
  for (const { friendId, misses } of friends) {
    const from = lateOn(misses, day);
    if (from !== null && (longest === null || from < longest.from)) longest = { friendId, from };
  }
  if (longest === null) return null;
  const days = daysLateFrom(longest.from, day);
  return days < OUT_AFTER_DAYS ? null : { friendId: longest.friendId, why: "far_away", days };
}

const monthOf = (day: string): string => day.slice(0, 7);

// Whether the save of `day`'s calendar month is used. `lastSave` is the last day the flame was saved.
export const saveUsed = (lastSave: string | null, day: string): boolean => lastSave !== null && monthOf(lastSave) === monthOf(day);

function putOutOn(friends: FlameFriend[], day: string): OutCause | null {
  for (const { friendId, putOuts } of friends) {
    const putOut = putOuts.find((p) => p.on === day);
    if (putOut !== undefined) return { friendId, why: putOut.why };
  }
  return null;
}

const hadRhythm = (friend: FlameFriend, day: string): boolean =>
  friend.rhythm.some((r) => r.from <= day && (r.to === null || day < r.to));

// What the days before the ones being counted left: the last of them (null if the flame hadn't started), and the last day
// it was saved.
export interface FlameBefore {
  day: FlameDay | null;
  lastSave: string | null;
}

// Each day from `from` to today, after `before`. It starts with your first catch-up, so days before that aren't here.
export function flameDays(friends: FlameFriend[], from: string, today: string, before: FlameBefore): FlameDay[] {
  const firstCatchUp = friends.flatMap((f) => f.catchUps).sort()[0];
  const days: FlameDay[] = [];
  let last = before.day;
  let lastSave = before.lastSave;
  for (let day = from; day <= today; day = addDays(day, 1)) {
    if (last === null && (firstCatchUp === undefined || day < firstCatchUp)) continue;
    const next = flameOn(friends, day, today, last, lastSave);
    if (next === null) continue;
    if (next.change === "paused" && next.save === "used") lastSave = day;
    days.push(next);
    last = next;
  }
  return days;
}

// The third day late, with this month's save unused: catching up before it ends keeps the number, with everyone who has
// waited that long. Someone 1 or 2 days late only pauses it, as on any day. Null when there's nothing to save, or it's over.
function saveOn(friends: FlameFriend[], day: string, today: string, last: FlameDay | null, lastSave: string | null): "open" | "used" | null {
  if (last === null || last.change === "out" || saveUsed(lastSave, day)) return null;
  if (farAway(friends, day, lateFromAtStart)?.days !== OUT_AFTER_DAYS || putOutOn(friends, day) !== null) return null;
  if (farAway(friends, day, lateFrom) === null) return "used";
  return day === today ? "open" : null;
}

function flameOn(friends: FlameFriend[], day: string, today: string, last: FlameDay | null, lastSave: string | null): FlameDay | null {
  const count = last?.count ?? 0;
  const save = saveOn(friends, day, today, last, lastSave);
  if (save !== null) return { day, change: "paused", count, cause: null, save };
  const alreadyOut = last?.change === "out" ? last.cause : null;
  const tooLate = farAway(friends, day, lateFromAtStart);
  const outAtStart = alreadyOut ?? (tooLate === null ? null : { friendId: tooLate.friendId, why: tooLate.why });
  const putOut = putOutOn(friends, day);
  const someoneLate = friends.some((f) => lateFrom(f.misses, day) !== null);
  const grows = putOut === null && !someoneLate && friends.some((f) => hadRhythm(f, day));
  if (grows) return { day, change: "grew", count: outAtStart === null ? count + 1 : 1, cause: null };
  // Not started yet: it can't pause or go out.
  if (last === null) return null;
  const cause = outAtStart ?? putOut;
  return cause === null ? { day, change: "paused", count, cause: null } : { day, change: "out", count: 0, cause };
}
