// The cards in Nudge's answer (specs/010-nudge-agent, "The AI calls"), checked before the app sees them: every length
// limit, dates the server checks (a promise's day is today or later; a reminder pings in the future), and names
// matched to your friends. A name that isn't one of yours, or is two of them, comes back in unknownNames, so the card
// asks "Who is Lily?". Any card that fails throws the whole answer away.
import { z } from "zod";
import { allToCome, type Ping } from "../../rules/reminders.js";
import type { CountsAs } from "../../rules/stars.js";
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

// Your friends' ids for these names, and the names that aren't exactly one of your friends.
function matched(names: string[], friends: Context["friends"]): { ids: string[]; unknown: string[] } {
  const ids: string[] = [];
  const unknown: string[] = [];
  for (const name of names) {
    const same = friends.filter((f) => f.shortName.trim().toLowerCase() === name.trim().toLowerCase());
    if (same.length === 1 && same[0] !== undefined) {
      if (!ids.includes(same[0].id)) ids.push(same[0].id);
    } else unknown.push(name.trim());
  }
  return { ids, unknown };
}

const pingsFit = (pings: PingForm[], context: Context, now: Date): pings is Ping[] =>
  pings.every((p) => isDate(p.day) && isTime(p.time)) && allToCome(context.timeZone, pings, now);

function checkedCard(card: CardForm, context: Context, put: (text: string) => string, now: Date): Card | null {
  if (card.kind === "note") {
    const line = put(card.line);
    if (length(line) < 1 || length(line) > NOTE_LINE_MAX) return null;
    const { ids, unknown } = matched(card.friend === null ? [] : [card.friend], context.friends);
    return { kind: "note", line, friendId: ids[0] ?? null, unknownNames: unknown };
  }
  const what = put(card.what);
  const details = put(card.details);
  if (length(details) > DETAILS_MAX || card.pings.length > PINGS_MAX || !pingsFit(card.pings, context, now)) return null;
  if (card.kind === "promise") {
    const needed = new Set(card.needed);
    // A promise's What is a bubble's title, 40 at most, as when you type a promise (Tim, 2026-12-16).
    if (needed.has("what") ? length(what) > TITLE_MAX : !titleFits(what)) return null;
    if (card.day === null ? !needed.has("day") : !isDate(card.day) || card.day < context.today) return null;
    if ((card.time !== null && !isTime(card.time)) || card.friends.length > FRIENDS_MAX) return null;
    const { friends, ...rest } = card;
    const { ids, unknown } = matched(friends, context.friends);
    return { ...rest, what, details, friendIds: ids, unknownNames: unknown };
  }
  if (length(what) > REMINDER_WHAT_MAX || (length(what) < 1 && !card.needed.includes("what"))) return null;
  if (card.happensOn !== null && (!isDate(card.happensOn) || card.happensOn < context.today)) return null;
  // A reminder with WHEN IT HAPPENS pings at least once (POST /v1/reminders, no_ping), unless the card asks for one.
  if (card.happensOn !== null && card.pings.length === 0 && !card.needed.includes("pings")) return null;
  const { friend, ...rest } = card;
  const { ids, unknown } = matched(friend === null ? [] : [friend], context.friends);
  return { ...rest, what, details, friendId: ids[0] ?? null, unknownNames: unknown };
}

// Every card checked, 1 to 5 of them; null when any fails.
export function checkedCards(cards: CardForm[], context: Context, put: (text: string) => string, now: Date): Card[] | null {
  if (cards.length < 1 || cards.length > CARDS_MAX) return null;
  const checked = cards.map((card) => checkedCard(card, context, put, now));
  return checked.every((card) => card !== null) ? (checked) : null;
}
