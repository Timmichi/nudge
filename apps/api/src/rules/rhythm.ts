// A friend's rhythm (nudge-rebuild-spec F5; specs/006-nudges "The rules"): when the clock starts, the due day, the
// day a rhythm nudge starts showing, what a promise covers, Not today, the days a promise from a rhythm nudge may take,
// a rhythm change (5a), and what a catch-up or a "Sam cancelled" does. Pure: plain values in, no database and no
// clock. Days are Nudge days (YYYY-MM-DD) in your time zone (day.ts).
import { addDays, dayNumber, stillOverdue } from "./today.js";

export interface RhythmFriend {
  // Empty is rhythm None: never due.
  rhythmDays: number | null;
  // The due day a "more often" change set (friends.rhythm_due_on), until the clock starts again.
  rhythmDueOn: string | null;
  // A "less often" change waiting for the next catch-up (friends.next_rhythm_days).
  nextRhythmDays: number | null;
  addedOn: string;
  lastCaughtUpOn: string | null;
  // The days they cancelled a promise with you on its day ("Sam cancelled"), any order.
  cancelledOn: string[];
  // The latest break (specs/003-friends): breakUntil is the day they're back; empty while started is "Until I'm ready".
  breakStartedOn: string | null;
  breakUntil: string | null;
}

// One stretch of the rhythm: it runs from start, is due on dueOn, and its rhythm nudge shows from showsFrom.
export interface Stretch {
  start: string;
  dueOn: string;
  showsFrom: string;
}

const latest = (days: (string | null)[]): string | null =>
  days.reduce<string | null>((a, b) => (b !== null && (a === null || b > a) ? b : a), null);

// On a break today: started, and not yet at the day they're back. No nudges and never due meanwhile.
export const onBreakOn = (friend: { breakStartedOn: string | null; breakUntil: string | null }, today: string): boolean =>
  friend.breakStartedOn !== null && (friend.breakUntil === null || today < friend.breakUntil);

// The clock starts at the latest of the last catch-up, the day you added them, the end of a break and a "Sam
// cancelled" day. A cancel counts only once in a row: the first after the last catch-up; another with no catch-up
// between lets the rhythm run out as usual (F4).
export function clockStart(friend: RhythmFriend): string {
  const caughtUp = friend.lastCaughtUpOn;
  const firstCancel = [...friend.cancelledOn].sort().find((day) => caughtUp === null || day > caughtUp) ?? null;
  return latest([friend.addedOn, friend.breakUntil, caughtUp, firstCancel]) ?? friend.addedOn;
}

// How many days before the due day the rhythm nudge shows: a quarter of the rhythm, rounded, at least 1 and at most 7
// (weekly 2, every 2 weeks 4, monthly 7). A daily rhythm shows on its due day only, so a catch-up today ends today's.
export const daysEarly = (rhythmDays: number): number =>
  Math.min(rhythmDays - 1, 7, Math.max(1, Math.round(rhythmDays / 4)));

// The stretch as the dates say, break or not.
function stretchAt(friend: RhythmFriend): Stretch | null {
  if (friend.rhythmDays === null) return null;
  const start = clockStart(friend);
  // A "more often" due day holds until the clock starts again. Any start on or after the day of the change (a break
  // ending, a catch-up) gives a later due day than it, so taking the later of the two lets it go by itself; renew()
  // also empties it for a cancel dated before the change.
  const dueOn = latest([addDays(start, friend.rhythmDays), friend.rhythmDueOn]) ?? start;
  return { start, dueOn, showsFrom: addDays(dueOn, -daysEarly(friend.rhythmDays)) };
}

// The stretch running today, or null with rhythm None or during a break.
export const stretchOf = (friend: RhythmFriend, today: string): Stretch | null =>
  onBreakOn(friend, today) ? null : stretchAt(friend);

// The new dates of a rhythm nudge still open from before their latest break, once that break is over (specs/003-friends
// "Taking a break from a friend"): the new stretch's, on Today at once if it already shows. null while the break is on,
// when the nudge has those dates, when the rhythm has started again since (renew() saw to it), and while the nudge
// still waits in the check-in for a day before the break (not `answered` yet).
export function afterBreak(
  friend: RhythmFriend,
  nudge: { day: string; dueOn: string },
  today: string,
  answered = false,
): { day: string; dueOn: string } | null {
  const stretch = stretchOf(friend, today);
  if (stretch === null || friend.breakStartedOn === null || stretch.start !== friend.breakUntil) return null;
  const waits = !answered && nudge.day < friend.breakStartedOn && nudge.dueOn >= nudge.day;
  if (waits || (nudge.dueOn === stretch.dueOn && nudge.day >= stretch.start)) return null;
  return { day: latest([today, stretch.showsFrom]) ?? today, dueOn: stretch.dueOn };
}

export const daysOverdue = (stretch: Stretch, today: string): number =>
  Math.max(0, dayNumber(today) - dayNumber(stretch.dueOn));

// Whether an open promise with them on promiseDay covers the rhythm: it hides the rhythm nudge and renews the rhythm
// when kept. Before the due day, any dated after the stretch's start up to the due day; once overdue, one dated today
// to 7 days ahead (the days Promise offers then), so a promise months away never hides an overdue friend (Tim,
// 2026-12-12). One dated on or before the day the clock started can't move it, so keeping it renews nothing and it
// never covers: an old promise still open from before the last catch-up would otherwise hide the nudge for good.
export const covers = (stretch: Pick<Stretch, "start" | "dueOn">, promiseDay: string, today: string): boolean =>
  today > stretch.dueOn
    ? promiseDay >= today && promiseDay <= addDays(today, 7)
    : promiseDay > stretch.start && promiseDay <= stretch.dueOn;

// Not today: the rhythm nudge's new day (tomorrow), or null on its due day (its due_on), when it's locked. Overdue, it
// can go to tomorrow again every day.
export const notToday = (dueOn: string, today: string): string | null => (today === dueOn ? null : addDays(today, 1));

// When their next rhythm nudge comes, for the chat to say (specs/010-nudge-agent, "Answers about Nudge itself"): `made` once
// it's there, so today's is on Today; `checkIn` is the day of one left open, which waits in the check-in. `openOn` and
// `openDueOn` are the open one's day and due day (after a break, its new ones), `promised` the days of your open promises
// with them, `madeFor` the last day whose nudges are made. One held back a night by nudges a day isn't foreseen.
export type NextRhythmNudge = { on: string; made: boolean } | { checkIn: string } | { coveredBy: string } | { none: "no rhythm" | "break" };
export function nextRhythmNudge(
  friend: RhythmFriend,
  today: string,
  { madeFor, openOn, openDueOn, promised }: { madeFor: string | null; openOn: string | null; openDueOn: string | null; promised: string[] },
): NextRhythmNudge {
  const stretch = stretchOf(friend, today);
  if (stretch === null) return { none: friend.rhythmDays === null ? "no rhythm" : "break" };
  const coveredBy = latest(promised.filter((day) => covers(stretch, day, today)));
  if (coveredBy !== null) return { coveredBy };
  if (openOn !== null) {
    const on = (openDueOn === null ? null : afterBreak(friend, { day: openOn, dueOn: openDueOn }, today)?.day) ?? openOn;
    if (on >= today) return { on, made: true };
    return stillOverdue({ nudgeType: "rhythm", day: on, dueOn: openDueOn }, today) ? { on: today, made: true } : { checkIn: on };
  }
  const nextNight = madeFor === null ? today : addDays(madeFor, 1);
  return { on: latest([today, stretch.showsFrom, nextNight]) ?? today, made: false };
}

// The days a promise made from a rhythm nudge may take: today to the due day; once overdue, today to 7 days ahead.
export const promiseDays = (stretch: Stretch, today: string): { first: string; last: string } => ({
  first: today,
  last: today > stretch.dueOn ? addDays(today, 7) : stretch.dueOn,
});

export type RhythmSetting = Pick<RhythmFriend, "rhythmDays" | "rhythmDueOn" | "nextRhythmDays">;

// A rhythm change (5a), like a phone plan: more often applies now, due on the sooner of the old due day and today +
// the new rhythm, so it never makes you overdue at once and never helps with what's already due; less often waits
// for the next catch-up while the rhythm now running carries on; None applies now.
export function changeRhythm(friend: RhythmFriend, today: string, rhythmDays: number | null): RhythmSetting {
  if (rhythmDays === null) return { rhythmDays: null, rhythmDueOn: null, nextRhythmDays: null };
  const running = friend.rhythmDays;
  if (running !== null && rhythmDays >= running) {
    return { rhythmDays: running, rhythmDueOn: friend.rhythmDueOn, nextRhythmDays: rhythmDays === running ? null : rhythmDays };
  }
  // More often during a break: nothing is due until it ends, so the new rhythm counts from the break's end.
  if (onBreakOn(friend, today)) return { rhythmDays, rhythmDueOn: null, nextRhythmDays: null };
  const now = stretchAt(friend);
  const sooner = addDays(today, rhythmDays);
  return { rhythmDays, rhythmDueOn: now !== null && now.dueOn < sooner ? now.dueOn : sooner, nextRhythmDays: null };
}

// What a catch-up, or a "Sam cancelled", dated `on` does, with the friend as it stands after. A catch-up is always
// recorded and starts a waiting "less often" change. When the clock starts again, a "more often" due day is done with,
// and the open rhythm nudge closes if the new stretch shows after today (done if it was the one done, else
// not_needed), or is re-dated if not (a backdated one). One that doesn't move the clock (dated before its start, or
// a second cancel in a row) leaves the nudge as it is, re-dated only if the due day changed.
export function renew(
  friend: RhythmFriend,
  on: string,
  kind: "catch_up" | "cancelled",
  today: string,
): { friend: RhythmFriend; nudge: "close" | "redate" | "unchanged" } {
  let after: RhythmFriend =
    kind === "catch_up"
      ? {
          ...friend,
          lastCaughtUpOn: latest([friend.lastCaughtUpOn, on]),
          rhythmDays: friend.nextRhythmDays ?? friend.rhythmDays,
          nextRhythmDays: null,
        }
      : { ...friend, cancelledOn: [...friend.cancelledOn, on] };
  const moved = clockStart(after) !== clockStart(friend);
  if (moved) after = { ...after, rhythmDueOn: null };
  const before = stretchAt(friend);
  const now = stretchAt(after);
  if (moved && (now === null || now.showsFrom > today)) return { friend: after, nudge: "close" };
  return { friend: after, nudge: now?.dueOn !== before?.dueOn ? "redate" : "unchanged" };
}

// What a bubble with this friend renews if it's done on `on` (today, or a promise's day): while their rhythm is in its
// window (from its shows-from day), the next due day it would give, for the "↻ Renews rhythm" mark (specs/006-nudges).
// A promise renews it only if it covers it; the rhythm nudge itself isn't marked. null when it renews nothing now.
export function renewsRhythm(
  friend: RhythmFriend,
  bubble: { kind: "nudge" | "promise" | "caught_up"; nudgeType: string | null; day: string | null },
  today: string,
): { nextDueOn: string } | null {
  const stretch = stretchOf(friend, today);
  if (stretch === null || today < stretch.showsFrom || bubble.kind === "caught_up") return null;
  if (bubble.kind === "nudge" && bubble.nudgeType === "rhythm") return null;
  const on = bubble.kind === "promise" && bubble.day !== null ? bubble.day : today;
  if (bubble.kind === "promise" && !covers(stretch, on, today)) return null;
  const next = stretchOf(renew(friend, on, "catch_up", today).friend, on);
  return next === null ? null : { nextDueOn: next.dueOn };
}
