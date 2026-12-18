// The cards in Nudge's answer (specs/010-nudge-agent, "The AI calls"), checked before the app sees them: every length
// limit, dates the server checks (a promise's day is today or later; a reminder pings in the future), and names
// matched to your friends (rules/friend-names.ts). A name that isn't one of yours, or could be two of them, comes back
// in unknownNames, so the card asks "Who is Lily?". Any card that fails throws the whole answer away.
import { z } from "zod";
import { allToCome, type Ping } from "../../rules/reminders.js";
import type { CountsAs } from "../../rules/stars.js";
import { friendFor, spelledAs } from "../../rules/friend-names.js";
import { TITLE_MAX, titleFits } from "../../rules/title.js";

interface PingForm {
  day: string;
  time: string;
}
// A card as Nudge wrote it, names and all.
export type CardForm =
  | {
      kind: "promise";
      what: string;
      details: string;
      day: string | null;
      time: string | null;
      friends: string[];
      countsAs: CountsAs;
      pings: PingForm[];
      needed: ("what" | "day" | "friends")[];
    }
  | {
      kind: "reminder";
      what: string;
      details: string;
      friend: string | null;
      happensOn: string | null;
      pings: PingForm[];
      needed: ("what" | "pings")[];
    }
  | { kind: "note"; line: string; friend: string | null };

// A card as the app gets it: friends by id.
export type Card =
  | (Omit<Extract<CardForm, { kind: "promise" }>, "friends"> & { friendIds: string[]; unknownNames: string[] })
  | (Omit<Extract<CardForm, { kind: "reminder" }>, "friend"> & { friendId: string | null; unknownNames: string[] })
  | { kind: "note"; line: string; friendId: string | null; unknownNames: string[] };

export interface Idea {
  text: string;
  details: string;
  countsAs: CountsAs;
}

const CARDS_MAX = 5;
const REMINDER_WHAT_MAX = 140;
const DETAILS_MAX = 500;
const NOTE_LINE_MAX = 280;
// As the save routes take them: POST /v1/bubbles (5 friends) and POST /v1/reminders (20 pings).
const FRIENDS_MAX = 5;
const PINGS_MAX = 20;

const length = (text: string): number => Array.from(text).length;
const isDate = (day: string): boolean => z.iso.date().safeParse(day).success;
const isTime = (time: string): boolean => /^([01]\d|2[0-3]):[0-5]\d$/.test(time);

interface Context {
  friends: { id: string; shortName: string }[];
  today: string;
  timeZone: string;
}

// Your friends' ids for these names (friendFor: the same name, or one small slip from it), the names that are none
// of your friends or could be two, and the card's words with each slip spelled as your friend's name. A blank name
// is no one.
function matched(names: string[], friends: Context["friends"]) {
  const ids: string[] = [];
  const unknown: string[] = [];
  const spell: ((text: string) => string)[] = [];
  for (const name of names.map((n) => n.trim()).filter((n) => n !== "")) {
    const friend = friendFor(name, friends);
    if (friend === null) unknown.push(name);
    else {
      if (!ids.includes(friend.id)) ids.push(friend.id);
      spell.push((text) => spelledAs(text, name, friend));
    }
  }
  // Up to max letters: a longer saved name ("Pri" to "Priya") never pushes a card over its limit; the model's own
  // spelling stays instead (from /code-review).
  const spelled = (text: string, max: number): string => {
    const swapped = spell.reduce((words, swap) => swap(words), text);
    return length(swapped) <= max ? swapped : text;
  };
  return { ids, unknown, spelled };
}

// The card as Nudge wrote it, without the names it was given: the app gets friends by id.
function withoutNames<T extends { friends?: string[]; friend?: string | null }>(card: T): Omit<T, "friends" | "friend"> {
  const rest: Partial<T> = { ...card };
  delete rest.friends;
  delete rest.friend;
  return rest as Omit<T, "friends" | "friend">;
}

const pingsRead = (pings: PingForm[]): pings is Ping[] => pings.every((p) => isDate(p.day) && isTime(p.time));

function checkedCard(card: CardForm, context: Context, put: (text: string) => string, now: Date): Card | null {
  if (card.kind === "note") {
    const { ids, unknown, spelled } = matched(card.friend === null ? [] : [card.friend], context.friends);
    // Spelled before put: a name in an email address you wrote ("june@x.com") stays as you wrote it, and the log's
    // masking still finds it (from /code-review).
    const line = put(spelled(card.line, NOTE_LINE_MAX));
    if (length(line) < 1 || length(line) > NOTE_LINE_MAX) return null;
    return { kind: "note", line, friendId: ids[0] ?? null, unknownNames: unknown };
  }
  const { ids, unknown, spelled } = matched(card.kind === "promise" ? card.friends : card.friend === null ? [] : [card.friend], context.friends);
  const what = put(spelled(card.what, card.kind === "promise" ? TITLE_MAX : REMINDER_WHAT_MAX));
  const details = put(spelled(card.details, DETAILS_MAX));
  if (length(details) > DETAILS_MAX || card.pings.length > PINGS_MAX || !pingsRead(card.pings)) return null;
  // A ping already past ("Remind me Friday" on Friday afternoon is 09:00 today; a week before news that's 3 days off)
  // is left off, and a reminder left with none asks when, instead of the whole answer being thrown away (from
  // /code-review). Only pings to come reach the app, so the save never refuses one.
  const pings = card.pings.filter((p) => allToCome(context.timeZone, [p], now));
  if (card.kind === "promise") {
    const needed = new Set(card.needed);
    // A promise's What is a bubble's title, 40 at most, as when you type a promise (Tim, 2026-12-16).
    if (needed.has("what") ? length(what) > TITLE_MAX : !titleFits(what)) return null;
    if (card.day === null ? !needed.has("day") : !isDate(card.day) || card.day < context.today) return null;
    if ((card.time !== null && !isTime(card.time)) || card.friends.length > FRIENDS_MAX) return null;
    return { ...withoutNames(card), what, details, pings, friendIds: ids, unknownNames: unknown };
  }
  if (length(what) > REMINDER_WHAT_MAX || (length(what) < 1 && !card.needed.includes("what"))) return null;
  if (card.happensOn !== null && !isDate(card.happensOn)) return null;
  // A day already past ("in December" read as Dec 1 on Dec 17) is dropped: the reminder keeps its pings to come.
  const happensOn = card.happensOn !== null && card.happensOn >= context.today ? card.happensOn : null;
  const needed = pings.length === 0 && card.pings.length > 0 && !card.needed.includes("pings") ? [...card.needed, "pings" as const] : card.needed;
  // A reminder with WHEN IT HAPPENS pings at least once (POST /v1/reminders, no_ping), unless the card asks for one.
  if (happensOn !== null && pings.length === 0 && !needed.includes("pings")) return null;
  return { ...withoutNames(card), what, details, happensOn, pings, needed, friendId: ids[0] ?? null, unknownNames: unknown };
}

// Every card checked, 1 to 5 of them; null when any fails.
export function checkedCards(cards: CardForm[], context: Context, put: (text: string) => string, now: Date): Card[] | null {
  if (cards.length < 1 || cards.length > CARDS_MAX) return null;
  const checked = cards.map((card) => checkedCard(card, context, put, now));
  return checked.every((card) => card !== null) ? (checked) : null;
}
