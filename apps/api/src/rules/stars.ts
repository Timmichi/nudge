// Stars (specs/008-stars-streak "Stars"). Pure: plain values in, plain values out, no database and no
// clock. Days are your local dates (YYYY-MM-DD). The Kept your word bonus is src/rules/promises.ts.
import { addDays, dayNumber } from "./today.js";

// The kinds Nudge suggests by itself. Pray for them is only ever picked by you: most people have it off.
export const suggestedKinds = ["text", "call", "think_of_them", "play", "give", "help", "meet_up"] as const;
export type SuggestedKind = (typeof suggestedKinds)[number];
export const countsAsKinds = [...suggestedKinds, "pray_for_them"] as const;
export type CountsAs = (typeof countsAsKinds)[number];

// The kinds you can turn off in Settings (specs/022-ways-to-catch-up): all but Text, Call and Meet up.
export const hideableKinds = ["play", "give", "help", "think_of_them", "pray_for_them"] as const;
export type HideableKind = (typeof hideableKinds)[number];

const starsByKind: Record<CountsAs, number> = {
  text: 10,
  think_of_them: 10,
  pray_for_them: 10,
  call: 20,
  play: 20,
  give: 40,
  help: 40,
  meet_up: 40,
};

export const starsFor = (countsAs: CountsAs): number => starsByKind[countsAs];

// A row's stars: the kind's, and the Kept your word bonus.
export interface Stars {
  kind: number;
  keptYourWord: number;
}

// At most 400 a week, Monday to Sunday in your days (Monday 3 AM to Monday 3 AM).
export const WEEK_LIMIT = 400;

// Once per account, for the first friend you add. No day and no friend, so it counts toward no limit.
export const FIRST_FRIEND_STARS = 100;

// The Monday a day's week starts on. Day 0 (1970-01-01) was a Thursday, three days after a Monday.
export const weekOf = (day: string): string => addDays(day, -((dayNumber(day) + 3) % 7));

// Why a done thing added no stars, for the done pill's second line: that friend's stars were already earned today,
// or the week's 400 were.
export type NoneBecause = "friend_today" | "week_full";

// What was earned before, as the limits need it.
export interface Earlier {
  // The kind's stars of the biggest thing already done for this friend today.
  friendToday: number;
  // One of today's things for this friend was a promise that earns Kept your word.
  keptToday: boolean;
  // What this week has paid so far.
  weekSoFar: number;
}

export interface Award {
  paid: Stars;
  // Set only when nothing was paid.
  noneBecause: NoneBecause | null;
  // This is the one that reached the week's 400.
  weekFull: boolean;
}

// What a done row pays. A friend's day counts only its biggest thing: a second, bigger thing pays the difference (text
// Sam, then meet up: +30). Kept your word pays once a day per friend, whichever thing earned it, so a friend's day is
// never more than its biggest thing plus 10. The week's 400 pays what's left, the kind's stars first.
export function award(worth: Stars, earlier: Earlier): Award {
  const day = { kind: Math.max(0, worth.kind - earlier.friendToday), keptYourWord: earlier.keptToday ? 0 : worth.keptYourWord };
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
  const theirs = parts.filter((p) => p.day === day && p.friendId === friendId);
  return {
    friendToday: Math.max(0, ...theirs.map((p) => p.worth.kind)),
    keptToday: theirs.some((p) => p.worth.keptYourWord > 0),
    weekSoFar: parts.filter((p) => weekOf(p.day) === week).reduce((total, p) => total + sum(p.paid), 0),
  };
}

// After Undo takes out parts[undone], the parts done after it are worked out again, in done order, from what's left;
// those before it stand as they are (stars earned before the limits started stay as earned), and so does any later
// part that `stays` (one that can't be written again, as a wiped bubble's). What one holds is set aside from the
// 400 for every part worked out again, before it or after; but it came later, so it doesn't make an earlier part a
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
    // Taking something out only makes room, so it pays less only when it was paid under the older limits (800 a week
    // until 0045): then it stays as earned.
    kept.push(sum(paid) < sum(part.paid) ? part : { ...part, paid });
  });
  return kept;
}
