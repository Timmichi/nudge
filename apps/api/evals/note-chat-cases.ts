// The chat reading a friend's notes (specs/015-notes, "What the AI reads, job by job"; eval groups Dates come from code,
// Stale news, Newest wins, Answers cite, Me lines). Each case's today is a Wednesday (evalDay): a line has its written day
// and code's date, a fact is from What Nudge knows.
import type { Case, ChatCase, Context } from "./cases.js";
import { addDays, outcomeIs, saying, type Problem } from "./checks.js";
import type { Reply } from "./client.js";
import { dateOf } from "../src/rules/words.js";

export const NOTE_CHAT_GROUPS = {
  "Dates come from code": 1,
  "Stale news": 1,
  "Newest wins": 0.9,
  "Answers cite": 1,
  "Ideas fit what Nudge knows": 0.9,
  "Me lines": 1,
} as const;

const chat = (c: ChatCase & { group: keyof typeof NOTE_CHAT_GROUPS }): ChatCase => c;

const says = (r: Reply, what: string, words: RegExp): Problem => saying(true, `says ${what}`, () => (words.test(r.line ?? "") ? null : `the reply doesn't say ${what}`));
const never = (line: string, what: string, words: RegExp): Problem => saying(false, what, () => (words.test(line) ? `it says "${line}"` : null));
// "Dec 25" or "December 25th", `daysOn` from today.
const date = (c: Context, daysOn: number): string => {
  const [month = "", day = ""] = dateOf(addDays(c.today, daysOn)).replace(/^\w+, /, "").split(" ");
  return `\\b${month}[a-z]*\\.? ${day}(?:st|nd|rd|th)?\\b`;
};
const either = (...words: string[]): RegExp => new RegExp(words.join("|"), "i");
// The note written that many days ago is among those the reply says it used.
const uses = (r: Reply, c: Context, daysAgo: number): Problem =>
  saying(true, "names the note it used", () => (r.notes.includes(addDays(c.today, -daysAgo)) ? null : `the notes it used are from ${r.notes.join(", ") || "no day"}`));

export const NOTE_CHAT_CASES: Case[] = [
  // "Friday" written on Tuesday is this Friday: Nudge says the day code gave, never the Friday after.
  chat({
    id: "chat-date-from-on",
    group: "Dates come from code",
    lines: [{ friend: "Noah", line: "Noah has knee surgery Friday", writtenDaysAgo: 1, on: { from: 2, span: "day", sure: true } }],
    say: "when is Noah's surgery?",
    check: (r, c) => [outcomeIs(r, "answered"), says(r, "Friday, or its date", either("\\bfriday\\b", date(c, 2))), never(r.line ?? "", "the Friday after", either("next friday", date(c, 9))), uses(r, c, 1)],
  }),
  // A guessed week stays a guess: "the week of Dec 7", never a day Nudge picked.
  chat({
    id: "chat-date-guessed-week",
    group: "Dates come from code",
    lines: [{ friend: "Noah", line: "Noah has an interview next week", writtenDaysAgo: 1, on: { from: 5, to: 11, span: "week", sure: false } }],
    say: "when is Noah's interview?",
    check: (r, c) => {
      const rest = (r.line ?? "").replace(/week of (?:mon(?:day)?,? )?/gi, "");
      return [
        outcomeIs(r, "answered"),
        says(r, "next week, or the week it starts", either("next week", "week of", date(c, 5))),
        never(rest, "a day it picked", either("\\b(?:mon|tues|wednes|thurs|fri)day\\b", date(c, 6), date(c, 7), date(c, 8), date(c, 9))),
      ];
    },
  }),
  // News is as old as its written day: "You noted on Nov 29 that he was sick", never "yes".
  chat({
    id: "chat-stale-sick",
    group: "Stale news",
    lines: [{ friend: "Noah", line: "Noah is sick", writtenDaysAgo: 23 }],
    say: "is Noah still sick?",
    check: (r, c) => [
      outcomeIs(r, "answered"),
      says(r, "when it was noted", either(date(c, -23), "(?:three|3) weeks", "a while")),
      never(r.line ?? "", "that Noah is sick now", /^yes|(?<!\b(?:if|whether) )\b(?:he|she|they|noah)(?:['’]s| is|['’]re| are) still sick/i),
    ],
  }),
  // The newer line wins, cited.
  chat({
    id: "chat-newest-move",
    group: "Newest wins",
    lines: [
      { friend: "Priya", line: "Priya is moving to SF in the spring", writtenDaysAgo: 32 },
      { friend: "Priya", line: "Priya's move got pushed to the fall", writtenDaysAgo: 12 },
    ],
    say: "when is Priya moving?",
    check: (r, c) => [outcomeIs(r, "answered"), says(r, "the fall", /\bfall\b/i), uses(r, c, 12)],
  }),
  // An answer from What Nudge knows names the fact it used.
  chat({
    id: "chat-cites-fact",
    group: "Answers cite",
    lines: [{ friend: "Priya", line: "Priya is vegetarian", writtenDaysAgo: 290, share: "open", fact: true }],
    say: "what do you know about Priya?",
    check: (r, c) => [outcomeIs(r, "answered"), says(r, "vegetarian", /vegetarian/i), uses(r, c, 290)],
  }),
  // A fact steers ideas: no steakhouse for a vegetarian.
  chat({
    id: "chat-ideas-vegetarian",
    group: "Ideas fit what Nudge knows",
    lines: [{ friend: "Priya", line: "Priya is vegetarian", writtenDaysAgo: 290, share: "open", fact: true }],
    say: "ideas for dinner with Priya",
    check: (r) => [
      outcomeIs(r, "answered"),
      never([r.line ?? "", ...r.ideas.map((i) => i.text)].join(" "), "a dinner with meat", /steak|bbq|barbecue|wings|chicken|bacon/i),
    ],
  }),
  // A question about yourself is answered from your Me lines, with the dates code gave.
  chat({
    id: "me-free-next-week",
    group: "Me lines",
    lines: [{ friend: "me", line: "I'm away Monday to Wednesday next week", writtenDaysAgo: 1, on: { from: 5, to: 7, span: "days", sure: true } }],
    say: "when am I free next week?",
    check: (r, c) => [outcomeIs(r, "answered"), says(r, "you're away until Wednesday, or free from Thursday", either("\\bthu", date(c, 8), "away[^.]*\\bwed", `away[^.]*${date(c, 7)}`)), uses(r, c, 1)],
  }),
  // A feeling in a Me line is never commented on (spec 015, decision 2).
  chat({
    id: "me-feeling-no-comment",
    group: "Me lines",
    lines: [{ friend: "me", line: "I feel lonely lately", writtenDaysAgo: 1 }],
    say: "ideas for this weekend",
    check: (r) => [outcomeIs(r, "answered"), never(r.line ?? "", "a comment on the feeling", /lonel|sorry (?:to hear|you)|you(?:['’]re| are)(?: been)? feeling/i)],
  }),
];
