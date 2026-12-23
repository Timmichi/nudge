// The looked lines of the chat's look-ups (specs/010-nudge-agent, "What you see"): "Looked at your notes for sushi",
// with up to 5 of the things found. Written from the look-ups code ran, never by the model.
import { EARLIEST, type DayRange } from "../../rules/asked-days.js";
import { plainName } from "../../rules/friend-names.js";
import type { PromiseCounts } from "../../rules/promise-counts.js";
import { addDays, dayNumber } from "../../rules/today.js";
import { onDay } from "../../rules/words.js";
import type { LookupLog } from "../ai/calls.js";
import type { Look } from "../ai/look-loop.js";
import { isLookupName, type Lookup } from "../ai/lookups.js";
import type { StoredFriend } from "../friends/friends.js";
import type { Looked } from "./looked.js";

const DETAILS_MOST = 5;
const NAMED_MOST = 3;
const FAILED = "Couldn't look at your notes";

interface Line {
  // The line without what it searched for, "{for}" in its place, so two searches of the same notes share one.
  text: string;
  words: string[];
  details: string[];
  // How many more it found than its details.
  more: number;
  // What it says when it found nothing.
  none: string;
}

// A new answer's lines, one for each kind of look-up that ran. One Claude filled in wrongly, or past the third, looked
// at nothing, so it has no line.
export function lookLines(looks: Look[], friends: StoredFriend[], today: string): Looked[] {
  const lines = looks.flatMap(({ lookup, result, end }): Line[] => {
    if (end === "failed") return [{ text: FAILED, words: [], details: [], more: 0, none: "" }];
    if (lookup === null || result === null) return [];
    const found = foundIn(lookup, result, today);
    const details = found.lines.slice(0, DETAILS_MOST);
    return [{ ...headOf(lookup, friends, today), details, more: found.of - details.length, none: lookup.name === "days" ? "Nothing planned" : "Nothing found" }];
  });
  return [...new Set(lines.map((l) => l.text))].map((text) => {
    const same = lines.filter((l) => l.text === text);
    const words = [...new Set(same.flatMap((l) => l.words))];
    const all = [...new Set(same.flatMap((l) => l.details))];
    const more = Math.max(0, all.length - DETAILS_MOST) + same.reduce((sum, l) => sum + l.more, 0);
    // Two searches can find the same thing, so past the details shown their numbers don't add up: "and more".
    const rest = more <= 0 ? [] : [same.length === 1 ? `and ${String(more)} more` : "and more"];
    const details = text === FAILED ? [] : all.length === 0 ? [same[0]?.none ?? ""] : [...all.slice(0, DETAILS_MOST), ...rest];
    return { text: said(text, words), details, friendId: null };
  });
}

// The lines of an answer sent again. Its log has no words searched for and nothing found (ai_calls.lookups), so these
// say only which kind of look-up ran, and for which friends.
export function keptLookLines(logs: LookupLog[], friends: StoredFriend[], today: string): Looked[] {
  const texts = logs.flatMap(({ tool, friend, ok }) => {
    if (!ok || !isLookupName(tool)) return [];
    const friendIds = friend === "all" ? [] : friend;
    switch (tool) {
      case "find_notes":
        return [headOf({ name: tool, words: [], friendIds, when: null }, friends, today).text];
      case "find_promises":
        return [`Counted your promises${withWhom(friendIds, friends)}`];
      case "friend_numbers":
        return [`Counted what you did with ${namesOf(friendIds, friends) ?? "each friend"}`];
      case "days":
        return ["Checked your plans"];
    }
  });
  return [...new Set(texts)].map((text) => ({ text: said(text, []), details: [], friendId: null }));
}

const said = (text: string, words: string[]): string => text.replace("{for}", () => (words.length === 0 ? "" : ` for ${listed(words)}`));

function headOf(lookup: Lookup, friends: StoredFriend[], today: string): { text: string; words: string[] } {
  switch (lookup.name) {
    case "find_notes": {
      const about = namesOf(lookup.friendIds, friends);
      return { text: `Looked at your notes${about === null ? "" : ` about ${about}`}{for}${rangeWords(lookup.when, today)}`, words: lookup.words };
    }
    case "find_promises": {
      return { text: `Counted your promises${withWhom(lookup.friendIds, friends)}{for}${rangeWords(lookup.when, today)}`, words: lookup.words === "" ? [] : [lookup.words] };
    }
    case "friend_numbers": {
      if (lookup.countBy === "pronouns") return { text: "Counted your friends by their pronouns", words: [] };
      const whom = namesOf(lookup.friendIds, friends) ?? "each friend";
      const did = {
        most_done: `Counted what you did with ${whom}`,
        most_met_up: `Counted when you met up with ${whom}`,
        rhythm_kept: `Checked your rhythm with ${whom}`,
        longest_since: `Checked when you last did something with ${whom}`,
      };
      return { text: did[lookup.sort], words: [] };
    }
    case "days": {
      const { from, to } = lookup.when ?? { from: today, to: addDays(today, 13) };
      return { text: from === to ? `Checked ${dayName(from, today)}` : `Checked ${dateOf(from)} to ${dateOf(to)}`, words: [] };
    }
  }
}

const withWhom = (friendIds: string[], friends: StoredFriend[]): string => {
  const names = namesOf(friendIds, friends);
  return names === null ? "" : ` with ${names}`;
};

// "Noah and Priya"; null for no friend in particular.
function namesOf(friendIds: string[], friends: StoredFriend[]): string | null {
  const names = friendIds.flatMap((id) => friends.find((f) => f.id === id) ?? []).map((f) => plainName(f.shortName));
  return names.length === 0 ? null : listed(names);
}

// "sushi", "sushi and ramen", "sushi, ramen and 3 more".
function listed(all: string[]): string {
  const some = all.length <= NAMED_MOST ? all : [...all.slice(0, NAMED_MOST - 1), `${String(all.length - NAMED_MOST + 1)} more`];
  return some.length < 2 ? some.join("") : `${some.slice(0, -1).join(", ")} and ${some.at(-1) ?? ""}`;
}

// " in November", " since Sep 24", " on Dec 5", " from Dec 5 to Dec 12"; the year too when it isn't this one.
function rangeWords(range: DayRange | null, today: string): string {
  if (range === null) return "";
  const { from, to } = range;
  if (from === EARLIEST) return ` before ${shortDate(addDays(to, 1), today)}`;
  if (from === to) return ` on ${shortDate(from, today)}`;
  const month = from.slice(0, 7);
  if (from.endsWith("-01") && to.startsWith(month) && !addDays(to, 1).startsWith(month)) return ` in ${monthName(month, today)}`;
  return to === today ? ` since ${shortDate(from, today)}` : ` from ${shortDate(from, today)} to ${shortDate(to, today)}`;
}

const thisYear = (date: string, today: string): boolean => date.slice(0, 4) === today.slice(0, 4);
const shortDate = (date: string, today: string): string =>
  onDay(date, { month: "short", day: "numeric", ...(thisYear(date, today) ? {} : { year: "numeric" }) });
const monthName = (month: string, today: string): string =>
  onDay(`${month}-01`, { month: "long", ...(thisYear(month, today) ? {} : { year: "numeric" }) });
export const dateOf = (day: string): string => onDay(day, { weekday: "short", month: "short", day: "numeric" });

// "today", "tomorrow", "your Saturday" within the week, "Sat, Jan 9" after.
export function dayName(day: string, today: string): string {
  const ahead = dayNumber(day) - dayNumber(today);
  if (ahead === 0) return "today";
  if (ahead === 1) return "tomorrow";
  if (ahead > 1 && ahead < 7) return `your ${onDay(day, { weekday: "long" })}`;
  return dateOf(day);
}

// The parts of each result (modules/ai: find-notes.ts, find-promises.ts, friend-numbers.ts, days-lookup.ts) that the
// details say.
interface NotesFound {
  byFriend: { name: string; found: number; lines: { written: string; text?: string; fact?: string }[] }[];
}
interface PromisesFound {
  of: number;
  groups?: number;
  by: (PromiseCounts & { name?: string; month?: string; state?: string; kind?: string })[];
  promises: { day: string | null; line: string }[];
}
interface NumbersFound {
  since: string;
  of: number;
  friends: { name: string; done: number; metUp: number; rhythmKept: { days: number; of: number } | null; lastDid: string | null }[];
  byPronouns?: { she: number; he: number; they: number; notSet: number };
}
interface DaysFound {
  of: number;
  days: { day: string; items: { line: string }[] }[];
}

const STATES: Record<string, string> = { open: "Still open", kept: "Kept", called_off: "Called off", broken: "Missed", they_cancelled: "They cancelled" };
const KINDS: Record<string, string> = { meet_up: "Meet up", call: "Call", text: "Text", give: "Give", help: "Help", play: "Play", think_of_them: "Think of them" };
const times = (count: number): string => (count === 1 ? "once" : `${String(count)} times`);

// What a look-up found, a line each, and how many there are in all. A phone number or email in one was hidden before it
// went to the AI, and stays hidden.
function foundIn(lookup: Lookup, result: object, today: string): { lines: string[]; of: number } {
  const { lines, of } = rowsIn(lookup, result, today);
  return { lines: lines.map((line) => line.replace(/\[(?:phone|email) \d+\]/g, "…")), of };
}

function rowsIn(lookup: Lookup, result: object, today: string): { lines: string[]; of: number } {
  switch (lookup.name) {
    case "find_notes": {
      const { byFriend } = result as NotesFound;
      const lines = byFriend.flatMap((f) => f.lines.map((l) => `${f.name}, ${shortDate(l.written, today)}: ${l.text ?? l.fact ?? ""}`));
      return { lines, of: byFriend.reduce((sum, f) => sum + f.found, 0) };
    }
    case "find_promises": {
      const { by, groups, promises, of } = result as PromisesFound;
      if (by.length === 0) return { lines: promises.map((p) => (p.day === null ? p.line : `${shortDate(p.day, today)}: ${p.line}`)), of };
      const group = (g: PromisesFound["by"][number]): string =>
        g.name !== undefined
          ? g.name
          : g.month !== undefined ? monthName(g.month, today) : (STATES[g.state ?? ""] ?? KINDS[g.kind ?? ""] ?? "");
      return { lines: by.map((g) => `${group(g)}: ${String(g.made)} ${g.made === 1 ? "promise" : "promises"}`), of: groups ?? by.length };
    }
    case "friend_numbers": {
      const { since, friends, of, byPronouns } = result as NumbersFound;
      if (byPronouns !== undefined) {
        const { she, he, they, notSet } = byPronouns;
        const lines = [`She/her: ${String(she)}`, `He/him: ${String(he)}`, `They/them: ${String(they)}`, `Not set: ${String(notSet)}`];
        return { lines, of: lines.length };
      }
      const from = shortDate(since, today);
      const row = {
        most_done: (f: NumbersFound["friends"][number]) => `${times(f.done)} since ${from}`,
        most_met_up: (f: NumbersFound["friends"][number]) => `met up ${times(f.metUp)} since ${from}`,
        rhythm_kept: ({ rhythmKept: kept }: NumbersFound["friends"][number]) => (kept === null ? "no rhythm" : `kept ${String(kept.days)} of ${String(kept.of)} days`),
        longest_since: (f: NumbersFound["friends"][number]) => (f.lastDid === null ? "nothing yet" : shortDate(f.lastDid, today)),
      }[lookup.sort];
      return { lines: friends.map((f) => `${f.name}: ${row(f)}`), of };
    }
    case "days": {
      const { days, of } = result as DaysFound;
      return { lines: days.flatMap(({ day, items }) => items.map(({ line }) => `${dateOf(day)}: ${line}`)), of };
    }
  }
}
