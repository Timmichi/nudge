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

// A promise to yourself is a flat 10, whatever it counts as (Q39).
export const STARS_FOR_YOURSELF = 10;

export const starsFor = (countsAs: CountsAs, forYourself = false): number =>
  forYourself ? STARS_FOR_YOURSELF : starsByKind[countsAs];

// A row's stars: the kind's, and the Kept your word bonus.
export interface Stars {
  kind: number;
  keptYourWord: number;
}

// At most 800 a week, Monday to Sunday in your days (Monday 3 AM to Monday 3 AM), and 30 a day from promises to
// yourself.
export const WEEK_LIMIT = 800;
export const YOURSELF_A_DAY = 30;

// The Monday a day's week starts on. Day 0 (1970-01-01) was a Thursday, three days after a Monday.
export const weekOf = (day: string): string => addDays(day, -((dayNumber(day) + 3) % 7));

// Why a done thing added no stars, for the done pill's second line: that friend's stars were already earned today,
// the 30 from promises to yourself were (or the same words were already paid), or the week's 800 were.
export type NoneBecause = "friend_today" | "yourself_today" | "week_full";

// What was earned before, as the limits need it. A friend's row reads only friendToday and weekSoFar; a promise to
// yourself only the other three.
export interface Earlier {
  // The biggest worth of any one bubble already done for this friend today (its kind and bonus together).
  friendToday: number;
  // What promises to yourself have paid today.
  yourselfToday: number;
  // A promise to yourself with the same words was already done today: the words pay once.
  sameWordsToday: boolean;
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
// taken off its kind's stars first (text Sam, then meet up: +70). The 30 a day for yourself and the week's 800 pay
// what's left, the kind's stars first (after 10 and 15 for yourself, one with Kept your word pays 5 of its 15).
export function award(worth: Stars, forYourself: boolean, earlier: Earlier): Award {
  let day: Stars;
  if (forYourself) {
    const room = earlier.sameWordsToday ? 0 : Math.max(0, YOURSELF_A_DAY - earlier.yourselfToday);
    const kind = Math.min(worth.kind, room);
    day = { kind, keptYourWord: Math.min(worth.keptYourWord, room - kind) };
  } else {
    const taken = earlier.friendToday;
    day = { kind: Math.max(0, worth.kind - taken), keptYourWord: Math.max(0, worth.keptYourWord - Math.max(0, taken - worth.kind)) };
  }
  const weekLeft = Math.max(0, WEEK_LIMIT - earlier.weekSoFar);
  const kind = Math.min(day.kind, weekLeft);
  const paid = { kind, keptYourWord: Math.min(day.keptYourWord, weekLeft - kind) };
  const total = paid.kind + paid.keptYourWord;
  let noneBecause: NoneBecause | null = null;
  if (total === 0) noneBecause = day.kind + day.keptYourWord > 0 ? "week_full" : forYourself ? "yourself_today" : "friend_today";
  return { paid, noneBecause, weekFull: total > 0 && earlier.weekSoFar + total >= WEEK_LIMIT };
}

// One of your done rows in the ledger (a "part"): who it was for (null: a promise to yourself), the day it counts on,
// what it was worth before any limit, what it paid, and for a promise to yourself its words as sameWords gives them
// (null when unknown: its bubble was wiped).
export interface Part {
  friendId: string | null;
  day: string;
  worth: Stars;
  paid: Stars;
  words: string | null;
}

const sum = (s: Stars): number => s.kind + s.keptYourWord;

// What `parts` (done before, in done order) earned that counts for a row for `friendId` on `day`.
export function earlierFor(friendId: string | null, day: string, words: string | null, parts: Part[]): Earlier {
  const week = weekOf(day);
  const sameDay = parts.filter((p) => p.day === day);
  const yours = sameDay.filter((p) => p.friendId === null);
  return {
    friendToday: Math.max(0, ...sameDay.filter((p) => p.friendId === friendId).map((p) => sum(p.worth))),
    yourselfToday: yours.reduce((total, p) => total + sum(p.paid), 0),
    sameWordsToday: words !== null && yours.some((p) => p.words === words),
    weekSoFar: parts.filter((p) => weekOf(p.day) === week).reduce((total, p) => total + sum(p.paid), 0),
  };
}

// After Undo takes out parts[undone], the parts done after it are worked out again, in done order, from what's left;
// those before it stand as they are (stars earned before the limits started stay as earned), and so does any later
// part that `stays` (one that can't be written again, as a wiped bubble's). What one holds is set aside from the 30 and
// the 800 for every part worked out again, before it or after; but it came later, so it doesn't make an earlier part a
// second thing for its friend or a repeat of its words. Each later part's worth is kept: only what it pays changes.
export function repay<T extends Part>(parts: T[], undone: number, stays?: (part: T) => boolean): T[] {
  const kept = parts.slice(0, undone);
  const later = parts.slice(undone + 1);
  later.forEach((part, i) => {
    if (stays?.(part) === true) {
      kept.push(part);
      return;
    }
    const earlier = earlierFor(part.friendId, part.day, part.words, kept);
    const held = earlierFor(part.friendId, part.day, null, later.slice(i + 1).filter((p) => stays?.(p) === true));
    const { paid } = award(part.worth, part.friendId === null, {
      ...earlier,
      yourselfToday: earlier.yourselfToday + held.yourselfToday,
      weekSoFar: earlier.weekSoFar + held.weekSoFar,
    });
    kept.push({ ...part, paid });
  });
  return kept;
}
