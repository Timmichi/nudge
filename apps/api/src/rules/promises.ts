// Promises (specs/005-promises, "The rules"): Kept your word, stars per friend, what can change on its day, calling
// off, deleting, restoring and Undo. Pure: plain values in, plain values out, no database and no clock. Days are your
// local dates (YYYY-MM-DD).
import { starsFor, type CountsAs, type Stars } from "./stars.js";

export type { Stars };

// A promise as the rules need it.
export interface PromiseFacts {
  // Its day as first set; null for a nudge or "We caught up", which never earn the bonus.
  firstDay: string | null;
  // It's off its first day, or it's a make-up: a move sets moved_at, moving back to its first day clears it (Tim,
  // 2026-12-16), and Pick a new day sets it when it makes the promise, so a make-up always counts as moved.
  moved: boolean;
  // What it counted as when promised, and what it counts as now (or when done).
  promisedCountsAs: CountsAs | null;
  countsAs: CountsAs;
  // A promise to yourself: no friend on it.
  forYourself: boolean;
}

// One of your rows on it: the day that friend was promised, and the day it was done (or "I went anyway").
export interface Row {
  promisedOn: string | null;
  doneOn: string | null;
}

// Each person's answer on a bubble (bubble_members.state).
export const memberStates = ["open", "done", "cancelled", "skipped", "missed", "friend_cancelled", "expired"] as const;
export type MemberState = (typeof memberStates)[number];

// What this row is worth when done: its kind's stars (a flat amount for a promise to yourself).
const kindStars = (p: PromiseFacts): number => starsFor(p.countsAs, p.forYourself);

// The bonus: half the stars of the smaller of the promised kind and what it counts as (promised Meet up, did a Text:
// 10 + 5). The doubled star values make it always whole.
export function bonusStars(p: PromiseFacts): number {
  const promised = p.promisedCountsAs === null ? kindStars(p) : starsFor(p.promisedCountsAs, p.forYourself);
  return Math.min(promised, kindStars(p)) / 2;
}

// Promised before its day as first set and on it (never moved, or moved back): the bonus is there to earn, or was.
const madeAhead = (p: PromiseFacts, row: Row): boolean =>
  p.firstDay !== null && !p.moved && row.promisedOn !== null && row.promisedOn < p.firstDay;

// Kept your word, for one row: made ahead, on its first day (never moved, or moved back), and done on that day. Done
// early it earns its normal stars only (Tim, 2026-12-16). A friend added on its day was promised that day, so their
// part earns no bonus.
export const keptYourWord = (p: PromiseFacts, row: Row): boolean =>
  madeAhead(p, row) && row.doneOn !== null && row.doneOn === p.firstDay;

// Whether keeping it on its day would still earn the bonus, for the card, the move sheet and the early-keep line.
export const bonusOnOffer = (p: PromiseFacts, row: Row, today: string): boolean =>
  madeAhead(p, row) && row.doneOn === null && p.firstDay !== null && today <= p.firstDay;

// What one done row earns. Promises to yourself with the same words on the same day pay once; the keep works that out
// from the rows already paid (`sameWords`).
export const starsOf = (p: PromiseFacts, row: Row): Stars => ({
  kind: kindStars(p),
  keptYourWord: keptYourWord(p, row) ? bonusStars(p) : 0,
});

// The same words, ignoring capitals and extra spaces ("Go  for a Run" is "go for a run").
export const sameWords = (text: string): string => text.trim().replace(/\s+/g, " ").toLowerCase();

// What a change asks for, as the on-its-day lock needs it.
export interface Change {
  // A new day.
  day?: string;
  // A friend taken off it.
  removesFriend?: boolean;
}

// On its day (or later) the day is locked and nobody can be taken off; adding a person and changing the words, details,
// time, place or kind is fine. Before its day, anything. To change the day on its day: call it off, then Pick a new day.
export const lockedOnItsDay = (day: string, today: string, change: Change): boolean =>
  today >= day && ((change.day !== undefined && change.day !== day) || change.removesFriend === true);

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
