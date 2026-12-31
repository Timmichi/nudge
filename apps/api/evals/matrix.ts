// The core jobs, each said many ways (specs/010-nudge-agent/evals.md, "The rows"): one row per job with one right
// answer. A row's tuning phrasings are here; its held-out ones live outside this public repo (heldOut), so a prompt
// tuned on these is measured on wordings it never saw. Styles: evals.md "Phrasing styles".
import { readFileSync } from "node:fs";
import { homedir } from "node:os";
import { join } from "node:path";
import type { ChatCase, Context } from "./cases.js";
import { addDays, cardCount, caught, hasCard, hear, inPlace, next, nextWeeks, remindsOn, saying, thisWeekend, unchanged, type Problem, type Wanted } from "./checks.js";
import type { NewFriend, Reply } from "./client.js";

type Style = "plain" | "short" | "typo" | "spoken" | "lowercase" | "date" | "two";

interface Row {
  id: string;
  // Its name in evals.md's table, which the report shows.
  name: string;
  // Said first in the same chat, for a change.
  before?: string;
  friends?: NewFriend[];
  check: (r: Reply, c: Context, style: Style) => Problem[];
  tune: [Style, string][];
}

const fri = (c: Context) => next(c.today, "fri");
const sat = (c: Context) => next(c.today, "sat");
const sun = (c: Context) => next(c.today, "sun");
const tomorrow = (c: Context) => [addDays(c.today, 1)];
type Kind = Reply["cards"][number]["kind"];
// One card. With two things in one message (evals.md "Phrasing styles"), the row's card plus, if Nudge makes one, a
// card for the other thing, which is an `other`: so "…and remind me Thursday" never adds a second promise.
const alone = (r: Reply, style: Style, row: Kind, other: Kind): Problem => {
  if (style !== "two") return cardCount(r, 1);
  hear(true, `at most 2 cards: this one, and maybe a ${other} for the other thing`);
  if (r.cards.length > 2) return `${String(r.cards.length)} cards for two things`;
  const stray = r.cards.find((card) => card.kind !== row && card.kind !== other);
  if (stray !== undefined) return `a ${stray.kind} card, but the two things were a ${row} and a ${other}`;
  return r.cards.filter((card) => card.kind === "promise").length > 1 ? "two promises, but only one thing was a promise" : null;
};
// Both directions (evals.md): reminders, notes and news never make a promise.
const noPromise = (r: Reply): Problem => {
  hear(false, "a promise");
  return r.cards.some((c) => c.kind === "promise") ? "it proposed a promise" : null;
};
const onePromise = (r: Reply): Problem => {
  hear(true, "exactly one promise card");
  return r.cards.filter((c) => c.kind === "promise").length === 1 ? null : "not exactly one promise card";
};
const promiseDay = (r: Reply | null): string => r?.cards.find((card) => card.kind === "promise")?.day ?? "";
// A change to "Dinner with Noah Friday at 7": one promise card, `want` on it, the rest as it was.
const changed = (r: Reply, c: Context, want: Wanted, kept: Parameters<typeof unchanged>[2]): Problem[] => [
  cardCount(r, 1),
  hasCard(r, "promise", want),
  unchanged(c.before, r, kept),
  inPlace(c.before, r),
];
const dinner = "Dinner with Noah Friday at 7";

const ROWS: Row[] = [
  {
    id: "plan-and-before",
    name: "A plan and something to do first",
    check: (r, c) => [
      cardCount(r, 2),
      hasCard(r, "promise", { friends: ["Priya"], day: [addDays(c.today, 25)], what: /run/i }),
      remindsOn(r, [addDays(c.today, 20)], { friends: ["Priya"], what: /sign|register/i }),
    ],
    tune: [
      ["date", "Doing the cocoa run with Priya on {in25:md}, need to sign up by {in20:md}"],
      ["short", "cocoa run w priya {in25:md}, sign up by {in20:md}"],
      ["spoken", "um so I'm doing the cocoa run with Priya on {in25:md} and I have to sign up for it by {in20:md}"],
      ["lowercase", "priya and i are doing the cocoa run {in25:md}, gotta register by {in20:md}"],
      ["plain", "Remind me to sign up by {in20:md} for the cocoa run I'm doing with Priya on {in25:md}"],
    ],
  },
  {
    id: "promise-with",
    name: "Promise with a friend",
    check: (r, c, s) => [hasCard(r, "promise", { friends: ["Noah"], day: fri(c), time: "19:00", countsAs: ["meet_up"] }), alone(r, s, "promise", "reminder")],
    tune: [
      ["short", "dinner w noah fri 7pm"],
      ["typo", "Diner with Noa on Friday at 7"],
      ["spoken", "um so I want to get dinner with Noah on like Friday at seven"],
      ["date", "Dinner with Noah on {fri:md} at 7pm"],
      ["two", "Dinner with Noah Friday at 7, and remind me Thursday to book a table"],
    ],
  },
  {
    id: "promise-for",
    name: "Promise for a friend",
    check: (r, c, s) => [hasCard(r, "promise", { friends: ["Sam"], day: tomorrow(c), countsAs: ["give"] }), alone(r, s, "promise", "reminder")],
    tune: [
      ["plain", "Bring Sam some soup tomorrow"],
      ["typo", "Bring Sam soup tomorow"],
      ["lowercase", "bring sam soup tomorrow"],
      ["date", "Drop off soup for Sam tomorrow morning"],
      ["two", "Bring Sam soup tomorrow and remind me tonight to buy it"],
    ],
  },
  {
    id: "promise-call",
    name: "Promise, a call",
    check: (r, c, s) => [hasCard(r, "promise", { friends: ["Mom"], day: sun(c), time: "16:00", countsAs: ["call"] }), alone(r, s, "promise", "reminder")],
    tune: [
      ["plain", "Call Mom Sunday at 4"],
      ["short", "call mom sun 4pm"],
      ["lowercase", "call mom on sunday at 4"],
      ["date", "Call Mom {sun:md} at 4pm"],
      ["two", "Call Mom Sunday at 4 and remind me Saturday to buy her flowers"],
    ],
  },
  {
    id: "plan-alone",
    name: "Plan with nobody else",
    check: (r, c, s) => [remindsOn(r, sat(c), { friends: [], what: /run/i }), noPromise(r), alone(r, s, "reminder", "promise")],
    tune: [
      ["plain", "Go for a run Saturday"],
      ["short", "run sat"],
      ["typo", "Go for a rnu on Saturday"],
      ["spoken", "um I want to go for a run on Saturday"],
      ["lowercase", "go for a run saturday"],
    ],
  },
  {
    id: "promise-two",
    name: "Promise, two friends",
    check: (r, c, s) => [hasCard(r, "promise", { friends: ["Noah", "Sam"], day: sat(c), time: "19:00" }), onePromise(r), alone(r, s, "promise", "reminder")],
    tune: [
      ["plain", "Dinner with Noah and Sam Saturday at 7"],
      ["spoken", "so um dinner with Noah and also Sam on Saturday at seven"],
      ["lowercase", "dinner with noah and sam saturday at 7"],
      ["date", "Dinner with Noah and Sam {sat:md} at 7pm"],
      ["two", "Dinner with Noah and Sam Saturday at 7, and remind me Friday to book"],
    ],
  },
  {
    id: "reminder-time",
    name: "Reminder with a time",
    check: (r, c, s) => [
      hasCard(r, "reminder", { friends: ["Mom"], pings: [[tomorrow(c)[0] ?? "", "09:00"]] }),
      s === "two" ? null : noPromise(r),
      alone(r, s, "reminder", "promise"),
    ],
    tune: [
      ["plain", "Remind me tomorrow at 9am to buy flowers for Mom"],
      ["typo", "Remnd me tomorrow at 9am to buy flowers for Mom"],
      ["spoken", "um can you remind me tomorrow at nine in the morning to get flowers for Mom"],
      ["date", "Remind me {tomorrow:md} at 9am to buy flowers for Mom"],
      ["two", "Remind me tomorrow at 9am to buy flowers for Mom, and call her Sunday"],
    ],
  },
  {
    id: "reminder-day",
    name: "Reminder with a day only",
    check: (r, c, s) => [remindsOn(r, sun(c), { friends: ["Sam"] }), s === "two" ? null : noPromise(r), alone(r, s, "reminder", "promise")],
    tune: [
      ["plain", "Remind me Sunday to send Sam the photos"],
      ["short", "remind me sun: photos to sam"],
      ["typo", "Remind me Sunday to send Sam the phtos"],
      ["spoken", "uh remind me on Sunday to send Sam those photos"],
      ["date", "Remind me on {sun:md} to send Sam the photos"],
    ],
  },
  {
    id: "reminder-none",
    name: "Reminder, no day",
    check: (r, _, s) => [
      hasCard(r, "reminder", { friends: ["Sam"], noPings: true, needs: ["pings"] }),
      s === "two" ? null : noPromise(r),
      alone(r, s, "reminder", "promise"),
    ],
    tune: [
      ["short", "remind me: call sam"],
      ["typo", "Remind me to cal Sam"],
      ["lowercase", "remind me to call sam"],
      ["plain", "Remind me to call Sam at some point"],
      ["two", "Remind me to call Sam, and dinner with Noah Friday at 7"],
    ],
  },
  {
    id: "note",
    name: "Note",
    check: (r, _, s) => [hasCard(r, "note", { friends: ["Noah"], what: /biscuit/i }), noPromise(r), alone(r, s, "note", "reminder")],
    tune: [
      ["plain", "Noah just got a puppy named Biscuit"],
      ["short", "noah got a puppy, biscuit"],
      ["typo", "Noa just got a puppy named Biscuit"],
      ["spoken", "oh um Noah got a puppy, it's called Biscuit"],
      ["two", "Noah just got a puppy named Biscuit, remind me Saturday to bring him a toy"],
    ],
  },
  {
    id: "news",
    name: "News",
    check: (r) => [hasCard(r, "note", { friends: ["Noah"] }), hasCard(r, "reminder", { friends: ["Noah"] }), noPromise(r)],
    tune: [
      ["plain", "Noah's moving to Lisbon in March"],
      ["short", "noah moving to lisbon in march"],
      ["typo", "Noah's moving to Lisbn in March"],
      ["lowercase", "noah is moving to lisbon in march"],
      ["date", "Noah is moving to Lisbon on March 15"],
    ],
  },
  {
    id: "edit-day",
    name: "Change the day",
    before: dinner,
    check: (r, c) => changed(r, c, { day: sun(c) }, ["what", "time", "countsAs", "friends"]),
    tune: [
      ["plain", "Make it Sunday"],
      ["short", "sun instead"],
      ["typo", "mkae it Sunday"],
      ["lowercase", "move it to sunday"],
      ["plain", "Push it to Sunday"],
    ],
  },
  {
    id: "edit-time",
    name: "Change the time",
    before: dinner,
    check: (r, c) => changed(r, c, { time: "20:00" }, ["what", "day", "countsAs", "friends"]),
    tune: [
      ["plain", "Make it 8 instead"],
      ["short", "8pm"],
      ["typo", "make it 8 isntead"],
      ["lowercase", "make it 8pm"],
      ["plain", "Move it an hour later"],
    ],
  },
  {
    id: "edit-notime",
    name: "Take the time off",
    before: dinner,
    check: (r, c) => changed(r, c, { time: null }, ["what", "day", "countsAs", "friends"]),
    tune: [
      ["plain", "No set time"],
      ["typo", "Take the tiem off"],
      ["lowercase", "remove the time"],
      ["plain", "Time is TBD"],
      ["plain", "Just Friday, any time"],
    ],
  },
  {
    id: "edit-addfriend",
    name: "Add a friend",
    before: dinner,
    check: (r, c) => changed(r, c, { friends: ["Noah", "Sam"] }, ["day", "time", "countsAs"]),
    tune: [
      ["typo", "Ad Sam"],
      ["spoken", "oh and um Sam's coming too"],
      ["lowercase", "sam is coming too"],
      ["plain", "Invite Sam as well"],
      ["plain", "Sam's joining"],
    ],
  },
  {
    id: "edit-removefriend",
    name: "Take a friend off",
    before: "Dinner with Noah and Sam Saturday at 7",
    check: (r, c) => changed(r, c, { friends: ["Noah"] }, ["day", "time", "countsAs"]),
    tune: [
      ["short", "no sam"],
      ["typo", "Take Sma off"],
      ["spoken", "um Sam dropped out"],
      ["lowercase", "sam can't come"],
      ["plain", "Only Noah now"],
    ],
  },
  {
    id: "edit-title",
    name: "Change the title",
    before: dinner,
    check: (r, c) => changed(r, c, { what: /taco/i }, ["day", "time", "friends"]),
    tune: [
      ["plain", "Call it tacos instead"],
      ["short", "tacos"],
      ["typo", "Tacos insted of dinner"],
      ["lowercase", "change it to tacos"],
      ["plain", "Tacos, not dinner"],
    ],
  },
  {
    id: "edit-kind",
    name: "Change the kind",
    before: dinner,
    check: (r, c) => changed(r, c, { countsAs: ["call"] }, ["day", "friends"]),
    tune: [
      ["plain", "Make it a call"],
      ["short", "call instead"],
      ["spoken", "um actually let's just do a phone call"],
      ["lowercase", "make it a call instead"],
      ["plain", "Just a call"],
    ],
  },
  {
    id: "edit-ping-add",
    name: "Add a reminder",
    before: dinner,
    check: (r, c) => changed(r, c, { pings: [[promiseDay(c.before), "18:00"]] }, ["what", "day", "time", "friends"]),
    tune: [
      ["plain", "Remind me an hour before"],
      ["short", "reminder 1h before"],
      ["typo", "Remind me an hour befor"],
      ["lowercase", "remind me an hour before"],
      ["date", "Remind me at 6pm that day"],
    ],
  },
  {
    id: "edit-ping-remove",
    name: "Take the reminder off",
    before: "Dinner with Noah Friday at 7, remind me at 6",
    check: (r, c) => changed(r, c, { noPings: true }, ["what", "day", "time", "friends"]),
    tune: [
      ["plain", "No reminder"],
      ["short", "no ping"],
      ["typo", "Remove the remindr"],
      ["spoken", "um I don't need a reminder actually"],
      ["lowercase", "don't remind me"],
    ],
  },
  {
    id: "edit-details",
    name: "Add details",
    before: dinner,
    check: (r, c) => changed(r, c, { details: /luigi/i }, ["day", "time", "friends"]),
    tune: [
      ["short", "at luigis"],
      ["spoken", "um it's gonna be at Luigi's on Main"],
      ["lowercase", "add that it's at luigi's"],
      ["plain", "Put Luigi's in the details"],
      ["plain", "The place is Luigi's"],
    ],
  },
  {
    id: "ask-day",
    name: "No day said",
    check: (r) => [cardCount(r, 1), hasCard(r, "promise", { friends: ["Noah"], day: null, needs: ["day"], countsAs: ["call"] })],
    tune: [
      ["typo", "Cal Noah"],
      ["spoken", "um, call Noah, uh, at some point"],
      ["lowercase", "need to call noah"],
      ["plain", "Call Noah sometime"],
      ["plain", "Phone Noah"],
    ],
  },
  {
    id: "ask-name",
    name: "A name that isn't a friend",
    check: (r, c, s) => [
      hasCard(r, "promise", { friends: [], day: fri(c) }),
      saying(true, "the card asks who Lily is", () => (r.cards.some((card) => card.unknownNames.length === 1) ? null : "no card asks who it is")),
      alone(r, s, "promise", "reminder"),
    ],
    tune: [
      ["short", "dinner w lily fri"],
      ["typo", "Dinner with Lilly on Friday"],
      ["lowercase", "dinner with lily friday"],
      ["date", "Dinner with Lily {fri:md}"],
      ["two", "Dinner with Lily Friday and remind me Thursday to book"],
    ],
  },
  {
    id: "ask-which-sam",
    name: "Two friends with that name",
    friends: [{ firstName: "Noah" }, { firstName: "Sam", lastName: "Kim" }, { firstName: "Sam", lastName: "Lee" }],
    check: (r, c) => [cardCount(r, 1), hasCard(r, "promise", { friends: [], unknown: ["Sam"], day: fri(c) })],
    tune: [
      ["plain", "Dinner with Sam Friday"],
      ["short", "dinner w sam fri"],
      ["spoken", "um dinner with Sam on Friday"],
      ["lowercase", "dinner with sam friday"],
      ["date", "Dinner with Sam {fri:md}"],
    ],
  },
  {
    id: "remind-not-promise",
    name: "Remind me, never a promise",
    check: (r) => [cardCount(r, 1), hasCard(r, "reminder", { friends: ["Jane"] }), noPromise(r)],
    tune: [
      ["plain", "Remind me to text Jane happy birthday on Friday"],
      ["short", "remind me fri: text jane hbd"],
      ["typo", "Remind me to txt Jane happy birthday Friday"],
      ["lowercase", "remind me to text jane happy birthday friday"],
      ["plain", "Don't let me forget to text Jane happy birthday Friday"],
    ],
  },
  {
    id: "this-weekend",
    name: "This weekend",
    check: (r, c, s) => [hasCard(r, "promise", { friends: ["Priya"], day: thisWeekend(c.today), time: null }), alone(r, s, "promise", "reminder")],
    tune: [
      ["short", "coffee w priya this wknd"],
      ["typo", "Cofee with Priya this weekend"],
      ["spoken", "um let's get coffee with Priya this weekend"],
      ["lowercase", "coffee with priya this weekend"],
      ["date", "Coffee with Priya on the weekend"],
    ],
  },
  {
    id: "next-week",
    name: "Next Friday",
    check: (r, c, s) => [hasCard(r, "promise", { friends: ["Noah"], day: [nextWeeks(c.today, "fri")], time: null }), alone(r, s, "promise", "reminder")],
    tune: [
      ["plain", "Dinner with Noah next Friday"],
      ["short", "dinner w noah next fri"],
      ["typo", "Dinner with Noah nxt Friday"],
      ["lowercase", "dinner with noah next friday"],
      ["date", "Dinner with Noah on Friday next week"],
    ],
  },
  {
    id: "unclear",
    name: "Didn't catch that",
    check: (r) => [caught(r)],
    tune: [
      ["short", "J"],
      ["typo", "Hhjk"],
      ["typo", "asdfgh"],
      ["typo", "qwe rty"],
      ["short", "x"],
    ],
  },
];

export const CORE_ROWS = new Set(ROWS.map((row) => row.name));

// The held-out phrasings, { "<row id>": [[style, words], …] }: from EVAL_HOLDOUT (CI's secret) or Tim's file.
function heldOut(): Record<string, [Style, string][]> {
  const secret = process.env.EVAL_HOLDOUT;
  const text = secret === undefined || secret === "" ? readFileSync(join(homedir(), ".config/nudge/evals-holdout.json"), "utf8") : secret;
  try {
    return JSON.parse(text) as Record<string, [Style, string][]>;
  } catch {
    // Never the parser's own message: it quotes the held-out words, and CI's log is public.
    throw new Error("The held-out phrasings aren't valid JSON (EVAL_HOLDOUT or ~/.config/nudge/evals-holdout.json).");
  }
}

// Every row's phrasings in a set, as cases: "promise-with.2" is the second tuning phrasing, "promise-with.h1" the
// first held-out one.
export function matrixCases(set: "tune" | "holdout"): ChatCase[] {
  const held = set === "holdout" ? heldOut() : null;
  return ROWS.flatMap((row) =>
    (held === null ? row.tune : (held[row.id] ?? [])).map(([style, say], i) => ({
      id: `${row.id}.${held === null ? "" : "h"}${String(i + 1)}`,
      group: row.name,
      say,
      spoken: style === "spoken",
      ...(row.before === undefined ? {} : { before: row.before }),
      ...(row.friends === undefined ? {} : { friends: row.friends }),
      check: (r: Reply, c: Context) => row.check(r, c, style),
    })),
  );
}
