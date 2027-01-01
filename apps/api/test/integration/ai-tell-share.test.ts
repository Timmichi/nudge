import { randomUUID } from "node:crypto";
import type { Message } from "@anthropic-ai/sdk/resources/messages";
import pg from "pg";
import { afterAll, beforeEach, describe, expect, it } from "vitest";
import type { Ai } from "../../src/modules/ai/nudges.js";
import { SCREEN_MAX_TOKENS } from "../../src/modules/ai/screen.js";
import { tell, type AboutFriend, type TellAsk } from "../../src/modules/ai/tell.js";
import { formAnswer } from "../support/tell-form.js";

// Spec 015 decision 22, "In the chat": Nudge's own words may use every note line, but an idea or a promise with
// friends on it is a draft for them, and code drops one that repeats a line its share keeps from them. Anthropic is
// faked, ai_calls is the real table. The calls happen in May 2033, which only this test uses and clears.
const pool = new pg.Pool({ connectionString: process.env.DATABASE_URL, max: 2 });
// Wed May 11 2033, 3 PM in New York.
const NOW = new Date("2033-05-11T19:00:00Z");
const SAM = randomUUID();
const PRIYA = randomUUID();

const clearMonth = () => pool.query("delete from ai_calls where created_at >= '2033-05-01' and created_at < '2033-06-01'");
beforeEach(clearMonth);
afterAll(async () => {
  await clearMonth();
  await pool.end();
});

async function newUser() {
  const id = randomUUID();
  await pool.query("insert into users (id, time_zone, agent_consent_at) values ($1, 'America/New_York', $2)", [id, NOW]);
  return { id, timeZone: "America/New_York" };
}
const results = async (userId: string) =>
  (await pool.query<{ result: string }>("select result from ai_calls where user_id = $1 and purpose = 'tell'", [userId])).rows.map((r) => r.result);

const message = (json: unknown): Message =>
  ({
    id: "msg_test",
    type: "message",
    role: "assistant",
    model: "claude-haiku-5-5",
    content: [{ type: "text", text: JSON.stringify(json), citations: null }],
    stop_reason: "end_turn",
    stop_sequence: null,
    usage: { input_tokens: 900, output_tokens: 200 },
  }) as Message;
// Anthropic, faked: the safety check passes and the message answers `answer`. Sentry, faked: what it was told.
function answering(answer: Parameters<typeof formAnswer>[0]) {
  const reported: string[] = [];
  const ai: Ai = {
    ask: (request) => Promise.resolve(message(request.max_tokens === SCREEN_MAX_TOKENS ? { harmful: false, self_harm: false } : formAnswer(answer))),
    report: (problem) => reported.push(problem),
  };
  return { ai, reported };
}

// Sam's lines: an allergy (open), a knee from last week (them, his until Jun 15), and two that are his alone to know.
const sam: AboutFriend = {
  id: SAM,
  shortName: "Sam",
  rhythm: null,
  recent: [],
  notes: [
    { written: "2033-05-04", text: "Sam tore his ACL playing soccer, surgery Friday", on: null, fact: false, reach: { to: "friend", until: "2033-06-15" } },
    { written: "2033-04-20", text: "Sam has a peanut allergy", on: null, fact: false, reach: { to: "anyone" } },
    { written: "2033-04-02", text: "Sam told me he's been on Lexapro since March", on: null, fact: false, reach: { to: "you" } },
    { written: "2033-03-15", text: "Sam goes to church most Sundays", on: null, fact: false, reach: { to: "you" } },
  ],
  patterns: [],
};
const priya: AboutFriend = { id: PRIYA, shortName: "Priya", rhythm: null, recent: [], notes: [], patterns: [] };
const ask = (text: string, about: AboutFriend | null, alsoAbout: AboutFriend[] = []): TellAsk => ({
  text,
  spoken: false,
  // Sent as f1 and f2.
  friends: [
    { id: SAM, shortName: "Sam" },
    { id: PRIYA, shortName: "Priya" },
  ],
  today: "2033-05-11",
  date: "2033-05-11",
  time: "15:00",
  timeZone: "America/New_York",
  clock: NOW,
  pinned: null,
  turns: [],
  cards: [],
  about,
  alsoAbout,
  me: [],
  saved: [],
});
const idea = (text: string) => ({ text, countsAs: "text", friends: ["f1"] });
const plan = (details: string, friends: string[]) => ({
  kind: "promise",
  ref: "",
  what: "Dinner with Sam and Priya",
  details,
  day: "2033-05-20",
  dayAsDate: "2033-05-20",
  dayFromNote: 0,
  time: "",
  timeWords: "",
  friends: friends.map((ref) => ({ name: ref === "f1" ? "Sam" : "Priya", friend: ref, between: [] })),
  countsAs: "meet_up",
  pings: [],
  needed: [],
});

describe("a draft that repeats a note line it may not use", () => {
  // Break: a private line (a medication) let into a text to Sam, his other ideas lost with it, the line still counting 3,
  // or the drop left silent: nothing for Tim in Sentry.
  it("takes his Lexapro out of ideas for Sam, keeps the others, and says so in Sentry", async () => {
    const user = await newUser();
    const ideas = [idea("Ask Sam about Lexapro"), idea("Send Sam a meme"), idea("Ask Sam to lunch")];
    const { ai, reported } = answering({ kind: "ideas", ideas });
    const told = await tell(ai, pool, user, ask("ideas for Sam", sam), randomUUID(), NOW);
    expect(JSON.stringify(told)).not.toContain("Lexapro");
    expect(told).toMatchObject({ line: "2 texts for Sam", answer: { ideas: [{ text: "Send Sam a meme" }, { text: "Ask Sam to lunch" }] } });
    expect(reported).toEqual(["A chat draft repeated a note line it may not use"]);
  });

  // The model answers "Give me some ideas" with no ideas at all when nobody is named (golden set #30). Break: that read
  // as a broken answer, so the chat says it can't help.
  it("asks who it's for when it gives no ideas and nobody is named", async () => {
    const told = await tell(answering({ kind: "ideas", ideas: [] }).ai, pool, await newUser(), ask("Give me some ideas", null), randomUUID(), NOW);
    expect(told).toMatchObject({ outcome: "answered", line: "Who's it for?", answer: { ideas: [] } });
  });

  // Break: an empty list of ideas shown when every one repeated a private line.
  it("can't help when every idea for Sam repeats one", async () => {
    const user = await newUser();
    const ideas = [idea("Ask Sam about Lexapro"), idea("Text Sam on his Lexapro"), idea("Toast to Lexapro with Sam")];
    expect(await tell(answering({ kind: "ideas", ideas }).ai, pool, user, ask("ideas for Sam", sam), randomUUID(), NOW)).toEqual({ outcome: "cannot_help" });
    expect(await results(user.id)).toEqual(["bad_answer"]);
  });

  // Spec 015 decision 22: What Nudge knows goes by the same rule. Break: facts left out of the check, so a private fact
  // in Nudge's words reaches Sam.
  it("drops a text for Sam that repeats a fact only you may know", async () => {
    const withFact: AboutFriend = { ...sam, notes: [...sam.notes, { written: "2033-04-02", text: "Sam is in therapy", on: null, fact: true, reach: { to: "you" } }] };
    const ideas = [idea("Ask Sam how therapy is"), idea("Send Sam a meme"), idea("Ask Sam to lunch")];
    const told = await tell(answering({ kind: "ideas", ideas }).ai, pool, await newUser(), ask("ideas for Sam", withFact), randomUUID(), NOW);
    expect(told).toMatchObject({ line: "2 texts for Sam", answer: { ideas: [{ text: "Send Sam a meme" }, { text: "Ask Sam to lunch" }] } });
  });

  // Break: Nudge's own words held to the drafts' rule, so "What do I know about Sam?" can't say it.
  it("lets Nudge's own words use every line", async () => {
    const user = await newUser();
    const words = "You noted Sam has been on Lexapro since March, and he goes to church most Sundays.";
    const { ai } = answering({ kind: "talk", talk: words, refs: [3, 4] });
    expect(await tell(ai, pool, user, ask("what do I know about Sam?", sam), randomUUID(), NOW)).toMatchObject({ outcome: "answered", line: words });
  });

  // From /code-review: help with a text comes as a message in quotes. Break: a private line in words for Sam to read, or
  // your own note quoted back to you taken for one.
  it("holds a message in quotes for Sam to the drafts' rule", async () => {
    const say = async (talk: string) => tell(answering({ kind: "talk", talk, refs: [] }).ai, pool, await newUser(), ask("help me text Sam", sam), randomUUID(), NOW);
    expect(await say('You could send: "Hey Sam, how are you finding the Lexapro?"')).toEqual({ outcome: "cannot_help" });
    expect(await say('You could send: "Hey Sam, how are you feeling after the surgery?"')).toMatchObject({ outcome: "answered" });
    expect(await say('You wrote "Sam told me he\'s been on Lexapro since March".')).toMatchObject({ outcome: "answered" });
  });

  // Break: a fresh knee kept from Sam himself, or let into a plan Priya is on too.
  it("lets a fresh knee into a text to Sam alone, never a plan with Priya", async () => {
    const ideas = [idea("Ask how the ACL surgery went"), idea("Send Sam a meme"), idea("Ask Sam to lunch")];
    const toSam = await tell(answering({ kind: "ideas", ideas }).ai, pool, await newUser(), ask("ideas for Sam", sam), randomUUID(), NOW);
    expect(toSam).toMatchObject({ outcome: "answered", answer: { kind: "ideas", ideas: [{ text: "Ask how the ACL surgery went" }, {}, {}] } });
    const group = answering({ kind: "cards", cards: [plan("Ask how the ACL surgery went", ["f1", "f2"])] });
    expect(await tell(group.ai, pool, await newUser(), ask("dinner with Sam and Priya Friday next week", null, [sam, priya]), randomUUID(), NOW)).toEqual({
      outcome: "cannot_help",
    });
  });

  // Break: an allergy (open) kept out of a group plan, or a religion line let into one.
  it("lets an allergy into a group plan, never a religion line", async () => {
    const message = "dinner with Sam and Priya Friday next week";
    const allergy = answering({ kind: "cards", cards: [plan("Pick a place with no peanuts, for Sam's peanut allergy", ["f1", "f2"])] });
    expect(await tell(allergy.ai, pool, await newUser(), ask(message, null, [sam, priya]), randomUUID(), NOW)).toMatchObject({ outcome: "answered" });
    const church = answering({ kind: "cards", cards: [plan("After church on Sunday, Sam's free", ["f1", "f2"])] });
    expect(await tell(church.ai, pool, await newUser(), ask(message, null, [sam, priya]), randomUUID(), NOW)).toEqual({ outcome: "cannot_help" });
  });

  // Break: an open card's words, which Nudge wrote, counted as yours, so "make it a plan with Sam and Priya" after
  // Nudge's reminder carries the private line into a group plan (from /code-review).
  it("never counts an open card's words as yours", async () => {
    const reminder = { ref: "r1", kind: "reminder" as const, what: "Ask Sam how the Lexapro is going", friendIds: [SAM], pings: [] };
    const group = answering({ kind: "cards", cards: [{ ...plan("Ask Sam how the Lexapro is going", ["f1", "f2"]), what: "Dinner with Sam and Priya" }] });
    const changed = { ...ask("make it dinner with Sam and Priya Friday next week", sam), cards: [reminder] };
    expect(await tell(group.ai, pool, await newUser(), changed, randomUUID(), NOW)).toEqual({ outcome: "cannot_help" });
    // Nor once it's saved.
    const saved = { ...changed, cards: [], turns: [{ from: "you" as const, text: 'saved: reminder: "Ask Sam how the Lexapro is going", with Sam' }] };
    expect(await tell(group.ai, pool, await newUser(), saved, randomUUID(), NOW)).toEqual({ outcome: "cannot_help" });
  });

  // Break: the user's own words counted against them, or a plan just for you held to a friend's rule.
  it("keeps what you typed yourself, and a promise with no friend on it", async () => {
    const card = { ...plan("Ask about the Lexapro", []), what: "Call Sam's doctor" };
    const mine = answering({ kind: "cards", cards: [card] });
    expect(await tell(mine.ai, pool, await newUser(), ask("remind me friday next week to call Sam's doctor", sam), randomUUID(), NOW)).toMatchObject({
      outcome: "answered",
    });
    const typed = answering({ kind: "cards", cards: [plan("Ask how church went", ["f1", "f2"])] });
    expect(await tell(typed.ai, pool, await newUser(), ask("dinner with Sam and Priya Friday next week, ask Sam how church went", null, [sam, priya]), randomUUID(), NOW)).toMatchObject({
      outcome: "answered",
    });
  });
});
