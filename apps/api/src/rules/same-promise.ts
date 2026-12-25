// A promise the chat would offer a second time (specs/010-nudge-agent, "No second copy of a saved promise"): Tim
// promised "Call Ingrid about garden layout" from the chat, asked for a reminder on it, got a new promise card with the
// same words and tapped it, so he had two promises he could break (staging, 2026-12-22). Pure: plain values in and out.
import { dayOrderTime } from "./day.js";

// One of your open promises, as the chat's guard reads it.
export interface SavedPromise {
  id: string;
  what: string;
  // YYYY-MM-DD and HH:MM (null for no time).
  day: string;
  time: string | null;
  // Your friends on it who still have it open.
  friendIds: string[];
}

// Words that say nothing about which plan it is ("Dinner with Noah", "Have dinner with Noah").
const SMALL = new Set(["a", "an", "the", "and", "with", "about", "to", "for", "of", "on", "at", "in", "my", "our", "have", "go", "get"]);

// A title's words that tell plans apart, in lower case, with "'s" taken off ("Noah's" is "noah").
function wordsOf(title: string): Set<string> {
  const words = title
    .toLowerCase()
    .replaceAll("’", "'")
    .split(/[^\p{L}\p{N}']+/u)
    .map((word) => word.replace(/'s$/u, "").replaceAll("'", ""))
    .filter((word) => word !== "" && !SMALL.has(word));
  return new Set(words);
}

// The same plan: the same words, or at least 2 in 3 of the shorter title's words in the other ("Call Ingrid" and
// "Call Ingrid about garden layout"; "Call Ingrid about garden layout" and "Call Ingrid about garden fence"). "Call
// Ingrid" and "Text Ingrid", or "Dinner with Noah" and "Call Noah", are two plans.
export function sameTitle(a: string, b: string): boolean {
  const [shorter, longer] = [wordsOf(a), wordsOf(b)].sort((x, y) => x.size - y.size);
  if (shorter === undefined || longer === undefined) return false;
  if (shorter.size === 0) return a.trim().toLowerCase() === b.trim().toLowerCase();
  const shared = [...shorter].filter((word) => longer.has(word)).length;
  return shared * 3 >= shorter.size * 2;
}

// The saved promise a promise card repeats: the same day, a friend in common (or nobody on either), and the same plan
// (sameTitle). Null for none, or for a card with no day yet.
export function savedTwin(card: { what: string; day: string | null; friendIds: string[] }, saved: SavedPromise[]): SavedPromise | null {
  if (card.day === null) return null;
  return (
    saved.find((promise) => {
      if (promise.day !== card.day) return false;
      const people = card.friendIds.length === 0 && promise.friendIds.length === 0 ? true : card.friendIds.some((id) => promise.friendIds.includes(id));
      return people && sameTitle(card.what, promise.what);
    }) ?? null
  );
}

// How close two plans' times are when Nudge says they clash: under 2 hours apart, so dinner at 7 and dinner at 8.
const CLASH_MINUTES = 120;
// In the day's order, as a day ends at 3 AM: 11:30 PM and 12:30 AM are an hour apart.
const minutesOf = (time: string): number => {
  const inOrder = dayOrderTime(time);
  return Number(inOrder.slice(0, 2)) * 60 + Number(inOrder.slice(3, 5));
};

// Your saved plan at about a new card's time, the closest one; null for none, or when either has no time.
export function savedClash(card: { day: string | null; time: string | null }, saved: SavedPromise[]): (SavedPromise & { time: string }) | null {
  const { day, time } = card;
  if (day === null || time === null) return null;
  const apart = (at: string) => Math.abs(minutesOf(at) - minutesOf(time));
  const close = saved.flatMap((p) => (p.day === day && p.time !== null && apart(p.time) < CLASH_MINUTES ? [{ ...p, time: p.time }] : []));
  return close.sort((a, b) => apart(a.time) - apart(b.time))[0] ?? null;
}
