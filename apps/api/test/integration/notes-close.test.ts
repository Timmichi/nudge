import { randomUUID } from "node:crypto";
import pg from "pg";
import { afterAll, beforeAll, beforeEach, expect, it } from "vitest";
import { fillVectors } from "../../src/modules/ai/note-vectors.js";
import { VoyageError, type Voyage } from "../../src/modules/ai/voyage.js";
import { testAccounts, type TestAccounts } from "../support/accounts.js";
import { promiseHelpers, type Signed } from "../support/promises.js";

// GET /v1/notes/search/close (specs/015-notes, "Searching notes") on the real database, with Voyage AI faked: the numbers
// point at the topics a text is about, so two texts on one topic are close whatever their words.
const pool = new pg.Pool({ connectionString: process.env.DATABASE_URL, max: 3 });
let accounts: TestAccounts;
const { call, signedUp, friend } = promiseHelpers(() => accounts);

const TOPICS = [/operation|surgery|hospital/i, /ramen|noodles|food/i, /moving|new flat/i];
const sent: { texts: string[]; kind: string; within: number }[] = [];
let down = false;
let tokens = 5;
const voyage: Voyage = (texts, kind, within) => {
  sent.push({ texts, kind, within });
  if (down) return Promise.reject(new VoyageError("failed", "Voyage AI didn't answer within 1000 ms"));
  const numbers = (text: string) => {
    const vector = new Int8Array(512);
    TOPICS.forEach((topic, i) => (vector[i] = topic.test(text) ? 50 : 0));
    // What no other text has in common with this one: the more of it, the further away.
    vector[511] = Number(/off by (\d+)/.exec(text)?.[1] ?? 1);
    return vector;
  };
  return Promise.resolve({ vectors: texts.map(numbers), tokens });
};

let a: Signed;
let priya: string;
let sam: string;
const line = (text: string) => ({ id: randomUUID(), text });
const write = async (texts: string[], who = a) => {
  const note = randomUUID();
  const lines = texts.map(line);
  expect((await call(who, "PUT", `/v1/notes/one/${note}`, { version: null, lines })).statusCode).toBe(200);
  await fillVectors(voyage, pool, who.id);
  sent.length = 0;
  return { note, ids: lines.map((l) => l.id) };
};
const allow = (who: Signed, version: number) => call(who, "POST", "/v1/agent/consent", { allow: true, version });
const close = async (q: string, friends: string[] = [], who = a) => {
  const answer = await call(who, "GET", `/v1/notes/search/close?${new URLSearchParams([["q", q], ...friends.map((id) => ["friendId", id])]).toString()}`);
  expect(answer.statusCode).toBe(200);
  return answer.json<{ lines: { id: string; text: string; noteId: string; day: string; aboutAll: boolean }[] }>().lines;
};
const texts = async (...asked: Parameters<typeof close>) => (await close(...asked)).map((l) => l.text);

beforeAll(async () => {
  accounts = await testAccounts(pool, { voyage });
});
beforeEach(async () => {
  down = false;
  tokens = 5;
  sent.length = 0;
  a = await signedUp("America/Los_Angeles");
  await allow(a, 3);
  priya = await friend(a, "Priya");
  sam = await friend(a, "Sam");
});
afterAll(async () => {
  await accounts.app.close();
  await pool.end();
});

// Break: lines in the order they were written, or everything you wrote about anyone shown under every search.
it("finds lines close in meaning, the closest first, and leaves unrelated ones out", async () => {
  const { note, ids } = await write(["Priya has surgery on Thursday, off by 60", "Priya loves ramen", "Priya hospital, off by 127"]);
  await write(["Sam is out of hospital"]);
  const found = await close("operation");
  expect(found.map((l) => l.text)).toEqual(["Sam is out of hospital", "Priya has surgery on Thursday, off by 60"]);
  expect(found[1]).toMatchObject({ id: ids[0], noteId: note, day: expect.any(String) as string, aboutAll: true, tags: [{ friendId: priya, state: "auto" }] });
});

// "Leaves out every note the words already found." Break: a note shown twice, by its words and by another of its lines.
it("never repeats a note the words found", async () => {
  await write(["Priya's operation is Thursday", "Priya will be in hospital a week"]);
  await write(["Sam had surgery"]);
  expect(await texts("OPERATION")).toEqual(["Sam had surgery"]);
});

// With a friend picked, the words find only lines about them. Break: a note they don't find missing from both lists.
it("keeps a note whose words are on a line about someone else", async () => {
  await write(["Sam's operation is Monday", "Priya is in hospital"]);
  expect(await texts("operation", [priya])).toEqual(["Priya is in hospital"]);
});

// Break: other friends' lines shown, or a closer line about one friend put before the one about both.
it("shows only the friends picked, lines about all of them first", async () => {
  await write(["Priya loves ramen", "Priya and Sam want noodles, off by 60", "Loves food"]);
  await write(["Sam hates food, off by 30"]);
  expect((await close("ramen place", [priya.toUpperCase(), sam])).map((l) => [l.text, l.aboutAll])).toEqual([
    ["Priya and Sam want noodles, off by 60", true],
    ["Priya loves ramen", false],
    ["Sam hates food, off by 30", false],
  ]);
  expect(await texts("food place", [sam])).toEqual(["Sam hates food, off by 30", "Priya and Sam want noodles, off by 60"]);
});

// "The same rules pick which lines a search compares." Break: numbers from before still finding a line that may no
// longer go to Voyage AI, or another person's.
it("finds nothing by numbers from before a tag, a fact, a note or a friend was removed, nor in another account", async () => {
  const one = await write(["Priya had surgery"]);
  const two = await write(["Priya is in hospital"]);
  const fact = await write(["Priya hates hospitals"]);
  await write(["Sam had surgery"]);
  const b = await signedUp("America/Los_Angeles");
  await allow(b, 3);
  expect(await texts("operation", [], b)).toEqual([]);
  expect(await texts("operation")).toHaveLength(4);
  await call(a, "PATCH", `/v1/notes/lines/${fact.ids[0] ?? ""}`, { known: "you" });
  await call(a, "PATCH", `/v1/notes/lines/${fact.ids[0] ?? ""}`, { known: "removed" });
  expect(await texts("operation")).not.toContain("Priya hates hospitals");
  await call(a, "PATCH", `/v1/notes/lines/${one.ids[0] ?? ""}`, { tags: { remove: [priya] } });
  await call(a, "DELETE", `/v1/notes/one/${two.note}`);
  expect(await texts("operation")).toEqual(["Sam had surgery"]);
  await call(a, "DELETE", `/v1/friends/${sam}`);
  expect(await texts("operation")).toEqual([]);
});

it("shows 10 at most", async () => {
  await write(Array.from({ length: 11 }, (_, n) => `Priya surgery ${String(n)}`));
  expect(await close("operation")).toHaveLength(10);
});

// "Phone numbers and emails are masked first", and one second is all it gets. Break: a number sent, or a search left
// waiting on Voyage AI.
it("sends the search masked, with a second to answer", async () => {
  await close("operation 415-555-0134 priya@example.com");
  expect(sent).toEqual([{ texts: ["operation [phone 1] [email 1]"], kind: "query", within: 1000 }]);
});

// "A search with crisis words is never sent." Break: it leaves our server.
it("never sends a search with crisis words", async () => {
  expect([await close("Priya wants to die"), sent]).toEqual([[], []]);
});

// Version 3 names Voyage AI. Break: a search sent by someone who has only seen the older words, or said no.
it("sends nothing without an Allow that names Voyage AI", async () => {
  await write(["Priya had surgery"]);
  await allow(a, 2);
  expect([await close("operation"), sent]).toEqual([[], []]);
  await call(a, "POST", "/v1/agent/consent", { allow: false });
  expect([await close("operation"), sent]).toEqual([[], []]);
});

// "Whatever goes wrong, the list is empty with no error." Break: a 500 under the words' results.
it("answers with an empty list when Voyage AI fails or there's no key", async () => {
  await write(["Priya had surgery"]);
  down = true;
  expect(await close("operation")).toEqual([]);
  const keyless = await testAccounts(pool);
  try {
    const headers = { authorization: (await keyless.account()).authorization };
    await keyless.app.inject({ method: "PUT", url: "/v1/me", headers, payload: { timeZone: "America/Los_Angeles" } });
    await keyless.app.inject({ method: "POST", url: "/v1/agent/consent", headers, payload: { allow: true, version: 3 } });
    const answer = await keyless.app.inject({ method: "GET", url: "/v1/notes/search/close?q=operation", headers });
    expect([answer.statusCode, answer.json()]).toEqual([200, { lines: [] }]);
  } finally {
    await keyless.app.close();
  }
});

// Break: a 500 when only our own record of the request couldn't be written, or a problem no one hears of.
it("answers with an empty list, and reports it, when the request can't be logged", async () => {
  await write(["Priya had surgery"]);
  // More than ai_calls can count, so the insert is refused.
  tokens = 2 ** 31;
  expect(await close("operation")).toEqual([]);
  expect(accounts.reported).toEqual([["getting the numbers for a Notes search failed", expect.stringContaining("out of range") as string]]);
});
