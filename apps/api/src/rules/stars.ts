// Stars (spec F7; specs/008-stars-streak "The rules"). Pure: plain values in, plain values out, no database and no
// clock. Days are your local dates (YYYY-MM-DD). The Kept your word bonus is src/rules/promises.ts.
import { addDays, dayNumber } from "./today.js";

export const countsAsKinds = ["text", "call", "think_of_them", "play", "give", "help", "meet_up"] as const;
export type CountsAs = (typeof countsAsKinds)[number];

// Doubled on 2026-12-07, so the Kept your word bonus (half) is always whole.
const starsByKind: Record<CountsAs, number> = {
  text: 10,
  call: 40,
  think_of_them: 20,
  play: 40,
  give: 40,
  help: 80,
  meet_up: 80,
};

export const starsFor = (countsAs: CountsAs): number => starsByKind[countsAs];

// A row's stars: the kind's, and the Kept your word bonus.
export interface Stars {
  kind: number;
  keptYourWord: number;
}

// At most 800 a week, Monday to Sunday in your days (Monday 3 AM to Monday 3 AM).
export const WEEK_LIMIT = 800;

// The Monday a day's week starts on. Day 0 (1970-01-01) was a Thursday, three days after a Monday.
export const weekOf = (day: string): string => addDays(day, -((dayNumber(day) + 3) % 7));

// Why a done thing added no stars, for the done pill's second line: that friend's stars were already earned today,
// or the week's 800 were.
export type NoneBecause = "friend_today" | "week_full";

// What was earned before, as the limits need it.
export interface Earlier {
  // The biggest worth of any one bubble already done for this friend today (its kind and bonus together).
  friendToday: number;
  // What this week has paid so far.
  weekSoFar: number;
}

export interface Award {
  paid: Stars;
  // Set only when nothing was paid.
  noneBecause: NoneBecause | null;
  // This is the one that reached the week's 800.
  weekFull: boolean;
}

// What a done row pays. A friend's day counts only its biggest thing: a second, bigger thing pays the difference,
// taken off its kind's stars first (text Sam, then meet up: +70). The week's 800 pays what's left, the kind's stars
// first.
export function award(worth: Stars, earlier: Earlier): Award {
  const taken = earlier.friendToday;
  const day = { kind: Math.max(0, worth.kind - taken), keptYourWord: Math.max(0, worth.keptYourWord - Math.max(0, taken - worth.kind)) };
  const weekLeft = Math.max(0, WEEK_LIMIT - earlier.weekSoFar);
  const kind = Math.min(day.kind, weekLeft);
  const paid = { kind, keptYourWord: Math.min(day.keptYourWord, weekLeft - kind) };
  const total = paid.kind + paid.keptYourWord;
  let noneBecause: NoneBecause | null = null;
  if (total === 0) noneBecause = day.kind + day.keptYourWord > 0 ? "week_full" : "friend_today";
  return { paid, noneBecause, weekFull: total > 0 && earlier.weekSoFar + total >= WEEK_LIMIT };
}

// One of your done rows in the ledger (a "part"): who it was for (null: stars from before the ledger, or a promise to
// yourself from before every promise was for a friend; both still count toward the week), the day it counts on, what
// it was worth before any limit, and what it paid.
export interface Part {
  friendId: string | null;
  day: string;
  worth: Stars;
  paid: Stars;
}

const sum = (s: Stars): number => s.kind + s.keptYourWord;

// What `parts` (done before, in done order) earned that counts for a row for `friendId` on `day`.
export function earlierFor(friendId: string | null, day: string, parts: Part[]): Earlier {
  const week = weekOf(day);
  return {
    friendToday: Math.max(0, ...parts.filter((p) => p.day === day && p.friendId === friendId).map((p) => sum(p.worth))),
    weekSoFar: parts.filter((p) => weekOf(p.day) === week).reduce((total, p) => total + sum(p.paid), 0),
  };
}

// After Undo takes out parts[undone], the parts done after it are worked out again, in done order, from what's left;
// those before it stand as they are (stars earned before the limits started stay as earned), and so does any later
// part that `stays` (one that can't be written again, as a wiped bubble's). What one holds is set aside from the
// 800 for every part worked out again, before it or after; but it came later, so it doesn't make an earlier part a
// second thing for its friend. Each later part's worth is kept: only what it pays changes.
export function repay<T extends Part>(parts: T[], undone: number, stays?: (part: T) => boolean): T[] {
  const kept = parts.slice(0, undone);
  const later = parts.slice(undone + 1);
  later.forEach((part, i) => {
    if (stays?.(part) === true) {
      kept.push(part);
      return;
    }
    const earlier = earlierFor(part.friendId, part.day, kept);
    const held = earlierFor(part.friendId, part.day, later.slice(i + 1).filter((p) => stays?.(p) === true));
    const { paid } = award(part.worth, { ...earlier, weekSoFar: earlier.weekSoFar + held.weekSoFar });
    kept.push({ ...part, paid });
  });
  return kept;
}
