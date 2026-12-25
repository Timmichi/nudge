// The words on a bubble (spec F3; F5 for the rhythm nudge's label and line; specs/004-today question D), made on the
// server in your time zone, like the Friends list's status line. Pure: no database and no clock.
import { isTonight } from "./day.js";
import { nextBirthday, type Birthday } from "./nudges.js";
import { covers } from "./rhythm.js";
import { dayNumber, type BoardBubble } from "./today.js";

// Your date and hour where you are now.
export interface Now {
  date: string;
  hour: number;
}

// A local date in words: { weekday: "short" } is "Fri", { month: "long" } is "January".
export const onDay = (date: string, options: Intl.DateTimeFormatOptions): string =>
  new Intl.DateTimeFormat("en-US", { ...options, timeZone: "UTC" }).format(new Date(`${date}T00:00:00Z`));

// "Sun, May 16".
export const dateOf = (date: string): string => onDay(date, { weekday: "short", month: "short", day: "numeric" });

// "today", "Fri" within the next 6 days, "Dec 16" otherwise, so "Fri" never means a week from now.
export function dayWord(date: string, today: string): string {
  const ahead = dayNumber(date) - dayNumber(today);
  if (ahead === 0) return "today";
  if (ahead > 0 && ahead < 7) return onDay(date, { weekday: "short" });
  return onDay(date, { month: "short", day: "numeric" });
}

// "18:00" → "6 PM", "18:30" → "6:30 PM".
export function clockWord(time: string): string {
  const [hours = 0, minutes = 0] = time.split(":").map(Number);
  const hour12 = hours % 12 === 0 ? 12 : hours % 12;
  const suffix = hours < 12 ? "AM" : "PM";
  const clock = minutes === 0 ? String(hour12) : `${String(hour12)}:${String(minutes).padStart(2, "0")}`;
  return `${clock} ${suffix}`;
}

export interface Words {
  // The small line on top: "Promise · 6 PM", "Rhythm · due Fri".
  label: string;
  // The line under the title, or null: "This, or any catch-up by Fri".
  line: string | null;
}

// The words on a bubble, as of your date and hour now.
export function wordsOf(bubble: BoardBubble, now: Now): Words {
  if (bubble.kind === "caught_up") return { label: "We caught up", line: null };
  if (bubble.kind === "promise") {
    return { label: bubble.time === null ? "Promise" : `Promise · ${clockWord(bubble.time)}`, line: null };
  }
  if (bubble.nudgeType === "birthday") {
    return { label: bubble.day === null ? "Birthday" : `Birthday · ${dayWord(bubble.day, now.date)}`, line: null };
  }
  if (bubble.nudgeType === "rhythm") {
    const due = bubble.dueOn ?? bubble.day;
    if (due === null) return { label: "Rhythm", line: null };
    // Spec F5: the label shows the due day; the line says any catch-up by then keeps it.
    if (due < now.date) {
      // "Rhythm 9 days overdue", as everywhere on screen (spec section 3).
      const late = dayNumber(now.date) - dayNumber(due);
      return { label: `Rhythm · ${String(late)} ${late === 1 ? "day" : "days"} overdue`, line: "This, or any catch-up" };
    }
    if (due === now.date) {
      const label = isTonight(now) ? "Rhythm · due tonight" : "Rhythm · due today";
      return { label, line: "This, or any catch-up today" };
    }
    const when = dayWord(due, now.date);
    return { label: `Rhythm · due ${when}`, line: `This, or any catch-up by ${when}` };
  }
  // A just-in-time nudge with no day of its own is for today only (frame "NUDGE · NOAH · TODAY ONLY").
  return { label: bubble.day === null ? "Nudge · today only" : `Nudge · ${dayWord(bubble.day, now.date)}`, line: null };
}

// A birthday nudge's words (specs/006-nudges "Birthday", decided 2026-12-12; each fact said once): the label names the
// birthday's date the week before ("Birthday · Dec 19": a weekday would read as today, being the same one), and
// "Birthday · today" on the day, which older builds show and newer ones hide; the line is "Turns 30" with a year, else
// none. birthdayToday marks the birthday's own nudge on the day itself, drawn with the rainbow look; left open into
// the next day it reads as the week-before one does.
export function birthdayWords(
  birthday: Birthday,
  day: string,
  today: string,
): { label: string; line: string | null; birthdayToday: boolean } {
  const on = nextBirthday(birthday, day);
  const label = on === today ? "Birthday · today" : `Birthday · ${onDay(on, { month: "short", day: "numeric" })}`;
  const line = birthday.year === null ? null : `Turns ${String(Number(on.slice(0, 4)) - birthday.year)}`;
  return { label, line, birthdayToday: on === day && on === today };
}

// A change you made today to a promise with a friend: moved (from oldDay to day) or called off (on day).
export interface PromiseChange {
  kind: "moved" | "cancelled";
  text: string;
  day: string;
  oldDay: string | null;
  // The first names of the friends on it, kept as written at the start of its title.
  names: string[];
}

// "Back: dinner moved to Sat" (nudge-rebuild-spec F5): the one-time line on a rhythm nudge due on `dueOn` that's back
// on Today because a promise with them stopped covering it today. `changes` are today's, newest first: the newest
// that took the cover away gives the words. null when none did.
export function backLine(due: { start: string; dueOn: string }, today: string, changes: PromiseChange[]): string | null {
  const ended = changes.find((c) =>
    c.kind === "moved" ? c.oldDay !== null && covers(due, c.oldDay, today) && !covers(due, c.day, today) : covers(due, c.day, today),
  );
  if (ended === undefined) return null;
  // "Dinner" reads "dinner" mid-sentence; "BBQ", "iPhone setup" or "Noah's drinks" stay as written.
  const first = ended.text.split(/[\s'’]/)[0] ?? "";
  const lower = /^\p{Lu}\p{Ll}/u.test(ended.text) && !ended.names.includes(first);
  const title = lower ? ended.text.charAt(0).toLowerCase() + ended.text.slice(1) : ended.text;
  return ended.kind === "moved" ? `Back: ${title} moved to ${dayWord(ended.day, today)}` : `Back: ${title} called off`;
}
