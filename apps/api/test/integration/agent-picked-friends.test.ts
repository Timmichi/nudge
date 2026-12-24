import { randomUUID } from "node:crypto";
import type { Message, MessageCreateParamsNonStreaming } from "@anthropic-ai/sdk/resources/messages";
import pg from "pg";
import { afterAll, beforeAll, describe, expect, it } from "vitest";
import type { Ai } from "../../src/modules/ai/nudges.js";
import { SCREEN_MAX_TOKENS } from "../../src/modules/ai/screen.js";
import { testAccounts, type TestAccounts } from "../support/accounts.js";
import { allowAi } from "../support/consent.js";
import { promiseHelpers, type Signed } from "../support/promises.js";
import { formAnswer } from "../support/tell-form.js";

// Spec 010, "The AI calls", "Friends you picked with @": the server uses the ids the app sends and never works out who
// you mean from the words. Anthropic is faked, the database is real. Mon Aug 14 2034, 3 PM in New York: a month only
// this test's calls use.
const pool = new pg.Pool({ connectionString: process.env.DATABASE_URL, max: 2 });
let accounts: TestAccounts;
const { call, make, signedUp } = promiseHelpers(() => accounts);
const sent: MessageCreateParamsNonStreaming[] = [];
let answer: unknown;
const ai: Ai = {
  ask: (request) => {
    sent.push(request);
    const json = request.max_tokens === SCREEN_MAX_TOKENS ? { harmful: false, self_harm: false } : answer;
    return Promise.resolve({
      content: [{ type: "text", text: JSON.stringify(json), citations: null }],
      stop_reason: "end_turn",
      usage: { input_tokens: 900, output_tokens: 200 },
    } as Message);
  },
  report: () => undefined,
};

const clearMonth = () => pool.query("delete from ai_calls where created_at >= '2034-08-01' and created_at < '2034-09-01'");
beforeAll(async () => {
  await clearMonth();
  accounts = await testAccounts(pool, { ai });
  accounts.clock.now = new Date("2034-08-14T19:00:00Z");
});
afterAll(async () => {
  await clearMonth();
  await accounts.app.close();
  await pool.end();
});

// Someone who tapped Allow, with these friends in this order, a rhythm each so the first is always f1.
async function withFriends(...names: string[]): Promise<{ who: Signed; ids: string[] }> {
  const who = await signedUp("America/New_York");
  await allowAi(pool, who.id);
  const ids: string[] = [];
  for (const name of names) {
    const [firstName, lastName] = name.split(" ");
    const added = await call(who, "POST", "/v1/friends", { firstName, ...(lastName === undefined ? {} : { lastName }), rhythmDays: 14 });
    ids.push(added.json<{ id: string }>().id);
  }
  return { who, ids };
}
interface Shown {
  outcome: string;
  line: string;
  answer: { cards: { friendIds: string[]; unknownNames: string[] }[]; ideas: { friendIds: string[] }[]; whoFor?: string[] };
}
const send = (who: Signed, text: string, more: Record<string, unknown> = {}) =>
  call(who, "POST", "/v1/agent/messages", { actionId: randomUUID(), text, spoken: false, turns: [], ...more });
const told = async (who: Signed, text: string, more: Record<string, unknown> = {}) => (await send(who, text, more)).json<Shown>();

const person = (name: string, friend = "", between: string[] = []) => ({ name, friend, between });
const plan = (friends: unknown[], ref = "") => ({
  kind: "promise", ref, what: "Dinner", details: "", day: "2034-08-18", dayAsDate: "", dayFromNote: 0, time: "", timeWords: "", friends, countsAs: "meet_up", pings: [], needed: [],
});
const cards = (...list: unknown[]) => formAnswer({ kind: "cards", cards: list });
// The names on the friends list the last chat call got, and the notes that went with it.
const lastChat = () => sent.filter((request) => request.max_tokens !== SCREEN_MAX_TOKENS).at(-1);
const listSent = (): string[] => {
  const system = lastChat()?.system;
  const list = Array.isArray(system) ? (system[1]?.text ?? "") : "";
  return [...list.matchAll(/"name":"([^"]+)"/g)].map((m) => m[1] ?? "");
};

// A line in Notes about each of these friends, in order: "line 0 about him" and on.
async function linesAbout(who: Signed, ids: string[]): Promise<void> {
  const note = await pool.query<{ id: string }>("insert into notes (user_id, day, title) values ($1, '2034-08-01', 'Notes') returning id", [who.id]);
  for (const [position, friendId] of ids.entries()) {
    const line = randomUUID();
    await pool.query("insert into note_lines (id, note_id, user_id, position, text, written_on) values ($1, $2, $3, $4, $5, '2034-08-01')", [line, note.rows[0]?.id, who.id, position, `line ${String(position)} about him`]);
    await pool.query("insert into note_tags (note_id, user_id, line_id, friend_id, state) values ($1, $2, $3, $4, 'you')", [note.rows[0]?.id, who.id, line, friendId]);
  }
}

describe("friends picked with @ in a message", () => {
  // Spec 010, decision 11: the notes sent are those of the friend you picked. Break: with two Sams, neither one's notes
  // sent (as when only the words say who), or the other's.
  it("sends the notes of the friend you picked", async () => {
    const { who, ids } = await withFriends("Sam", "Sam", "Noah");
    await linesAbout(who, ids.slice(0, 2));
    answer = cards(plan([person("Sam", "f1")]));
    for (const [text, friendIds, first] of [["dinner with Sam friday", [ids[1]], false], ["dinner with Sam and Noah friday", ids.slice(1), false], ["dinner with Sam and Sam friday", ids.slice(0, 2), true]] as const) {
      await send(who, text, { friendIds });
      const words = JSON.stringify(lastChat()?.messages);
      expect([text, words.includes("line 0 about him"), words.includes("line 1 about him")]).toEqual([text, first, true]);
    }
    // The id itself never goes.
    expect(JSON.stringify(sent)).not.toContain(ids[1]);
  });

  // "What Nudge looked at". Break: no line when nothing but your @ says who the reply is about.
  it("says it looked at the notes of the friend you picked", async () => {
    const { who, ids } = await withFriends("Sam", "Sam", "Noah");
    await linesAbout(who, ids);
    answer = formAnswer({ kind: "talk", talk: "Not much this week." });
    const { looked } = (await send(who, "what's he up to?", { friendIds: [ids[1]] })).json<{ looked: unknown[] }>();
    expect(looked).toEqual([{ text: "Looked at your notes about Sam", details: [], friendId: ids[1] }]);
  });

  // From /code-review. Break: the notes of a friend saved as plain "Sam", as the words have "Sam", or his "Sam L. and Sam"
  // read as the one you picked.
  it("sends another friend's notes only when you name them beside the one you picked", async () => {
    const { who, ids } = await withFriends("Sam", "Sam Lee");
    await linesAbout(who, ids);
    const lee = ids[1];
    answer = cards(plan([person("Sam", "f1")]));
    for (const [text, both] of [["dinner with Sam friday", false], ["dinner with Sam Lee friday", false], ["dinner with Sam and Sam L. friday", true]] as const) {
      await send(who, text, { friendIds: [lee] });
      const words = JSON.stringify(lastChat()?.messages);
      expect([text, words.includes("line 0 about him"), listSent().length]).toEqual([text, both, both ? 2 : 1]);
    }
  });

  // Break: a friend of someone else's, one you deleted or an id nobody has going to the AI or onto a card; 21 of them read.
  it("refuses a friend who isn't yours, before anything goes to Nudge", async () => {
    const [mine, theirs] = [await withFriends("Sam", "Noah"), await withFriends("Sam")];
    await call(mine.who, "DELETE", `/v1/friends/${mine.ids[1] ?? ""}`);
    const calls = sent.length;
    for (const friendIds of [[theirs.ids[0]], [mine.ids[0], theirs.ids[0]], [mine.ids[1]], [randomUUID()], Array.from({ length: 21 }, () => mine.ids[0])]) {
      const refused = await send(mine.who, "dinner with Sam friday", { friendIds });
      expect([refused.statusCode, refused.json()]).toEqual([400, { error: "bad_request" }]);
    }
    expect(sent.length).toBe(calls);
  });

  // An older app sends no field. Break: it stops asking which Sam, or a friend missing from the list.
  it("works as before with no picks", async () => {
    const { who, ids } = await withFriends("Sam Kim", "Sam Lee");
    answer = cards(plan([person("Sam", "f1")]));
    for (const more of [{}, { friendIds: [] }]) {
      const { line, answer: shown } = await told(who, "dinner with Sam friday", more);
      expect([line.startsWith("Which Sam do you mean"), shown.cards[0]?.friendIds, listSent().length]).toEqual([true, [], 2]);
    }
    expect((await told(who, "dinner with Sam friday", { friendIds: [ids[1]] })).answer.cards[0]?.friendIds).toEqual([ids[1]]);
  });

  // From /code-review. Break: a promise with both Sams told to Nudge as with one, as the other isn't on the list.
  it("names the friend left off the list on a saved promise", async () => {
    const { who, ids } = await withFriends("Sam", "Sam");
    await make(who, { friendIds: ids, day: "2034-08-19", text: "Dinner" });
    answer = cards(plan([person("Sam", "f1")]));
    await send(who, "lunch with Sam friday", { friendIds: [ids[1]] });
    expect(JSON.stringify(lastChat()?.messages).replaceAll("\\", "")).toMatch(/"friends":\["(?:Sam","f1|f1","Sam)"\]/);
  });

  // Break: a resend asking Nudge again, or answering for someone else after a friend you picked is deleted.
  it("answers a resend the same with no second call", async () => {
    const { who, ids } = await withFriends("Sam", "Sam");
    answer = cards(plan([person("Sam", "f1")]));
    const body = { actionId: randomUUID(), friendIds: [ids[1]] };
    const first = await told(who, "dinner with Sam friday", body);
    const calls = sent.length;
    expect(await told(who, "dinner with Sam friday", body)).toEqual(first);
    expect([sent.length, first.answer.cards[0]?.friendIds]).toEqual([calls, [ids[1]]]);
  });
});
