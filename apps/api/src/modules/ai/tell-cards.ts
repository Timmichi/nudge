// The cards in Nudge's answer (specs/010-nudge-agent, "The AI calls"), checked before the app sees them: every length
// limit, days from the user's own words (rules/day-words.ts; a promise's day is today or later, a reminder pings in
// the future, a ping with no time gets the hand-made card's default), and names
// matched to your friends (rules/friend-names.ts). A name that isn't one of yours, or could be two of them, comes back
// in unknownNames, so the card asks "Who is Lily?". Words over a limit are cut to whole words (fitted). Any card the
// app couldn't save throws the whole answer away.
import { dayFor, pingBefore, pingDayFor } from "../../rules/day-words.js";
import { allToCome, defaultReminderPings, type Ping } from "../../rules/reminders.js";
import type { CountsAs } from "../../rules/stars.js";
import { friendFor, namedIn, spelledAs } from "../../rules/friend-names.js";
import { titleFits } from "../../rules/title.js";

// A day is the user's words for it ("next Friday", "the day before") or a date; a ping's time may be left out.
interface PingForm {
  day: string;
  time: string | null;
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
  | (Omit<Extract<CardForm, { kind: "promise" }>, "friends" | "pings"> & { pings: Ping[]; friendIds: string[]; unknownNames: string[] })
  | (Omit<Extract<CardForm, { kind: "reminder" }>, "friend" | "pings"> & { pings: Ping[]; friendId: string | null; unknownNames: string[] })
  | { kind: "note"; line: string; friendId: string | null; unknownNames: string[] };

export interface Idea {
  text: string;
  details: string;
  countsAs: CountsAs;
  // The friends it's for: named in its words, or the friend the message names (tell.ts).
  friendIds: string[];
}

// Your friends named in a card's words ("Send Jeun a photo") that aren't on it yet (namedIn: saved names, whole words),
// so the card is for the friend its words say (Tim, 2026-12-18: it said "Just you").
export const friendsInWords = (words: string, friends: Context["friends"], on: string[]): string[] =>
  namedIn(words, friends, true).map((f) => f.id).filter((id) => !on.includes(id));

const CARDS_MAX = 5;
const REMINDER_WHAT_MAX = 140;
const DETAILS_MAX = 500;
const NOTE_LINE_MAX = 280;
// As the save routes take them: POST /v1/bubbles (5 friends) and POST /v1/reminders (20 pings).
const FRIENDS_MAX = 5;
const PINGS_MAX = 20;

const length = (text: string): number => Array.from(text).length;

// Small words a cut title shouldn't end on ("Send flowers to Priya's mom and her").
const TRAILING = new Set(["a", "an", "the", "and", "or", "but", "to", "with", "for", "at", "on", "in", "of", "from", "my", "your", "his", "her", "their", "our", "its", "&"]);
const graphemes = new Intl.Segmenter("en", { granularity: "grapheme" });

// Each limit counted the way its save counts it: a promise's What and an idea as a bubble title (titleFits, 40 as a
// person counts), a reminder's What and a note's line in UTF-16 units (POST /v1/reminders, and the note store's 500),
// Details in code points.
export const fitsTitle = titleFits;
const fitsReminder = (text: string): boolean => text.length <= REMINDER_WHAT_MAX;
const fitsNote = (text: string): boolean => text.length <= NOTE_LINE_MAX;
const fitsDetails = (text: string): boolean => length(text) <= DETAILS_MAX;

// Whether the text ending at `end` cuts one of `whole` in two. Your phone numbers and emails are masked in the log
// whole ("415 555 0132" is [phone 1]), so half of one would be kept unmasked.
function splits(text: string, end: number, whole: string[]): boolean {
  return whole.some((value) => {
    for (let at = text.indexOf(value); at !== -1 && at < end; at = text.indexOf(value, at + 1)) {
      if (at + value.length > end) return true;
    }
    return false;
  });
}

// Text that doesn't fit, cut at the last whole word that does, without a small word or a comma at its end, and never
// inside one of `whole` (your details); one word that doesn't fit alone is cut between characters, never inside one
// (an emoji stays whole). The cut is always the start of the text.
export function cut(text: string, fits: (text: string) => boolean, whole: string[]): string {
  if (fits(text)) return text;
  const words = text.split(" ");
  while (words.length > 1) {
    words.pop();
    while (words.length > 1 && TRAILING.has((words.at(-1) ?? "").toLowerCase().replace(/[,;:]$/, ""))) words.pop();
    const shorter = words.join(" ").replace(/[\s,;:–-]+$/, "");
    if (shorter !== "" && fits(shorter) && !splits(text, shorter.length, whole)) return shorter;
  }
  const characters = [...graphemes.segment(text)].map((g) => g.segment);
  while (characters.length > 0 && (!fits(characters.join("")) || splits(text, characters.join("").length, whole))) characters.pop();
  return characters.join("");
}

// Cut with "…" at the end, so you can see words are gone: for a note's line and Details, which keep no copy.
const shortened = (text: string, fits: (text: string) => boolean, whole: string[]): string =>
  fits(text) ? text : `${cut(text, (t) => fits(`${t}…`), whole)}…`;

// A What that doesn't fit, cut (Decision 9, from the Claude review of #563): its full words go first in Details, so
// nothing the user said is lost, and Details is then held to its own limit. `whole`: your details, never cut in two.
export function fitted(
  what: string,
  details: string,
  fits: (text: string) => boolean,
  whole: string[],
): { what: string; details: string } {
  const cutWhat = cut(what, fits, whole);
  // No cut fits outside your details ("jonathan.smithson@big-company-example.com lease renewal", from /code-review of
  // #589): they leave the title, which Details keep; a title that was only them is empty, and the card asks for it.
  const without = whole.reduce((words, value) => words.replaceAll(value, " "), what).replace(/\s+/g, " ").trim();
  const short = cutWhat === "" && without !== what ? cut(without, fits, []) : cutWhat;
  if (short === what) return { what, details: shortened(details, fitsDetails, whole) };
  const full = details === "" ? what : `${what.replace(/[.!?]+$/, "")}. ${details}`;
  return { what: short, details: shortened(full, fitsDetails, whole) };
}

// A time as HH:MM from what the model wrote ("19:00", "7pm", "7:30 pm", "noon"); null for words that aren't a time
// ("morning"), so the card keeps no time instead of the whole answer being thrown away. Never a made-up time.
export function timeOf(said: string | null): string | null {
  if (said === null) return null;
  const words = said.trim().toLowerCase();
  if (words === "noon") return "12:00";
  const found = /^(\d{1,2})(?::([0-5]\d))?\s*(am|pm)?$/.exec(words);
  if (found?.[1] === undefined) return null;
  let hours = Number(found[1]);
  const minutes = found[2] ?? "00";
  if (found[3] === undefined && found[2] === undefined) return null;
  if (found[3] !== undefined) {
    if (hours < 1 || hours > 12) return null;
    hours = (hours % 12) + (found[3] === "pm" ? 12 : 0);
  }
  return hours > 23 ? null : `${String(hours).padStart(2, "0")}:${minutes}`;
}

interface Context {
  friends: { id: string; shortName: string }[];
  today: string;
  timeZone: string;
  // The chat's open cards; a card's ref "1" is the first (tell.ts, checked).
  cards: { kind: string }[];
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
  // A longer saved name ("Pri" to "Priya") can take a card over its limit; fitted cuts it after (from /code-review
  // of #563: before, the model's misspelling stayed).
  const spelled = (text: string): string => spell.reduce((words, swap) => swap(words), text);
  return { ids, unknown, spelled };
}

// The card as Nudge wrote it, without the names it was given: the app gets friends by id.
function withoutNames<T extends { friends?: string[]; friend?: string | null }>(card: T): Omit<T, "friends" | "friend"> {
  const rest: Partial<T> = { ...card };
  delete rest.friends;
  delete rest.friend;
  return rest as Omit<T, "friends" | "friend">;
}

// The pings from the model's words: each day read (pingDayFor, counted from the card's day when it says "the day
// before"), and a ping with no time set as a hand-made reminder's is (9 AM that day, or an hour from now once that has
// passed; Tim's answer 6 of 2026-12-17). A day it can't read is left off; a made-up time throws the card away (null).
function pingsFrom(pings: PingForm[], card: { day: string | null; time: string | null }, context: Context, now: Date): Ping[] | null {
  const cardDay = card.day;
  const read: Ping[] = [];
  for (const ping of pings) {
    const time = timeOf(ping.time);
    // "an hour before" the plan's own time, whatever time the model wrote. The plan's own day with no time ("that
    // day", "Friday") is the default Remind me of a promise made by hand, an hour before its time
    // (rules/reminders.ts); "the morning of" keeps 9 AM.
    const plain =
      time === null &&
      card.day !== null &&
      !/morning/i.test(ping.day) &&
      pingDayFor(ping.day, context.today, card.day) === card.day;
    const before = pingBefore(plain ? "an hour before" : ping.day, card.day, card.time, context.timeZone, now);
    if (before !== null) {
      read.push(before);
      continue;
    }
    const day = pingDayFor(ping.day, context.today, cardDay);
    // A day already past is left off; only today's passed 9 AM becomes an hour from now, as by hand (from /code-review).
    if (day === null || day < context.today) continue;
    const [byHand] = defaultReminderPings(context.timeZone, now, { day });
    if (time !== null) read.push({ day, time });
    else if (byHand !== undefined) read.push(byHand);
  }
  return read;
}

function checkedCard(card: CardForm, context: Context, put: (text: string) => string, now: Date, whole: string[]): Card | null {
  if (card.kind === "note") {
    const { ids, unknown, spelled } = matched(card.friend === null ? [] : [card.friend], context.friends);
    // Spelled before put: a name in an email address you wrote ("june@x.com") stays as you wrote it, and the log's
    // masking still finds it (from /code-review).
    const line = shortened(put(spelled(card.line)), fitsNote, whole);
    if (length(line) < 1) return null;
    return { kind: "note", line, friendId: ids[0] ?? null, unknownNames: unknown };
  }
  const { ids, unknown, spelled } = matched(card.kind === "promise" ? card.friends : card.friend === null ? [] : [card.friend], context.friends);
  const fits = card.kind === "promise" ? fitsTitle : fitsReminder;
  const { what, details } = fitted(put(spelled(card.what)), put(spelled(card.details)), fits, whole);
  if (card.pings.length > PINGS_MAX) return null;
  // The card's own day from the words for it: "next Friday" said on a Wednesday is 9 days away (rules/day-words.ts).
  // Words it can't read leave the day empty, so the card asks which day.
  const cardDay = card.kind === "promise" ? card.day : card.happensOn;
  const day = cardDay === null ? null : dayFor(cardDay, context.today);
  // Pings counted from the card's day only when that day is still to come.
  const time = card.kind === "promise" ? timeOf(card.time) : null;
  const read = pingsFrom(card.pings, { day: day !== null && day >= context.today ? day : null, time }, context, now);
  if (read === null) return null;
  // A ping already past ("Remind me Friday" on Friday afternoon is 09:00 today; a week before news that's 3 days off)
  // is left off, and a reminder left with none asks when, instead of the whole answer being thrown away (from
  // /code-review). Only pings to come reach the app, so the save never refuses one.
  const pings = read.filter((p) => allToCome(context.timeZone, [p], now));
  if (card.kind === "promise") {
    const needed = new Set(card.needed);
    // A promise's What is a bubble's title, 40 at most, as when you type a promise (Tim, 2026-12-16).
    if (what === "" && card.what !== "") needed.add("what");
    if (!needed.has("what") && !titleFits(what)) return null;
    if (card.day !== null && day === null) needed.add("day");
    if (day === null ? !needed.has("day") : day < context.today) return null;
    if (card.friends.length > FRIENDS_MAX) return null;
    // A new card Nudge put nobody on is for the friends its words name ("Send Jeun a photo"); a change keeps the
    // friends Nudge gave, so "Sam can't come" never puts Sam back from the title "Dinner with Noah and Sam". A change
    // is a ref to an open promise, as tell.ts keeps it: a reminder made a promise is a new card.
    const change = "ref" in card && card.ref != null && context.cards[Number(card.ref) - 1]?.kind === "promise";
    const friendIds = ids.length === 0 && unknown.length === 0 && !change ? friendsInWords(what, context.friends, []).slice(0, FRIENDS_MAX) : ids;
    // A card for just you keeps the kind Nudge chose, for a friend added later; the app doesn't show it.
    return { ...withoutNames(card), what, details, day, time, pings, needed: [...needed], friendIds, unknownNames: unknown };
  }
  if (length(what) < 1 && card.what === "" && !card.needed.includes("what")) return null;
  // Emptied by the cut (fitted): the card asks for the words.
  const asked = what === "" && card.what !== "" && !card.needed.includes("what") ? [...card.needed, "what" as const] : card.needed;
  // A day already past ("in December" read as Dec 1 on Dec 17), or words it can't read, is dropped: the reminder keeps
  // its pings to come.
  const happensOn = day !== null && day >= context.today ? day : null;
  // A reminder with a day and no ping ("Remind me Sunday to…", the day put in happensOn) pings at 9 AM that day, as a
  // reminder made by hand (Tim's answer 6, 2026-12-17).
  if (card.pings.length === 0 && happensOn !== null) pings.push(...defaultReminderPings(context.timeZone, now, { day: happensOn }));
  const needed = pings.length === 0 && card.pings.length > 0 && !asked.includes("pings") ? [...asked, "pings" as const] : asked;
  // A reminder with WHEN IT HAPPENS pings at least once (POST /v1/reminders, no_ping), unless the card asks for one.
  if (happensOn !== null && pings.length === 0 && !needed.includes("pings")) return null;
  return { ...withoutNames(card), what, details, happensOn, pings, needed, friendId: ids[0] ?? null, unknownNames: unknown };
}

// Every card checked, 1 to 5 of them; null when any fails.
// `put` puts your phone numbers and emails back; `whole` lists them, so a cut never ends inside one.
export function checkedCards(
  cards: CardForm[],
  context: Context,
  put: (text: string) => string,
  now: Date,
  whole: string[],
): Card[] | null {
  if (cards.length < 1 || cards.length > CARDS_MAX) return null;
  const checked = cards.map((card) => checkedCard(card, context, put, now, whole));
  return checked.every((card) => card !== null) ? (checked) : null;
}
