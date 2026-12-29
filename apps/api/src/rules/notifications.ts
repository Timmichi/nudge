// Nudge's own notifications (specs/012-reminders, spec 9): when each is due and what it says. Plain values: no database
// and no clock. The words follow docs/copy.md: what happened and what to do, a title of a few words.
import { pingNudgeDay, type Ping } from "./reminders.js";
import { joined, shortened } from "./sentences.js";
import { addDays } from "./today.js";

// The evening review goes quiet 3 days after the app last opened, until the next open (spec 9).
export const QUIET_AFTER_HOURS = 72;

// Within the hour after `at` (HH:MM) on your clock, `time` (HH:MM) included, across midnight too. A run missed at
// 8:00 is caught up by 8:01's, and none after 9:00.
export function inTheHourAfter(at: string, time: string): boolean {
  const minutes = (clock: string) => {
    const [hours = 0, mins = 0] = clock.split(":").map(Number);
    return hours * 60 + mins;
  };
  return (minutes(time) - minutes(at) + 24 * 60) % (24 * 60) < 60;
}

// The Nudge day a notification set for `at` belongs to, when `now` (your clock) is in the hour after it; else null.
// From the moment it was due, not from now: a review at 2:30 AM is still Monday's at 3:10 AM, after the day changed,
// so it isn't sent again for Tuesday (from /code-review).
export function dueDay(at: string, now: Ping): string | null {
  if (!inTheHourAfter(at, now.time)) return null;
  const dueOn = now.time >= at ? now.day : addDays(now.day, -1);
  return pingNudgeDay({ day: dueOn, time: at });
}

// What a notification names: each promise's one-line line ("Basketball with Sam"; docs/copy.md, "Names in sentences"),
// or friends' names.
export type Lines = [string, ...string[]];

export interface OwnNote {
  title: string;
  body: string;
  open: "today" | "tomorrow";
}

// "Leo is due", "Leo & Mom are due": a title's one line of names; the bodies name everyone.
const areDue = (names: Lines): string => `${shortened(names)} ${names.length === 1 ? "is" : "are"} due`;

// "Basketball with Sam, 2 more plans": the count says what it counts, not people (docs/copy.md).
const plans = ([first, ...more]: Lines): Lines =>
  more.length === 0 ? [first] : [first, `${String(more.length)} more ${more.length === 1 ? "plan" : "plans"}`];

// "Tomorrow: Basketball with Sam, and Leo is due": the promises, then who is due.
function promisesFirst(start: string, promises: Lines, due: Lines | null): string {
  const listed = [...plans(promises), ...(due === null ? [] : [areDue(due)])];
  const last = listed.pop() ?? "";
  return `${start}: ${listed.length === 0 ? last : `${listed.join(", ")}, and ${last}`}`;
}

// Any catch-up is enough, so it never names only a call or a text (Tim, 2026-12-29).
const anythingCounts = (names: string[]): string => `Anything you do for ${joined(names)} counts.`;

// The evening before: tomorrow's promises, while moving or calling one off still won't count against you, and who is
// due tomorrow. null with neither. With only people due it opens Today: a later day shows its promises alone.
export function reviewNote(promises: Lines | null, due: Lines | null): OwnNote | null {
  if (promises === null) {
    return due === null ? null : { title: `${areDue(due)} tomorrow`, body: anythingCounts(due), open: "today" };
  }
  return {
    title: promisesFirst("Tomorrow", promises, due),
    body: "Moving or calling off a promise tonight won't count against you.",
    open: "tomorrow",
  };
}

// 6 PM: today's promises still open with no reminder today, and friends due today you haven't caught up with. null with
// neither.
export function dueTodayNote(promises: Lines | null, due: Lines | null): OwnNote | null {
  if (promises === null) {
    return due === null ? null : { title: `${areDue(due)} today`, body: anythingCounts(due), open: "today" };
  }
  return {
    title: promisesFirst("Promised for today", promises, due),
    body: `If you've done ${promises.length === 1 ? "it" : "one"}, tap Did it in Nudge.`,
    open: "today",
  };
}

// The flame's two come at set times, with one switch in Settings, and after 3 days without an open too: those are the
// days it goes out.
export const LAST_DAY_AT = "18:00";
export const SAVE_AT = "10:00";

// Who the flame waits for, by name: friends a catch-up is enough for, and those with a missed promise, which needs keeping
// (specs/008-stars-streak, "Coming back").
export interface WaitingFor {
  catchUp: string[];
  promised: string[];
}

const whatToDo = ({ catchUp, promised }: WaitingFor): string => {
  const promise = `o what you promised ${joined(promised)}`;
  if (catchUp.length === 0) return `D${promise}`;
  return `Catch up with ${joined(catchUp)}${promised.length === 0 ? "" : ` and d${promise}`}`;
};

// Several each need something, which "Anything you do for Leo & Mom counts" doesn't say.
const whatSaves = (names: string[]): string =>
  names.length === 1 ? anythingCounts(names) : `Do something for ${joined(names)}. Anything counts.`;

// On the second day they're late: tomorrow is the third, when the flame goes out.
export const lastDayNote = (late: WaitingFor, days: number): OwnNote => ({
  title: `Today is the last day to save your ${String(days)}-day flame`,
  body: late.promised.length === 0 ? whatSaves(late.catchUp) : `${whatToDo(late)} to save it.`,
  open: "today",
});

// On the third day, while this month's save is unused.
export const saveNote = (late: WaitingFor, days: number): OwnNote => ({
  title: "Your flame is going out",
  body: `${whatToDo(late)} today and it stays at ${String(days)}.`,
  open: "today",
});
