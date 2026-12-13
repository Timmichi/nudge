// A friend's rhythm (nudge-rebuild-spec F5; specs/006-nudges "The rules"): when the clock starts, the due day, the
// day a rhythm nudge starts showing, what a promise covers, Not today, the days a promise from a rhythm nudge may take,
// a rhythm change (5a) and what a catch-up does. Pure: plain values in, no database and no clock. Days are Nudge days
// (YYYY-MM-DD) in your time zone (day.ts).
import { addDays } from "./today.js";

export interface RhythmFriend {
  // Empty is rhythm None: never due.
  rhythmDays: number | null;
  // The due day a "more often" change set (friends.rhythm_due_on).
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

const onBreak = (friend: RhythmFriend, today: string): boolean =>
  friend.breakStartedOn !== null && (friend.breakUntil === null || today < friend.breakUntil);

// The clock starts at the latest of the last catch-up, the day you added them, the end of a break and a "Sam
// cancelled" day. A cancel counts only once in a row: the first after the last catch-up; a second with no catch-up
// between lets the rhythm run out as usual (F4).
export function clockStart(friend: RhythmFriend): string {
  const caughtUp = friend.lastCaughtUpOn;
  const firstCancel = [...friend.cancelledOn].sort().find((day) => caughtUp === null || day > caughtUp) ?? null;
  return latest([friend.addedOn, friend.breakUntil, caughtUp, firstCancel]) ?? friend.addedOn;
}

// How many days before the due day the rhythm nudge shows: a quarter of the rhythm, rounded, at least 1 and at most 7
// (weekly 2, every 2 weeks 4, monthly 7).
export const daysEarly = (rhythmDays: number): number => Math.min(7, Math.max(1, Math.round(rhythmDays / 4)));

// The stretch running today, or null with rhythm None or during a break (no nudges, never due).
export function stretchOf(friend: RhythmFriend, today: string): Stretch | null {
  if (friend.rhythmDays === null || onBreak(friend, today)) return null;
  const start = clockStart(friend);
  // A "more often" change's due day holds until the clock starts again; it's never later than the new rhythm from a
  // later start, so taking the later of the two drops it by itself once a catch-up moves the clock.
  const dueOn = latest([addDays(start, friend.rhythmDays), friend.rhythmDueOn]) ?? start;
  return { start, dueOn, showsFrom: addDays(dueOn, -daysEarly(friend.rhythmDays)) };
}

export const daysOverdue = (stretch: Stretch, today: string): number =>
  today > stretch.dueOn ? (Date.parse(today) - Date.parse(stretch.dueOn)) / 86_400_000 : 0;

// Whether an open promise with them on promiseDay covers the rhythm: it hides the rhythm nudge and renews the rhythm
// when kept. Before the due day, a promise on or before it; once overdue, any (Promise offers today to 7 days
// ahead), until the promise's day has passed.
export const covers = (stretch: Stretch, promiseDay: string, today: string): boolean =>
  promiseDay >= today && (today > stretch.dueOn || promiseDay <= stretch.dueOn);

// Not today: the rhythm nudge's new day (tomorrow), or null on its due day, when it's locked.
export const notToday = (stretch: Stretch, today: string): string | null =>
  today === stretch.dueOn ? null : addDays(today, 1);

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
  // During a break nothing is due: the new rhythm counts from the break's end like any other.
  if (onBreak(friend, today)) return { rhythmDays, rhythmDueOn: null, nextRhythmDays: null };
  const now = stretchOf(friend, today);
  const sooner = addDays(today, rhythmDays);
  return { rhythmDays, rhythmDueOn: now !== null && now.dueOn < sooner ? now.dueOn : sooner, nextRhythmDays: null };
}

// What a catch-up dated `on` does to the open rhythm nudge: close it when it starts a stretch whose nudge shows after
// today (done if it was the one done, else not_needed), re-date it when it moves the clock less (a backdated one),
// or leave it unchanged when it's dated before the clock's start. With the friend as it stands after.
export function catchUp(
  friend: RhythmFriend,
  on: string,
  today: string,
): { friend: RhythmFriend; nudge: "close" | "redate" | "unchanged" } {
  if (on < clockStart(friend)) return { friend, nudge: "unchanged" };
  const after: RhythmFriend = {
    ...friend,
    lastCaughtUpOn: latest([friend.lastCaughtUpOn, on]),
    rhythmDays: friend.nextRhythmDays ?? friend.rhythmDays,
    rhythmDueOn: null,
    nextRhythmDays: null,
  };
  const stretch = stretchOf(after, today);
  return { friend: after, nudge: stretch === null || stretch.showsFrom > today ? "close" : "redate" };
}
