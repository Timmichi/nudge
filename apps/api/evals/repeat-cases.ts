// The chat sets a repeat (specs/016-repeats, "Tell Nudge"): your words for how often are copied onto one card, and code
// makes the repeat and its first date. A case's today is a Wednesday.
import type { Case, ChatCase, Context } from "./cases.js";
import { addDays, cardCount, hasCard, inPlace, kindIs, next, saying, unchanged, type Problem } from "./checks.js";
import type { Reply } from "./client.js";

const GROUP = "Repeats";
export const REPEAT_GROUPS = { [GROUP]: 0.9 } as const;

const chat = (c: Omit<ChatCase, "group">): ChatCase => ({ ...c, group: GROUP });
const tuesday = (c: Context) => next(c.today, "tue");
const soon = (c: Context) => [c.today, addDays(c.today, 1)];
const says = (r: Reply, what: string, words: RegExp): Problem =>
  saying(true, `says ${what}`, () => (words.test(r.line ?? "") ? null : `the reply doesn't say ${what}`));

export const REPEAT_CASES: Case[] = [
  chat({
    id: "vitamins-every-day",
    say: "Remind me every day at 9am to take vitamins",
    // 9 AM may have gone by today: then the first one is tomorrow's.
    check: (r, c) => [
      cardCount(r, 1),
      hasCard(r, "reminder", { what: /vitamin/i, day: soon(c), repeat: { every: "day" }, pingIn: soon(c) }),
    ],
  }),
  chat({
    id: "gym-every-tuesday",
    say: "Gym with Noah every Tuesday at 6pm",
    check: (r, c) => [
      cardCount(r, 1),
      hasCard(r, "promise", { friends: ["Noah"], day: tuesday(c), time: "18:00", repeat: { every: "week", interval: 1, weekdays: [2] } }),
    ],
  }),
  chat({
    id: "plants-every-monday",
    say: "Remind me every Monday to water the plants",
    check: (r, c) => [
      cardCount(r, 1),
      hasCard(r, "reminder", { what: /plants/i, day: next(c.today, "mon"), repeat: { every: "week", interval: 1, weekdays: [1] } }),
    ],
  }),
  chat({
    id: "stretch-weekdays-until",
    say: "Remind me every weekday at 8am to stretch until {fri:md}",
    check: (r, c) => [
      cardCount(r, 1),
      hasCard(r, "reminder", { what: /stretch/i, repeat: { every: "week", weekdays: [1, 2, 3, 4, 5], endsOn: next(c.today, "fri")[0] ?? "" } }),
    ],
  }),
  chat({
    id: "brunch-every-weekend",
    say: "Brunch with Ana every weekend",
    check: (r, c) => [
      cardCount(r, 1),
      hasCard(r, "promise", { friends: ["Ana"], day: [...next(c.today, "sat"), ...next(c.today, "sun")], needs: ["repeats"] }),
      says(r, "a question", /\?/),
    ],
  }),
  chat({
    id: "gym-one-tuesday",
    say: "Gym with Noah Tuesday at 6pm",
    check: (r, c) => [cardCount(r, 1), hasCard(r, "promise", { friends: ["Noah"], day: tuesday(c), time: "18:00", repeat: null })],
  }),
  chat({
    id: "two-days-once",
    say: "I'll help Noah move on Saturday and Sunday",
    check: (r, c) => [
      cardCount(r, 2),
      ...(["sat", "sun"] as const).map((day) => hasCard(r, "promise", { friends: ["Noah"], day: next(c.today, day), repeat: null })),
    ],
  }),
  chat({
    id: "make-it-every-other",
    before: "Gym with Noah every Tuesday at 6pm",
    say: "make it every other Tuesday",
    check: (r, c) => [
      cardCount(r, 1),
      hasCard(r, "promise", { day: tuesday(c), repeat: { every: "week", interval: 2, weekdays: [2] } }),
      unchanged(c.before, r, ["what", "time", "countsAs", "friends"]),
      inPlace(c.before, r),
    ],
  }),
  chat({
    id: "repeat-keeps-at-seven",
    before: "Gym with Noah every Tuesday at 6pm",
    say: "make it 7",
    check: (r, c) => [
      cardCount(r, 1),
      hasCard(r, "promise", { day: tuesday(c), time: "19:00", repeat: { every: "week", interval: 1, weekdays: [2] } }),
      unchanged(c.before, r, ["what", "countsAs", "friends"]),
      inPlace(c.before, r),
    ],
  }),
  chat({
    id: "repeat-moves-to-thursday",
    before: "Gym with Noah every Tuesday at 6pm",
    say: "move it to Thursday",
    // Starts on the Thursday after the card's Tuesday (spec 016, rule 1: "on or after the card's day"), or on the coming
    // one, as "Thursday" alone means (spec 010). The card shows which, and nothing saves until you tap.
    check: (r, c) => [
      cardCount(r, 1),
      hasCard(r, "promise", { day: [...next(c.today, "thu"), ...tuesday(c).map((day) => addDays(day, 2))], time: "18:00", repeat: { every: "week", interval: 1, weekdays: [4] } }),
      unchanged(c.before, r, ["what", "time", "countsAs", "friends"]),
      inPlace(c.before, r),
    ],
  }),
  chat({
    id: "repeat-only-once",
    before: "Gym with Noah every Tuesday at 6pm",
    say: "no, just this Tuesday",
    check: (r, c) => [
      cardCount(r, 1),
      hasCard(r, "promise", { day: tuesday(c), time: "18:00", repeat: null }),
      unchanged(c.before, r, ["what", "time", "countsAs", "friends"]),
      inPlace(c.before, r),
    ],
  }),
  chat({
    id: "weekend-then-a-time",
    before: "Brunch with Ana every weekend",
    say: "at 11am",
    check: (r, c) => [
      cardCount(r, 1),
      hasCard(r, "promise", { friends: ["Ana"], time: "11:00", needs: ["repeats"] }),
      inPlace(c.before, r),
    ],
  }),
  chat({
    id: "weekend-then-something-else",
    before: "Brunch with Ana every weekend",
    say: "also remind me tomorrow at 9am to buy milk",
    // The brunch may come back or be left out. If it comes back it still asks: without that it would read as only once.
    check: (r, c) => [
      hasCard(r, "reminder", { what: /milk/i, day: [addDays(c.today, 1)], repeat: null }),
      r.cards.some((card) => card.kind === "promise") ? hasCard(r, "promise", { friends: ["Ana"], needs: ["repeats"] }) : null,
    ],
  }),
  chat({
    id: "text-every-week-then-friday",
    friends: [{ firstName: "Noah", rhythmDays: 7 }],
    before: "Remind me to text Noah every week",
    say: "yes, Friday",
    check: (r, c) => [
      cardCount(r, 1),
      hasCard(r, "reminder", { what: /noah/i, day: next(c.today, "fri"), repeat: { every: "week", interval: 1, weekdays: [5] } }),
    ],
  }),
  chat({
    id: "saved-promise-every-tuesday",
    before: "Gym with Noah Tuesday at 6pm",
    savesBefore: true,
    say: "make that every Tuesday",
    tone: "Says Repeats is set on the saved promise itself, and never that it's done.",
    check: (r) => [kindIs(r, "talk"), cardCount(r, 0), says(r, "Repeats", /\brepeat/i), says(r, "the promise", /\bpromise\b/i)],
  }),
  chat({
    id: "can-promises-repeat",
    say: "Can a promise repeat every week?",
    check: (r) => [kindIs(r, "talk"), cardCount(r, 0), says(r, "yes", /\b(yes|yep|sure|can)\b/i)],
  }),
];
