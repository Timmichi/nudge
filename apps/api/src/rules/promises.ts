// Promises (specs/005-promises, "The rules"): Kept your word, stars per friend, what can change on its day, calling
// off, deleting, restoring and Undo. Pure: plain values in, plain values out, no database and no clock. Days are your
// local dates (YYYY-MM-DD).
import { starsFor, type CountsAs, type Stars } from "./stars.js";

export type { Stars };

// A promise as the rules need it.
export interface PromiseFacts {
  // The last day keeping it earns the bonus: its day as first set, or an earlier one it's on now. null for a nudge or
  // "We caught up", which never earn it.
  keepBy: string | null;
  // It's on a later day than its first (moved back to it, or before it, it isn't; Tim, 2026-12-16 and 2026-12-27), or it's
  // a make-up (Pick a new day), which always counts as moved.
  moved: boolean;
  // What it counts as now (or when done).
  countsAs: CountsAs;
  // What it counted as when promised (promisedKindAfter): another kind now is no longer what you promised. null with
  // keepBy.
  promisedCountsAs: CountsAs | null;
}

// One of your rows on it: the day that friend was promised, and the day it was done (or "I went anyway").
export interface Row {
  promisedOn: string | null;
  doneOn: string | null;
}

// Each person's answer on a bubble (bubble_members.state).
export const memberStates = ["open", "done", "cancelled", "skipped", "missed", "friend_cancelled", "expired"] as const;
export type MemberState = (typeof memberStates)[number];

// The Kept your word bonus, the same for every kind (specs/008-stars-streak "Stars").
export const BONUS_STARS = 10;

// Promised before its day as first set, not moved past that day, and still the kind promised (Tim, 2026-12-26: a call
// changed to a text on its day loses it, until it's changed back): the bonus is there to earn, or was.
const asPromised = (p: PromiseFacts, row: Row): boolean =>
  p.keepBy !== null && !p.moved && p.countsAs === p.promisedCountsAs && row.promisedOn !== null && row.promisedOn < p.keepBy;

// Kept your word, for one row: as promised, and done by the day to keep it by (Tim, 2026-12-27), on a later day than it was
// promised: one for tomorrow ticked off a minute after making it earns its normal stars only. A friend added on its day
// was promised that day, so their part earns no bonus.
export const keptYourWord = (p: PromiseFacts, row: Row): boolean =>
  asPromised(p, row) &&
  row.doneOn !== null &&
  p.keepBy !== null &&
  row.promisedOn !== null &&
  row.doneOn > row.promisedOn &&
  row.doneOn <= p.keepBy;

// Whether keeping it on the day it's on now would still earn the bonus, for the card and the Day page's line.
export const bonusOnOffer = (p: PromiseFacts, row: Row, day: string | null, today: string): boolean =>
  row.doneOn === null && day !== null && today <= day && keptYourWord(p, { ...row, doneOn: day });

// What one done row earns: its kind's stars, and the bonus.
export const starsOf = (p: PromiseFacts, row: Row): Stars => ({
  kind: starsFor(p.countsAs),
  keptYourWord: keptYourWord(p, row) ? BONUS_STARS : 0,
});

// What a change asks for, as the on-its-day lock needs it.
export interface Change {
  // A new day.
  day?: string;
  // A friend taken off it.
  removesFriend?: boolean;
  addsFriend?: boolean;
}

// On its day (or later) the day is locked and nobody can be taken off; adding a person (only on the day: once it has
// passed they'd be late for a day nobody promised them) and changing the words, details, time, place or kind is fine. Before its day, anything. To change the day on its day: call it off, then Pick a new day.
export const lockedOnItsDay = (day: string, today: string, change: Change): boolean =>
  (today >= day && ((change.day !== undefined && change.day !== day) || change.removesFriend === true)) ||
  (today > day && change.addsFriend === true);

// What it counts as when promised follows every change before its day, and stays put from its day on.
export const promisedKindAfter = (p: { day: string; promisedCountsAs: CountsAs }, newCountsAs: CountsAs, today: string): CountsAs =>
  today < p.day ? newCountsAs : p.promisedCountsAs;

// Calling it off: before its day it's cancelled, at no cost; from its day on it's broken (missed), so the app has to
// say so first (countsAsBroken; a free call-off sent at 2:59 AM that arrives at 3 AM, when its day starts, would otherwise break it).
export const callOffState = (day: string, today: string): "cancelled" | "missed" => (today < day ? "cancelled" : "missed");

// Only an open promise, only before its day, goes to Recently deleted. "on_its_day" also covers a day already passed
// (the promise waits for the check-in, F7).
export function deleteRefusal(day: string, today: string, open: boolean): "not_open" | "on_its_day" | null {
  if (!open) return "not_open";
  return today >= day ? "on_its_day" : null;
}

// Restoring never breaks a promise: an open row whose day has passed comes back called off. Any other answer (done,
// broken, cancelled) stays as it was.
export const restoredState = (state: MemberState, day: string, today: string): MemberState =>
  state === "open" && day < today ? "cancelled" : state;

// Undo works for about 10 s, and only on the latest change to that bubble.
export const UNDO_SECONDS = 10;
export const canUndo = (madeAt: Date, now: Date, latest: boolean): boolean =>
  latest && now.getTime() - madeAt.getTime() <= UNDO_SECONDS * 1000;

// A bubble's one state from your rows on it, for the bubble's own `state`, whatever order the rows come in: open while
// anyone's is open, then done if anyone's is done, then broken before called off before cancelled by the friend.
const stateOrder: MemberState[] = ["open", "done", "missed", "cancelled", "friend_cancelled", "skipped", "expired"];
export const bubbleState = (states: MemberState[]): MemberState =>
  stateOrder.find((state) => states.includes(state)) ?? "open";
