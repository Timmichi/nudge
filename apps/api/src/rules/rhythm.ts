// A friend's rhythm (nudge-rebuild-spec F5; specs/008-stars-streak "Due days and being late"): when the clock starts,
// the due day, when "Catch up with Leo" (the rhythm nudge) shows, a rhythm change (5a), and what a catch-up or a "Sam
// cancelled" does. Pure: plain values in, no database and no
// clock. Days are Nudge days (YYYY-MM-DD) in your time zone (day.ts).
import { addDays, dayNumber } from "./today.js";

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

// One stretch of the rhythm: it runs from start and is due on dueOn, the day its rhythm nudge comes.
export interface Stretch {
  start: string;
  dueOn: string;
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

// The stretch as the dates say, break or not.
function stretchAt(friend: RhythmFriend): Stretch | null {
  if (friend.rhythmDays === null) return null;
  const start = clockStart(friend);
  // A "more often" due day holds until the clock starts again. Any start on or after the day of the change (a break
  // ending, a catch-up) gives a later due day than it, so taking the later of the two lets it go by itself; renew()
  // also empties it for a cancel dated before the change.
  const dueOn = latest([addDays(start, friend.rhythmDays), friend.rhythmDueOn]) ?? start;
  return { start, dueOn };
}

// The stretch running today, or null with rhythm None or during a break.
export const stretchOf = (friend: RhythmFriend, today: string): Stretch | null =>
  onBreakOn(friend, today) ? null : stretchAt(friend);

// The new dates of a rhythm nudge still open from before their latest break, once that break is over (specs/003-friends
// "Taking a break from a friend"): the new stretch's, today at the soonest. null while the break is on,
// when the nudge has those dates, and when the rhythm has started again since (renew() saw to it).
export function afterBreak(
  friend: RhythmFriend,
  nudge: { day: string; dueOn: string },
  today: string,
): { day: string; dueOn: string } | null {
  const stretch = stretchOf(friend, today);
  if (stretch === null || friend.breakStartedOn === null || stretch.start !== friend.breakUntil) return null;
  if (nudge.dueOn === stretch.dueOn && nudge.day >= stretch.start) return null;
  return { day: latest([today, stretch.dueOn]) ?? today, dueOn: stretch.dueOn };
}

export const daysOverdue = (stretch: Stretch, today: string): number =>
  Math.max(0, dayNumber(today) - dayNumber(stretch.dueOn));

// Whether an open promise with them stands in for "Catch up with Leo" until its day: one dated from today to the due
// day. It never moves the due day, so one for a later day changes nothing.
export const standsIn = (dueOn: string, promiseDay: string, today: string): boolean => promiseDay >= today && promiseDay <= dueOn;

// Whether "Catch up with Leo" is on Today. Never before its due day. On it, only when Leo has no other open bubble
// there. After it, until something is done for him, except beside an open promise for the due day itself: that's the
// same missed day, so it's asked about once.
export function dueBubbleShows(dueOn: string, today: string, leo: { otherBubbleToday: boolean; promisedForDueDay: boolean }): boolean {
  if (today < dueOn) return false;
  return today === dueOn ? !leo.otherBubbleToday : !leo.promisedForDueDay;
}

// When their next rhythm nudge comes, for the chat to say (specs/010-nudge-agent, "Answers about Nudge itself"): `made` once
// it's there, so today's is on Today, and so is one left open since an earlier day. `openOn` and
// `openDueOn` are the open one's day and due day (after a break, its new ones), `promised` the days of your open promises
// with them, `madeFor` the last day whose nudges are made, `behindAnother` whether it's due and Today shows another of
// their bubbles in its place (dueBubbleShows). `coveredBy` is a promise that stands in for it.
export type NextRhythmNudge = { on: string; made: boolean } | { coveredBy: string } | { none: "no rhythm" | "break" | "behind another" };

export interface RhythmNudgeNow {
  madeFor: string | null;
  openOn: string | null;
  openDueOn: string | null;
  promised: string[];
  behindAnother: boolean;
}

export function nextRhythmNudge(
  friend: RhythmFriend,
  today: string,
  { madeFor, openOn, openDueOn, promised, behindAnother }: RhythmNudgeNow,
): NextRhythmNudge {
  const stretch = stretchOf(friend, today);
  if (stretch === null) return { none: friend.rhythmDays === null ? "no rhythm" : "break" };
  const coveredBy = latest(promised.filter((day) => standsIn(stretch.dueOn, day, today)));
  if (coveredBy !== null) return { coveredBy };
  if (behindAnother) return { none: "behind another" };
  if (openOn !== null) {
    // One made early by the server before this rule has its due day still ahead.
    const on = (openDueOn === null ? null : afterBreak(friend, { day: openOn, dueOn: openDueOn }, today)?.day) ?? latest([openOn, openDueOn]);
    return { on: latest([today, on]) ?? today, made: true };
  }
  const nextNight = madeFor === null ? today : addDays(madeFor, 1);
  return { on: latest([today, stretch.dueOn, nextNight]) ?? today, made: false };
}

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
// and the open rhythm nudge closes if the new due day is after today (done if it was the one done, else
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
  if (moved && (now === null || now.dueOn > today)) return { friend: after, nudge: "close" };
  return { friend: after, nudge: now?.dueOn !== before?.dueOn ? "redate" : "unchanged" };
}

// What a bubble with this friend renews if it's done on its day (a promise's day still ahead, else today): once they're
// due, the next due day it would give, for the "↻ Renews rhythm" mark (specs/006-nudges). The rhythm nudge itself isn't
// marked. null when nobody is due yet.
export function renewsRhythm(
  friend: RhythmFriend,
  bubble: { kind: "nudge" | "promise" | "caught_up"; nudgeType: string | null; day: string | null },
  today: string,
): { nextDueOn: string } | null {
  const stretch = stretchOf(friend, today);
  if (stretch === null || today < stretch.dueOn || bubble.kind === "caught_up") return null;
  if (bubble.kind === "nudge" && bubble.nudgeType === "rhythm") return null;
  const on = bubble.kind === "promise" && bubble.day !== null && bubble.day > today ? bubble.day : today;
  const next = stretchOf(renew(friend, on, "catch_up", today).friend, on);
  return next === null ? null : { nextDueOn: next.dueOn };
}
