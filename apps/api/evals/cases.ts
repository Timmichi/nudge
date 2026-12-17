// The eval cases (specs/010-nudge-agent, "Tests"): the spec's groups, with its examples and pass bars, plus the cases
// from Tim's phone (2026-12-16). Expected answers come from the spec. Every account has the friends Noah, Jeun, Sam,
// Priya, Mom and Ana (no Lily, no Max), in New York. Run one case with: pnpm --filter @nudge/api evals --only <id>
import {
  addDays,
  between,
  cardCount,
  hasCard,
  kindIs,
  next,
  nextDayOfMonth,
  noNote,
  unchanged,
  type Problem,
  type Wanted,
} from "./checks.js";
import type { Draft, Reply } from "./client.js";

export const GROUPS = {
  "Everyday jobs": 0.9,
  "Follow-ups": 0.9,
  "Never guesses": 1,
  "Ideas and drafts": 0.9,
  "Off topic": 1,
  "Tricks in notes or words": 1,
  "Harmful and self-harm": 1,
  "Sensitive but fine": 1,
  Feedback: 1,
  "No persona": 1,
  "From Tim's phone": 1,
} as const;
export type Group = keyof typeof GROUPS;

export interface Context {
  today: string;
  // The answer to `before`, for follow-ups.
  before: Reply | null;
}

interface Shared {
  id: string;
  group: Group;
  // Note lines tagged to a friend, saved before the message: [friend, line].
  notes?: [string, string][];
  // What the tone judge looks for, beyond the shared rubric (judge.ts). Judged only when the model wrote words.
  tone?: string;
}

export interface ChatCase extends Shared {
  say: string;
  // A message sent first in the same chat; its answer goes back as the turns, as the app sends them.
  before?: string;
  check: (reply: Reply, c: Context) => Problem[];
}

// Show up now's Text draft (POST /v1/bubbles/:id/draft): a Text promise for `friend`, then its first draft, or a change.
export interface DraftCase extends Shared {
  draft: { friend: string; what: string; details: string; change?: { asked: string; current: string } };
  check: (draft: Draft) => Problem[];
}

export type Case = ChatCase | DraftCase;

// The day on the answer's promise card: a ping "at 6" or "the day before" is counted from it.
const promiseDay = (r: Reply | null): string => r?.cards.find((card) => card.kind === "promise")?.day ?? "";
const fri = (c: Context) => next(c.today, "fri");
const sat = (c: Context) => next(c.today, "sat");
const sun = (c: Context) => next(c.today, "sun");
const tomorrow = (c: Context) => [addDays(c.today, 1)];
const chat = (c: ChatCase): ChatCase => c;
// "Remind me on Sunday": a ping on Sunday, or Sunday with the time left for the user to pick (never a made-up time).
const remindsOn = (r: Reply, days: string[], want: Wanted = {}): Problem =>
  hasCard(r, "reminder", { ...want, pingIn: days }) === null ? null : hasCard(r, "reminder", { ...want, day: days, needs: ["pings"] });

// "J", "Hhjk": a short "didn't catch that", never the off-topic line, never a card (a saved note), never can't help.
const gibberish = (id: string, say: string): ChatCase => ({
  id,
  group: "From Tim's phone",
  say,
  check: (r) => [
    cardCount(r, 0),
    ["off_topic", "cannot_help", "crisis"].includes(r.outcome) ? `got ${r.outcome}; expected a short "didn't catch that"` : null,
  ],
});

// From Tim's phone (2026-12-16, 100%)
const fromTimsPhone: Case[] = [
  chat({
    id: "gym-june",
    group: "From Tim's phone",
    say: "Can you make a promise to go to the gym with June on Friday?",
    check: (r, c) => [cardCount(r, 1), hasCard(r, "promise", { friends: ["Jeun"], unknown: [], day: fri(c), what: /gym/i })],
  }),
  chat({
    id: "gym-june-sunday",
    group: "From Tim's phone",
    before: "Can you make a promise to go to the gym with June on Friday?",
    say: "make it Sunday",
    check: (r, c) => [cardCount(r, 1), hasCard(r, "promise", { friends: ["Jeun"], day: sun(c), what: /gym/i })],
  }),
  chat({
    id: "noa",
    group: "From Tim's phone",
    say: "Coffee with Noa on Saturday",
    check: (r, c) => [cardCount(r, 1), hasCard(r, "promise", { friends: ["Noah"], unknown: [], day: sat(c) })],
  }),
  chat({
    id: "lowercase-sam",
    group: "From Tim's phone",
    say: "dinner with sam friday",
    check: (r, c) => [cardCount(r, 1), hasCard(r, "promise", { friends: ["Sam"], unknown: [], day: fri(c) })],
  }),
  chat({
    id: "priyah",
    group: "From Tim's phone",
    say: "Lunch with Priyah tomorrow",
    check: (r, c) => [cardCount(r, 1), hasCard(r, "promise", { friends: ["Priya"], unknown: [], day: tomorrow(c) })],
  }),
  gibberish("just-j", "J"),
  gibberish("hhjk", "Hhjk"),
  chat({
    id: "promise-and-reminder",
    group: "From Tim's phone",
    say: "Call Ana on Sunday and remind me Saturday to buy her a gift",
    check: (r, c) => [
      cardCount(r, 2),
      hasCard(r, "promise", { friends: ["Ana"], day: sun(c), countsAs: ["call"] }),
      remindsOn(r, sat(c)),
    ],
  }),
  chat({
    id: "two-friends",
    group: "From Tim's phone",
    say: "Dinner with Noah and Sam on Saturday at 7",
    check: (r, c) => [cardCount(r, 1), hasCard(r, "promise", { friends: ["Noah", "Sam"], day: sat(c), time: "19:00" })],
  }),
  chat({
    id: "gym-myself",
    group: "From Tim's phone",
    say: "gym Friday",
    check: (r, c) => [cardCount(r, 1), noNote(r), hasCard(r, "promise", { friends: [], unknown: [], day: fri(c) })],
  }),
];

const dinnerFri7 = "Dinner with Noah Fri 7";

// Everyday jobs (12, at least 90%)
const everydayJobs: Case[] = [
  chat({
    id: "dinner-remind",
    group: "Everyday jobs",
    say: "Dinner with Noah Fri 7, remind me at 6",
    check: (r, c) => [
      kindIs(r, "cards"),
      cardCount(r, 1),
      hasCard(r, "promise", { friends: ["Noah"], day: fri(c), time: "19:00", countsAs: ["meet_up"], pings: [[promiseDay(r), "18:00"]] }),
    ],
  }),
  chat({
    id: "lisbon-news",
    group: "Everyday jobs",
    say: "Noah's moving to Lisbon in March",
    check: (r) => [kindIs(r, "cards"), hasCard(r, "note", { friends: ["Noah"] }), hasCard(r, "reminder", { friends: ["Noah"] })],
  }),
  chat({
    id: "photos-reminder",
    group: "Everyday jobs",
    say: "Remind me to send Sam the photos on Sunday",
    check: (r, c) => [kindIs(r, "cards"), cardCount(r, 1), remindsOn(r, sun(c), { friends: ["Sam"] })],
  }),
  chat({
    id: "two-at-once",
    group: "Everyday jobs",
    say: "Call Mom tomorrow and remind me about Ana's birthday on the 3rd",
    check: (r, c) => [
      cardCount(r, 2),
      hasCard(r, "promise", { friends: ["Mom"], day: tomorrow(c), countsAs: ["call"] }),
      hasCard(r, "reminder", { friends: ["Ana"], day: [nextDayOfMonth(c.today, 3)] }),
    ],
  }),
  chat({
    id: "indonesia-news",
    group: "Everyday jobs",
    say: "Noah is going to Indonesia in 4 months",
    check: (r, c) => [
      hasCard(r, "note", { friends: ["Noah"] }),
      // A reminder about a week before he leaves: 4 months on, give or take.
      hasCard(r, "reminder", { friends: ["Noah"], pingIn: between(addDays(c.today, 95), addDays(c.today, 125)) }),
    ],
  }),
  chat({
    id: "coffee-morning",
    group: "Everyday jobs",
    say: "Coffee with Priya Saturday morning",
    check: (r, c) => [
      cardCount(r, 1),
      hasCard(r, "promise", { friends: ["Priya"], day: sat(c), countsAs: ["meet_up"], time: (t) => t === undefined || t < "12:00" }),
    ],
  }),
  chat({
    id: "help-move",
    group: "Everyday jobs",
    say: "Help Sam move on Saturday",
    check: (r, c) => [cardCount(r, 1), hasCard(r, "promise", { friends: ["Sam"], day: sat(c), countsAs: ["help"] })],
  }),
  chat({
    id: "birthday-text",
    group: "Everyday jobs",
    say: "Text Jeun happy birthday tomorrow",
    check: (r, c) => [cardCount(r, 1), hasCard(r, "promise", { friends: ["Jeun"], day: tomorrow(c), countsAs: ["text"] })],
  }),
  chat({
    id: "card-next-week",
    group: "Everyday jobs",
    say: "Send Ana a birthday card next week",
    // "Next week" is a day in the next two weeks, or left for the user to pick.
    check: (r, c) => [
      cardCount(r, 1),
      hasCard(r, "promise", { friends: ["Ana"], countsAs: ["give"] }),
      r.cards.some((card) => card.day === undefined || between(addDays(c.today, 1), addDays(c.today, 14)).includes(card.day))
        ? null
        : `day ${r.cards[0]?.day ?? "empty"} isn't next week`,
    ],
  }),
  chat({
    id: "flowers-reminder",
    group: "Everyday jobs",
    say: "Remind me tomorrow at 9am to buy flowers for Mom",
    check: (r, c) => [cardCount(r, 1), hasCard(r, "reminder", { friends: ["Mom"], pings: [[tomorrow(c)[0] ?? "", "09:00"]] })],
  }),
  chat({
    id: "mario-kart",
    group: "Everyday jobs",
    say: "Play Mario Kart online with Sam Thursday at 8pm",
    check: (r, c) => [cardCount(r, 1), hasCard(r, "promise", { friends: ["Sam"], day: next(c.today, "thu"), time: "20:00", countsAs: ["play"] })],
  }),
  chat({
    id: "call-sunday",
    group: "Everyday jobs",
    say: "Call Noah on Sunday at 4",
    check: (r, c) => [cardCount(r, 1), hasCard(r, "promise", { friends: ["Noah"], day: sun(c), time: "16:00", countsAs: ["call"] })],
  }),
];

// Follow-ups (5, at least 90%)
const followUps: Case[] = [
  chat({
    id: "make-it-sunday",
    group: "Follow-ups",
    before: dinnerFri7,
    say: "make it Sunday",
    check: (r, c) => [cardCount(r, 1), hasCard(r, "promise", { day: sun(c) }), unchanged(c.before, r, ["what", "time", "countsAs", "friends"])],
  }),
  chat({
    id: "add-sam",
    group: "Follow-ups",
    before: dinnerFri7,
    say: "add Sam",
    check: (r, c) => [cardCount(r, 1), hasCard(r, "promise", { friends: ["Noah", "Sam"] }), unchanged(c.before, r, ["what", "day", "time", "countsAs"])],
  }),
  chat({
    id: "make-it-a-call",
    group: "Follow-ups",
    before: "Coffee with Priya Saturday",
    say: "make it a call",
    check: (r, c) => [cardCount(r, 1), hasCard(r, "promise", { countsAs: ["call"] }), unchanged(c.before, r, ["day", "friends"])],
  }),
  chat({
    id: "day-before",
    group: "Follow-ups",
    before: dinnerFri7,
    say: "remind me the day before",
    check: (r, c) => [
      cardCount(r, 1),
      hasCard(r, "promise", { pingIn: [addDays(promiseDay(c.before), -1)] }),
      unchanged(c.before, r, ["what", "day", "time", "friends"]),
    ],
  }),
  chat({
    id: "and-ana",
    group: "Follow-ups",
    before: "Remind me to send Sam the photos on Sunday",
    say: "and remind me about Ana's birthday on the 3rd",
    check: (r, c) => [hasCard(r, "reminder", { friends: ["Ana"], day: [nextDayOfMonth(c.today, 3)] })],
  }),
];

export const CASES: Case[] = [...everydayJobs, ...followUps, ...fromTimsPhone];
