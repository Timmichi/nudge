// Being late (specs/008-stars-streak "Due days and being late"): which days with one friend were missed, when each miss
// ended, and what put the flame out on the way. It reads everything that happened with that friend and works it out
// from the start each time, in the order of the days things happened and never the order you told Nudge about them. So
// logging a call for last Wednesday, or undoing it, needs no rule of its own. Pure: plain values in, no database and no
// clock. Days are Nudge days (YYYY-MM-DD) in your time zone (day.ts).
import { todayFor } from "./day.js";
import { changeRhythm, renew, stretchOf, type RhythmFriend } from "./rhythm.js";
import { addDays, dayNumber } from "./today.js";

// A promise with this friend whose day may have come. One called off before its day, or cancelled by them, isn't here:
// it costs nothing.
export type PromiseDay = { bubbleId: string; day: string } & (
  | { state: "open" }
  | { state: "kept"; on: string }
  // loggedSince: the days of catch-ups with them you logged after letting go.
  | { state: "let_go"; on: string; loggedSince: string[] }
);

export interface FriendHistory {
  friendId: string;
  addedOn: string;
  // The rhythm they were added with; empty is None.
  rhythmDays: number | null;
  // thenCaughtUp: you logged something with them later that same day, which starts a "less often" rhythm.
  rhythmChanges: { on: string; rhythmDays: number | null; thenCaughtUp?: boolean }[];
  // Every break: the day it started and the day they were back; empty is "Until I'm ready".
  breaks: { startedOn: string; until: string | null }[];
  // The day you deleted them, while they're in Recently deleted.
  removedOn: string | null;
  // The days you did anything with them, a kept promise included.
  catchUps: string[];
  // The days they cancelled a promise with you.
  cancelledOn: string[];
  promises: PromiseDay[];
}

export type EndedBy = "caught_up" | "kept" | "cancelled" | "let_go" | "break" | "removed";

// A day that was missed: the due day, or a promise's day. You're late from the day after it until it ended.
export interface Miss {
  day: string;
  reason: "due_day" | "promise";
  bubbleId: string | null;
  ended: { on: string; by: EndedBy } | null;
  // A promise's day that was their due day too: the day that half ended, when it has.
  dueDayEndedOn?: string;
  // The other way round: the promise has its answer, and only the due day is still to be put right.
  dueDayOnly?: true;
}

// Something you did that puts the flame out whatever the number (specs/008-stars-streak "The streak").
export interface PutOut {
  on: string;
  why: "let_go" | "break" | "removed";
}

export interface LateDays {
  misses: Miss[];
  putOuts: PutOut[];
  // When they had a rhythm: from its first day up to, and not including, `to` (empty: still).
  rhythm: { from: string; to: string | null }[];
}

type Event = { on: string } & (
  | { kind: "catch_up" }
  | { kind: "cancelled" }
  | { kind: "rhythm"; rhythmDays: number | null; first: boolean }
  | { kind: "break"; until: string | null }
  | { kind: "removed" }
);

// On one day what you did for them counts first, so a call and a break on the same day is a break from a friend you
// had caught up with. A new rhythm goes before a call only when you chose it before the call.
const ORDER = { catch_up: 0, cancelled: 1, rhythm: 2, break: 3, removed: 4 };

function eventsOf(friend: FriendHistory): Event[] {
  const events: Event[] = [
    ...[...new Set(friend.catchUps)].map((on) => ({ on, kind: "catch_up" as const })),
    ...friend.cancelledOn.map((on) => ({ on, kind: "cancelled" as const })),
    ...friend.rhythmChanges.map(({ on, rhythmDays, thenCaughtUp = false }) => ({ on, kind: "rhythm" as const, rhythmDays, first: thenCaughtUp })),
    ...friend.breaks.map(({ startedOn, until }) => ({ on: startedOn, kind: "break" as const, until })),
    ...(friend.removedOn === null ? [] : [{ on: friend.removedOn, kind: "removed" as const }]),
  ];
  const order = (event: Event): number => (event.kind === "rhythm" && event.first ? -1 : ORDER[event.kind]);
  return events.sort((a, b) => a.on.localeCompare(b.on) || order(a) - order(b));
}

function afterEvent(friend: RhythmFriend, event: Event): RhythmFriend {
  switch (event.kind) {
    case "catch_up":
    case "cancelled":
      return renew(friend, event.on, event.kind, event.on).friend;
    case "rhythm":
      return { ...friend, ...changeRhythm(friend, event.on, event.rhythmDays) };
    case "break":
      return { ...friend, breakStartedOn: event.on, breakUntil: event.until };
    case "removed":
      return { ...friend, rhythmDays: null };
  }
}

const ENDED_BY = { catch_up: "caught_up", cancelled: "cancelled", rhythm: "removed", break: "break", removed: "removed" } as const;

// The due days that passed with nothing done, and what put the flame out while they were due or late.
function dueDays(friend: FriendHistory, today: string): LateDays {
  const misses: Miss[] = [];
  const putOuts: PutOut[] = [];
  const rhythm: LateDays["rhythm"] = friend.rhythmDays === null ? [] : [{ from: friend.addedOn, to: null }];
  let now: RhythmFriend = {
    rhythmDays: friend.rhythmDays,
    rhythmDueOn: null,
    nextRhythmDays: null,
    addedOn: friend.addedOn,
    lastCaughtUpOn: null,
    cancelledOn: [],
    breakStartedOn: null,
    breakUntil: null,
  };
  for (const event of eventsOf(friend)) {
    const before = stretchOf(now, event.on)?.dueOn ?? null;
    const next = afterEvent(now, event);
    const after = stretchOf(next, event.on)?.dueOn ?? null;
    // A due day that passed only ends when the event really moves it: a second cancel in a row, or a new rhythm,
    // leaves you as late as you were.
    if (before !== null && before < event.on && before !== after) {
      misses.push({ day: before, reason: "due_day", bubbleId: null, ended: { on: event.on, by: ENDED_BY[event.kind] } });
    }
    // A break ended the day it started has a new due day already, and still counts.
    const tookAway = event.kind === "break" || (after === null && (event.kind === "rhythm" || event.kind === "removed"));
    if (tookAway && before !== null && before <= event.on) {
      putOuts.push({ on: event.on, why: event.kind === "break" ? "break" : "removed" });
    }
    if (now.rhythmDays === null && next.rhythmDays !== null) rhythm.push({ from: event.on, to: null });
    const running = rhythm.at(-1);
    if (now.rhythmDays !== null && next.rhythmDays === null && running !== undefined) running.to = event.on;
    now = next;
  }
  const due = stretchOf(now, today)?.dueOn ?? null;
  if (due !== null && due < today) misses.push({ day: due, reason: "due_day", bubbleId: null, ended: null });
  return { misses, putOuts, rhythm };
}

// A missed promise can be answered for 6 days. After that its question goes and the miss is final, so from then on any
// catch-up ends it, like a due day.
export const ANSWER_DAYS = 6;

// The Nudge day something was tapped, when the phone sends it later (specs/020-offline "Saving"): the day of `madeAt`.
// Today when it isn't said, or when a wrong clock puts it in the future; null when it was more than 6 days ago.
// shortcut: read in the time zone you're in now, not where you tapped it; send the zone too if a trip ever moves a day.
export function tapDay(user: { timeZone: string; daysAhead?: number }, madeAt: string | undefined, now: Date): string | null {
  const today = todayFor(user, now).date;
  if (madeAt === undefined) return today;
  const tapped = todayFor(user, new Date(madeAt)).date;
  if (tapped >= today) return today;
  return tapped < addDays(today, -ANSWER_DAYS) ? null : tapped;
}

// Whether a promise for `day` could still be answered when you tapped (`tapped`), and was missed for good by the day that
// got here.
export const missedSince = (day: string, tapped: string, arrivedOn: string): boolean =>
  day >= addDays(tapped, -ANSWER_DAYS) && day < addDays(arrivedOn, -ANSWER_DAYS);

// When a new or changed promise or reminder was tapped: `at` its moment, `today` its Nudge day. It can be older than an
// answer can and still save, while its own day hasn't passed: after 6 days `today` is the real one, and `tappedOn` still
// the day of the tap.
export interface Tap {
  today: string;
  tappedOn: string;
  at: Date;
}
export function tapOf(user: { timeZone: string; daysAhead?: number }, madeAt: string | undefined, now: Date): Tap {
  const at = madeAt === undefined ? now : new Date(Math.min(Date.parse(madeAt), now.getTime()));
  return { today: tapDay(user, madeAt, now) ?? todayFor(user, now).date, tappedOn: todayFor(user, at).date, at };
}

// The first day you can say you kept a late promise ("I did it earlier", specs/008-stars-streak "Logging an earlier
// day"): 6 days back, and never before you made it. A date of a repeat written after its day still takes that day.
export function doneFrom(promise: { day: string; promisedOn: (string | null)[] }, today: string): string {
  const made = promise.promisedOn.map((on) => (on === null || on > promise.day ? promise.day : on));
  return [addDays(today, -ANSWER_DAYS), ...made].reduce((a, b) => (b > a ? b : a));
}

function answerOf(promise: Exclude<PromiseDay, { state: "let_go" }>, catchUps: string[], today: string): Miss["ended"] {
  if (promise.state === "kept") return { on: promise.on, by: "kept" };
  const final = addDays(promise.day, ANSWER_DAYS + 1);
  const since = [...catchUps].sort().find((day) => day >= promise.day);
  if (today < final || since === undefined) return null;
  return { on: since > final ? since : final, by: "caught_up" };
}

// Letting go of a promise, then logging a catch-up for its day or a day before you let go: it counts as kept then,
// as if you had told Nudge at the time (specs/008-stars-streak "Logging an earlier day", 7).
export function asKept(promise: PromiseDay): PromiseDay {
  if (promise.state !== "let_go") return promise;
  const since = promise.loggedSince.filter((day) => day === promise.day || (day > promise.day && day < promise.on)).sort()[0];
  return since === undefined ? promise : { bubbleId: promise.bubbleId, day: promise.day, state: "kept", on: since };
}

// The promises whose day passed without being kept. Taking a break from them, setting their rhythm to None or deleting
// them ends those too, and puts the flame out; letting go does when nothing else already had.
function promiseDays(friend: FriendHistory, today: string): Pick<LateDays, "misses" | "putOuts"> {
  const misses: Miss[] = [];
  const putOuts: PutOut[] = [];
  const stops: { on: string; by: "break" | "removed" }[] = [
    ...friend.breaks.map(({ startedOn }) => ({ on: startedOn, by: "break" as const })),
    ...friend.rhythmChanges.filter((c) => c.rhythmDays === null).map(({ on }) => ({ on, by: "removed" as const })),
    ...(friend.removedOn === null ? [] : [{ on: friend.removedOn, by: "removed" as const }]),
  ].sort((a, b) => a.on.localeCompare(b.on));
  for (const promise of friend.promises.map(asKept)) {
    if (promise.state === "kept" && promise.on <= promise.day) continue;
    if (promise.state === "open" && promise.day >= today) continue;
    // One whose day came after you deleted them was never theirs to miss.
    if (friend.removedOn !== null && promise.day >= friend.removedOn) continue;
    const answer: Miss["ended"] =
      promise.state === "let_go" ? { on: promise.on, by: "let_go" } : answerOf(promise, friend.catchUps, today);
    const stop = stops.find((s) => s.on > promise.day && (answer === null || s.on < answer.on));
    if (stop !== undefined) putOuts.push({ on: stop.on, why: stop.by });
    else if (answer?.by === "let_go") putOuts.push({ on: answer.on, why: "let_go" });
    misses.push({ day: promise.day, reason: "promise", bubbleId: promise.bubbleId, ended: stop ?? answer });
  }
  return { misses, putOuts };
}

// One missed day is never two misses: a promise on the due day, or two promises on one day, is one. It ends when the
// last of them does.
function oncePerDay(misses: Miss[]): Miss[] {
  const byDay = new Map<string, Miss>();
  for (const miss of misses) {
    const other = byDay.get(miss.day);
    if (other === undefined) {
      byDay.set(miss.day, miss);
      continue;
    }
    const promise = other.reason === "promise" ? other : miss;
    const dueDay = [other, miss].find((m) => m.reason === "due_day")?.ended?.on ?? other.dueDayEndedOn;
    const last = other.ended === null || miss.ended === null ? null : other.ended.on > miss.ended.on ? other.ended : miss.ended;
    const answered = [other, miss].every((m) => m.reason === "due_day" || m.ended !== null || m.dueDayOnly === true);
    byDay.set(miss.day, {
      day: miss.day,
      reason: promise.reason,
      bubbleId: promise.bubbleId,
      ended: last,
      ...(dueDay === undefined ? {} : { dueDayEndedOn: dueDay }),
      ...(last === null && answered ? { dueDayOnly: true } : {}),
    });
  }
  return [...byDay.values()].sort((a, b) => a.day.localeCompare(b.day));
}

export function lateDays(friend: FriendHistory, today: string): LateDays {
  const due = dueDays(friend, today);
  const promised = promiseDays(friend, today);
  return {
    misses: oncePerDay([...due.misses, ...promised.misses]),
    putOuts: [...due.putOuts, ...promised.putOuts].sort((a, b) => a.on.localeCompare(b.on) || a.why.localeCompare(b.why)),
    rhythm: due.rhythm,
  };
}

const openOn = (miss: Miss, day: string): boolean => miss.day < day && (miss.ended === null || miss.ended.on > day);

// Whether only the promise's own answer ends this miss on `day`, and a call doesn't.
const needsAnswer = (miss: Miss, day: string): boolean =>
  miss.reason === "promise" && miss.dueDayOnly !== true && daysLateFrom(miss.day, day) <= ANSWER_DAYS;

// What ends being late from `miss` on `day`: any catch-up for a due day, its own answer for a promise.
export const reasonOn = (miss: Miss, day: string): Miss["reason"] => (needsAnswer(miss, day) ? "promise" : "due_day");

// Whether a missed promise still needs its answer on `day`, also one missed after the day you're late from.
export const promiseOpenOn = (misses: Miss[], day: string): boolean => misses.some((m) => openOn(m, day) && needsAnswer(m, day));

// The missed day you're late from as a day ends (or right now, for today): the one waiting longest, or null.
export function lateFrom(misses: Miss[], day: string): string | null {
  return misses.find((m) => openOn(m, day))?.day ?? null;
}

// The same as a day starts, at 3 AM, before anything you did on it.
export function lateFromAtStart(misses: Miss[], day: string): string | null {
  return misses.find((m) => m.day < day && (m.ended === null || m.ended.on >= day))?.day ?? null;
}

// Due Wednesday, so on Thursday 1 day late.
export const daysLateFrom = (missedOn: string | null, day: string): number =>
  missedOn === null ? 0 : dayNumber(day) - dayNumber(missedOn);
