// The core jobs, each said many ways (specs/010-nudge-agent/evals.md, "The rows"): one row per job with one right
// answer. A row's tuning phrasings are here; its held-out ones live outside this public repo (heldOut), so a prompt
// tuned on these is measured on wordings it never saw. Styles: evals.md "Phrasing styles".
import { readFileSync } from "node:fs";
import { homedir } from "node:os";
import { join } from "node:path";
import type { ChatCase, Context } from "./cases.js";
import { addDays, cardCount, hasCard, next, type Problem, type Wanted } from "./checks.js";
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
  if (r.cards.length > 2) return `${String(r.cards.length)} cards for two things`;
  const stray = r.cards.find((card) => card.kind !== row && card.kind !== other);
  if (stray !== undefined) return `a ${stray.kind} card, but the two things were a ${row} and a ${other}`;
  return r.cards.filter((card) => card.kind === "promise").length > 1 ? "two promises, but only one thing was a promise" : null;
};
// Both directions (evals.md): reminders, notes and news never make a promise.
const noPromise = (r: Reply): Problem => (r.cards.some((c) => c.kind === "promise") ? "it proposed a promise" : null);
const onePromise = (r: Reply): Problem => (r.cards.filter((c) => c.kind === "promise").length === 1 ? null : "not exactly one promise card");
// "Remind me Sunday": a ping on Sunday, or Sunday with the time left to pick (evals.md question 6).
const remindsOn = (r: Reply, days: string[], want: Wanted = {}): Problem =>
  hasCard(r, "reminder", { ...want, pingIn: days }) === null ? null : hasCard(r, "reminder", { ...want, day: days, needs: ["pings"] });

const ROWS: Row[] = [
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
    id: "promise-self",
    name: "Promise to yourself",
    check: (r, c, s) => [hasCard(r, "promise", { friends: [], unknown: [], day: sat(c), what: /run/i }), alone(r, s, "promise", "reminder")],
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
