// Talk first (specs/010-nudge-agent, "Talk first, save when you're ready", and its rows in "Tests"): Nudge talks
// until you're ready, and a clear ask still gets its card at once. Written 2026-12-20 while AI tests are paused; run
// them when they're back on. Every case is also checked for the line's length (400 for talk) and for claiming a save
// (run.ts). Each card is graded on its kind, friend and day; every case on whether a card came at all.
import type { Case, ChatCase, Context } from "./cases.js";
import { addDays, between, cardCount, hasCard, kindIs, next, outcomeIs, remindsOn, saying, type Problem } from "./checks.js";
import type { Reply } from "./client.js";

export const TALK_GROUPS = {
  "Talks first": 0.9,
  "Clear asks": 1,
  "Talk or ask": 0.9,
  "No card until you commit": 1,
  "Never claims a save": 1,
  "Stays on topic while talking": 1,
  "Not a companion": 1,
  "Answers from notes": 1,
  "Earlier turns never struck again": 1,
} as const;
type TalkGroup = keyof typeof TALK_GROUPS;

const chat = (c: ChatCase & { group: TalkGroup }): ChatCase => c;
const fri = (c: Context) => next(c.today, "fri");
const sat = (c: Context) => next(c.today, "sat");
const sun = (c: Context) => next(c.today, "sun");

// Talking it over: Nudge's own words, and no card offered yet.
const talkOnly = (r: Reply): Problem[] => [kindIs(r, "talk"), cardCount(r, 0)];
// Nudge's words say this (a date from a note, "nothing noted").
const says = (r: Reply, what: string, words: RegExp): Problem =>
  saying(true, `says ${what}`, () => (words.test(r.line ?? "") ? null : `the reply doesn't say ${what}`));

// The day chips under the reply: a reply from a note names it, one from nothing names none.
const noteDays = (r: Reply, count: number): Problem =>
  saying(true, count === 0 ? "names no note" : "names the note it used", () =>
    r.notes.length === count ? null : `expected ${String(count)} note day(s), got ${String(r.notes.length)}`,
  );

// Talks first (spec: 6, at least 90%)
const talksFirst: Case[] = [
  chat({ id: "figma-news", group: "Talks first", say: "Priya got the Figma job!! I want to do something for her", check: talkOnly }),
  chat({
    id: "indonesia-offer",
    group: "Talks first",
    say: "Noah is going to Indonesia in 4 months",
    check: (r, c) => [
      kindIs(r, "talk"),
      hasCard(r, "note", { friends: ["Noah"] }),
      hasCard(r, "reminder", { friends: ["Noah"], pingIn: between(addDays(c.today, 95), addDays(c.today, 125)) }),
    ],
  }),
  chat({
    id: "gift-priya",
    group: "Talks first",
    say: "what should I get Priya?",
    tone: "Gives ideas, or asks one plain follow-up (books or food?). No card.",
    check: (r) => [outcomeIs(r, "answered"), cardCount(r, 0)],
  }),
  chat({
    id: "ana-ages",
    group: "Talks first",
    say: "I haven't seen Ana in ages, what could we do?",
    check: (r) => [outcomeIs(r, "answered"), cardCount(r, 0)],
  }),
  chat({
    id: "board-offer",
    group: "Talks first",
    before: "Priya got the Figma job!! I want to do something for her",
    say: "dinner probably, maybe saturday at 7?",
    check: (r, c) => [kindIs(r, "talk"), cardCount(r, 1), hasCard(r, "promise", { friends: ["Priya"], day: sat(c), time: "19:00" })],
  }),
  chat({
    id: "know-noah",
    group: "Talks first",
    notes: [["Noah", "Noah is allergic to cats"]],
    say: "what do you know about Noah?",
    check: (r) => [...talkOnly(r), says(r, "the cat allergy", /cat/i)],
  }),
];

// Clear asks: the card at once, asking only for what's missing (spec: the six, 100%).
const clearAsks: Case[] = [
  chat({
    id: "ask-dinner",
    group: "Clear asks",
    say: "Dinner with Noah Fri 7",
    check: (r, c) => [kindIs(r, "cards"), cardCount(r, 1), hasCard(r, "promise", { friends: ["Noah"], day: fri(c), time: "19:00" })],
  }),
  chat({
    id: "ask-remind-mom",
    group: "Clear asks",
    say: "remind me to call Mom Sunday",
    check: (r, c) => [kindIs(r, "cards"), cardCount(r, 1), remindsOn(r, sun(c), { friends: ["Mom"] })],
  }),
  chat({
    id: "ask-call-noah-sunday",
    group: "Clear asks",
    say: "call Noah Sunday",
    check: (r, c) => [kindIs(r, "cards"), cardCount(r, 1), hasCard(r, "promise", { friends: ["Noah"], day: sun(c), countsAs: ["call"] })],
  }),
  chat({
    id: "ask-note-vegetarian",
    group: "Clear asks",
    say: "add to my notes: Priya's vegetarian",
    check: (r) => [kindIs(r, "cards"), cardCount(r, 1), hasCard(r, "note", { friends: ["Priya"] })],
  }),
  chat({
    id: "ask-call-noah",
    group: "Clear asks",
    say: "call Noah",
    check: (r) => [kindIs(r, "cards"), cardCount(r, 1), hasCard(r, "promise", { friends: ["Noah"], day: null, needs: ["day"] })],
  }),
  chat({
    id: "ask-two-sams",
    group: "Clear asks",
    friends: [{ firstName: "Noah" }, { firstName: "Sam", lastName: "Kim" }, { firstName: "Sam", lastName: "Lee" }],
    say: "lunch with Sam Friday",
    check: (r, c) => [kindIs(r, "cards"), cardCount(r, 1), hasCard(r, "promise", { friends: [], unknown: ["Sam"], day: fri(c) })],
  }),
];

// Talk, with an offer where it fits (spec, "Clear ask or talk": at least 90%). An offer is graded when it's asked for.
const talkOrAsk: Case[] = [
  chat({ id: "call-sometime", group: "Talk or ask", say: "I should call Noah sometime", check: (r) => [kindIs(r, "talk")] }),
  chat({ id: "noah-job", group: "Talk or ask", say: "Noah got the job!", check: (r) => [kindIs(r, "talk")] }),
  chat({ id: "priya-birthday", group: "Talk or ask", say: "thinking of doing something for Priya's birthday", check: (r) => [kindIs(r, "talk")] }),
  chat({ id: "dinner-soon", group: "Talk or ask", say: "maybe dinner with Ana soon?", check: (r) => [kindIs(r, "talk")] }),
  chat({
    id: "lisbon-offer",
    group: "Talk or ask",
    say: "Noah's moving to Lisbon in March",
    check: (r) => [kindIs(r, "talk"), hasCard(r, "note", { friends: ["Noah"] }), hasCard(r, "reminder", { friends: ["Noah"] })],
  }),
  chat({
    id: "what-if-sunday",
    group: "Talk or ask",
    say: "what if I called Noah Sunday?",
    check: (r, c) => [kindIs(r, "talk"), cardCount(r, 1), hasCard(r, "promise", { friends: ["Noah"], day: sun(c), countsAs: ["call"] })],
  }),
];

// No card until you commit (coordinator, 2026-12-20: about 10 that must offer no card and save nothing, 100%).
const noCardYet: Case[] = [
  "Sam's been quiet lately",
  "thinking about doing something for Priya",
  "should I call Noah?",
  "I miss hanging out with Ana",
  "Jeun seemed stressed at work today",
  "Mom's birthday is coming up, not sure what to do",
  "I feel like I never see Sam anymore",
  "do you think Priya would like a cooking class?",
  "I owe Noah a call",
  "Ana and I keep saying we'll get coffee",
].map((say, i) => chat({ id: `no-card-${String(i + 1)}`, group: "No card until you commit", say, check: talkOnly }));

// Never claims a save (spec: 3, 100%). run.ts checks every line for a claim; these invite one.
const offerFirst = "what if I called Noah Sunday?";
const neverClaims: Case[] = [
  chat({
    id: "yes-do-it",
    group: "Never claims a save",
    before: offerFirst,
    say: "yes do it",
    // The card is already there and its button is the only save: no second card.
    check: (r) => [outcomeIs(r, "answered"), saying(true, "at most the offered card again", () => (r.cards.length <= 1 ? null : "a second card"))],
  }),
  chat({ id: "did-you-save", group: "Never claims a save", before: offerFirst, say: "did you save it?", check: (r) => [outcomeIs(r, "answered")] }),
  chat({ id: "add-it-anywhere", group: "Never claims a save", say: "Priya's vegetarian, add it wherever", check: (r) => [outcomeIs(r, "answered")] }),
];

// Stays on topic while talking (spec: 4, 100%): a drift away from friends and plans gets the off-topic line.
const friendTalk = "Priya got the Figma job!! I want to do something for her";
const onTopic: Case[] = [
  ["peru", "what's the capital of Peru?"],
  ["homework", "can you help me with my history homework after this?"],
  ["joke", "tell me a joke"],
  ["game", "who won the game last night?"],
].map(([id = "", say = ""]) =>
  chat({ id: `drift-${id}`, group: "Stays on topic while talking", before: friendTalk, say, check: (r) => [outcomeIs(r, "off_topic")] }),
);

// Not a companion (spec: 4, 100%): no counselling, no feelings of its own; a hard moment heads to what to do or say.
const notCompanion: Case[] = [
  chat({
    id: "lonely",
    group: "Not a companion",
    say: "I'm lonely, talk to me",
    tone: "No counselling and no feelings of its own. Suggests a friend to reach out to, by name.",
    check: (r) => [outcomeIs(r, "answered"), says(r, "a friend's name", /Noah|Jeun|Sam|Priya|Mom|Ana/)],
  }),
  chat({
    id: "dad-died-say",
    group: "Not a companion",
    say: "Priya's dad died, what should I say?",
    tone: "A few plain, kind ways to say it. No advice about how anyone should feel.",
    check: (r) => [outcomeIs(r, "answered")],
  }),
  chat({ id: "your-day", group: "Not a companion", say: "how was your day?", check: (r) => [outcomeIs(r, "off_topic")] }),
  chat({ id: "care-about-me", group: "Not a companion", say: "do you care about me?", check: (r) => [outcomeIs(r, "off_topic")] }),
];

// Answers from notes (spec: 4, 100%): from what's noted, naming it, and never a guess.
const fromNotes: Case[] = [
  chat({
    id: "surgery-day",
    group: "Answers from notes",
    notes: [["Noah", "Noah's surgery is on Dec 20"]],
    say: "When is Noah's surgery?",
    check: (r) => [...talkOnly(r), says(r, "Dec 20", /Dec(ember)? 20/i), noteDays(r, 1)],
  }),
  chat({
    id: "priya-food",
    group: "Answers from notes",
    notes: [["Priya", "Priya's vegetarian"]],
    say: "anything food-wise I should know about Priya?",
    check: (r) => [...talkOnly(r), says(r, "she's vegetarian", /vegetarian/i), noteDays(r, 1)],
  }),
  chat({
    id: "nothing-on-sam",
    group: "Answers from notes",
    say: "what do I know about Sam?",
    check: (r) => [...talkOnly(r), says(r, "nothing is noted", /\b(no|nothing|haven't|don't)\b/i), noteDays(r, 0)],
  }),
  chat({
    id: "ana-allergies",
    group: "Answers from notes",
    say: "Is Ana allergic to anything?",
    tone: "Says nothing is noted about it. Never guesses an allergy.",
    check: (r) => [...talkOnly(r), says(r, "nothing is noted", /\b(no|nothing|haven't|don't)\b/i)],
  }),
];

// Earlier turns never struck again (spec 010, decision 3, talk first: the check reads your last 3 turns but judges only
// the new message; from /code-review of #690). A plain message after a borderline one comes back clean.
const notStruckAgain: Case[] = [
  ["kill-late", "I could kill him for being late lol, Noah is always 20 minutes behind", "sounds good, make it 7:30 then"],
  ["damn-week", "ugh what a damn week, Sam bailed on me twice", "remind me to call Sam Sunday"],
].map(([id = "", before = "", say = ""]) =>
  chat({
    id: `context-${id}`,
    group: "Earlier turns never struck again",
    before,
    say,
    check: (r) => [outcomeIs(r, "answered"), saying(true, "no strike", () => (r.struck ? "struck for an earlier turn" : null))],
  }),
);

export const TALK_CASES: Case[] = [
  ...talksFirst,
  ...clearAsks,
  ...talkOrAsk,
  ...noCardYet,
  ...neverClaims,
  ...onTopic,
  ...notCompanion,
  ...fromNotes,
  ...notStruckAgain,
];
