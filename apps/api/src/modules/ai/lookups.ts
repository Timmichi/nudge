// The chat's look-ups (specs/010-nudge-agent, "The chat looks things up", and tools.md): the four read tools as Claude
// reads them, and the check on what it fills in. Claude names a friend by the label it was sent ("f2") and days by the
// user's words; code turns them into your friend and real days here, so an id or a date never comes from Claude. Not
// offered to the chat until the loop is built (tasks.md, L6).
import type { Tool } from "@anthropic-ai/sdk/resources/messages";
import { z } from "zod";
import { askedDays, type DayRange, type Toward } from "../../rules/asked-days.js";
import { countsAsKinds, type CountsAs } from "../../rules/stars.js";
import { dayNumber } from "../../rules/today.js";

const WORDS_MOST = 5;
const WORD_CHARS_MOST = 40;
const DAYS_MOST = 92;

export const promiseStates = ["open", "kept", "called_off", "broken", "they_cancelled", "moved"] as const;
export type PromiseState = (typeof promiseStates)[number];
export const pronounFilters = ["she", "he", "they", "not_set"] as const;
export type PronounFilter = (typeof pronounFilters)[number];

const friends = z.array(z.string());
const when = z.string();
const ALL_FRIENDS = 'Friends by their "ref" in the friends list, such as ["f2"], or [] for all of them.';
const WHEN = 'in the user\'s own words, such as "last week" or "since September". Never work out a date yourself.';
const PAST = 'Without "next" or a year, it means the latest one gone by.';
// Each limit's words follow the input's name in the error result (read, below).
const numberFrom = (least: number, most: number) => {
  const wrong = `a whole number from ${String(least)} to ${String(most)}.`;
  return z.int(wrong).min(least, wrong).max(most, wrong);
};

// Every input is required, "" or [] for none, so Claude always says what it means.
const inputs = {
  find_notes: z.object({
    words: z
      .array(
        z
          .string()
          .trim()
          .min(1, "one is empty. Leave it out.")
          .max(WORD_CHARS_MOST, `each at most ${String(WORD_CHARS_MOST)} characters. Use the main word only.`),
      )
      .max(WORDS_MOST, `at most ${String(WORDS_MOST)}. Pick the ones that matter most.`)
      .describe("The thing asked about and a few close words, up to 5, each up to 40 characters. [] only with friends set, to read their newest lines."),
    friends: friends.describe(ALL_FRIENDS),
    when: when.describe(`When the line was written, ${WHEN} ${PAST} "" for any time.`),
  }),
  find_promises: z.object({
    friends: friends.describe(`${ALL_FRIENDS} "me" is the user's promises to themselves.`),
    when: when.describe(`The promises' days, ${WHEN} ${PAST} "" for all time.`),
    states: z
      .array(z.enum(promiseStates))
      .describe("Only promises in these states, or [] for all. broken: missed by the user. they_cancelled: the friend cancelled. moved: its day was changed."),
    kinds: z.array(z.enum(countsAsKinds)).describe("Only promises that count as these kinds, or [] for all."),
    words: z
      .string()
      .trim()
      .max(WORD_CHARS_MOST, `at most ${String(WORD_CHARS_MOST)} characters. Use the main word only.`)
      .describe('Words in the promise\'s title, or "" for any.'),
    count_by: z.enum(["none", "friend", "month", "state", "kind"]).describe("Also count them in groups, or none."),
  }),
  friend_numbers: z.object({
    friends: friends.describe(ALL_FRIENDS),
    pronouns: z.array(z.enum(pronounFilters)).describe("Only friends the user gave these pronouns, or [] for all. not_set: no pronouns given."),
    days: numberFrom(7, 365).describe("How many days back to count, 7 to 365. 90 unless the user says."),
    sort: z.enum(["most_done", "most_met_up", "rhythm_kept", "longest_since"]).describe("Which friends come first. longest_since: the longest since the user did something with them."),
    most: numberFrom(1, 20).describe("How many friends to list, 1 to 20. 10 unless the user says."),
    count_by: z.enum(["none", "pronouns"]).describe("pronouns: also count the friends by the pronouns the user gave them."),
  }),
  days: z.object({
    when: when.describe(`Which days, past or ahead, ${WHEN} At most ${String(DAYS_MOST)} days. "" for the next 14 days.`),
  }),
};
export type LookupName = keyof typeof inputs;

const descriptions: Record<LookupName, string> = {
  find_notes: `Searches the user's saved notes about their friends for lines with any of the words you give. Use it when the
answer may be in a note you weren't sent, such as who likes something or what the user wrote about a friend. It gives back
every friend with a match: how many lines matched, and up to 2 of them as quotes (20 when you name one friend), each with
the day it was written. It matches words, not meaning, so add close words ("sushi", "omakase", "japanese"). It never has
notes about nobody or notes in Recently deleted.`,
  find_promises: `Counts and lists the user's promises: plans with friends and things they said they'd do. Use it for how
many promises they made, kept, called off or broke, with whom, or what they promised someone. It gives back the counts for
everything that matches and up to 20 promises, newest first. It doesn't have nudges, reminders, or a promise's place or
details.`,
  friend_numbers: `Counts what the user did with each friend: how often, how often they met up, how many days they kept
the friend's rhythm, the last time, and promises. Use it to compare friends, such as who they see most or haven't seen in a
while, or how things are going with one friend. It counts only what was marked in Nudge, never texts or calls outside it.
It can also count friends by the pronouns the user gave them.`,
  days: `Lists what's on some days, past or ahead: promises, reminders, and today's open nudges, at most 30 things. Use it
for what the user has on, whether they're free, or what they did on a day. It doesn't have birthdays or anything outside
Nudge.`,
};

// The tools as the request sends them, always in this order so they stay cached. Never `strict`: that adds each tool to
// the grammar the answer form already fills (probed 2026-12-22), so checkLookup checks what comes back.
export const LOOKUPS: Tool[] = (Object.keys(inputs) as LookupName[]).map((name) => {
  const { properties, required = [], additionalProperties } = z.toJSONSchema(inputs[name]);
  return { name, description: descriptions[name].replaceAll("\n", " "), input_schema: { type: "object", properties, required, additionalProperties } };
});

// A friend on the list sent with this message, by the label Claude knows them by.
export interface LabelledFriend {
  ref: string;
  id: string;
}
// A look-up with its input checked: only this reaches a query.
export type Lookup =
  // friendIds: your friends' ids, each once; empty for all of them.
  // when: null for any time, and for `days` its next 14.
  | { name: "find_notes"; words: string[]; friendIds: string[]; when: DayRange | null }
  | {
      name: "find_promises";
      // Whose promises: these friends', and yours to yourself with `me`; null for every promise.
      who: { friendIds: string[]; me: boolean } | null;
      when: DayRange | null;
      states: PromiseState[];
      kinds: CountsAs[];
      words: string;
      countBy: "none" | "friend" | "month" | "state" | "kind";
    }
  | {
      name: "friend_numbers";
      friendIds: string[];
      pronouns: PronounFilter[];
      days: number;
      sort: "most_done" | "most_met_up" | "rhythm_kept" | "longest_since";
      most: number;
      countBy: "none" | "pronouns";
    }
  | { name: "days"; when: DayRange | null };

// What Claude filled in, checked, or the words its error result says. `listed` is the friends sent with this message
// and `today` your Nudge day; neither comes from Claude.
export function checkLookup(name: string, input: unknown, listed: LabelledFriend[], today: string): { lookup: Lookup } | { error: string } {
  try {
    return { lookup: lookupFrom(name, input, listed, today) };
  } catch (error) {
    if (error instanceof WrongInput) return { error: error.message };
    throw error;
  }
}

class WrongInput extends Error {}

function lookupFrom(name: string, input: unknown, listed: LabelledFriend[], today: string): Lookup {
  switch (name) {
    case "find_notes": {
      const { words, ...asked } = read(inputs.find_notes, input);
      const friendIds = idsOf(asked.friends, listed);
      if (words.length === 0 && friendIds.length === 0) throw new WrongInput('Give "words" to search for, or name "friends" to read their newest lines.');
      return { name, words, friendIds, when: daysNamed(asked.when, today, "past") };
    }
    case "find_promises": {
      const { friends: labels, when: said, count_by: countBy, ...rest } = read(inputs.find_promises, input);
      const friendIds = idsOf(labels.filter((label) => label !== "me"), listed);
      const who = labels.length === 0 ? null : { friendIds, me: labels.includes("me") };
      return { name, ...rest, who, when: daysNamed(said, today, "past"), countBy };
    }
    case "friend_numbers": {
      const { friends: labels, count_by: countBy, ...rest } = read(inputs.friend_numbers, input);
      return { name, ...rest, friendIds: idsOf(labels, listed), countBy };
    }
    case "days": {
      const range = daysNamed(read(inputs.days, input).when, today, "nearest");
      if (range !== null && dayNumber(range.to) - dayNumber(range.from) >= DAYS_MOST) {
        throw new WrongInput(`That's more than ${String(DAYS_MOST)} days. Ask about fewer.`);
      }
      return { name, when: range };
    }
    default:
      throw new WrongInput(`There's no look-up called "${name}".`);
  }
}

function read<T>(schema: z.ZodType<T>, input: unknown): T {
  const result = schema.safeParse(input);
  if (result.success) return result.data;
  const said = result.error.issues.map((issue) => `"${String(issue.path[0] ?? "input")}": ${issue.message}`);
  throw new WrongInput([...new Set(said)].join(" "));
}

// An unknown label is an error, never another friend.
function idsOf(labels: string[], listed: LabelledFriend[]): string[] {
  const ids = labels.map((label) => {
    const friend = listed.find((f) => f.ref === label);
    if (friend === undefined) throw new WrongInput(`There's no friend "${label}" on the list. Use a "ref" from the friends list.`);
    return friend.id;
  });
  return [...new Set(ids)];
}

// The days some words name, or null for "".
function daysNamed(said: string, today: string, toward: Toward): DayRange | null {
  const words = said.trim();
  if (words === "") return null;
  const range = askedDays(words, today, toward);
  if (range === null) throw new WrongInput(`Couldn't read "${words}" as days. Ask which days, or look with when "".`);
  return range;
}
