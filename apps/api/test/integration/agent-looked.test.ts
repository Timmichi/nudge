import { randomUUID } from "node:crypto";
import type { Message } from "@anthropic-ai/sdk/resources/messages";
import pg from "pg";
import { afterAll, beforeAll, describe, expect, it } from "vitest";
import type { Ai } from "../../src/modules/ai/nudges.js";
import { SCREEN_MAX_TOKENS } from "../../src/modules/ai/screen.js";
import { testAccounts, type TestAccounts } from "../support/accounts.js";
import { allowAi } from "../support/consent.js";
import { promiseHelpers, type Signed } from "../support/promises.js";
import { formAnswer } from "../support/tell-form.js";

// The answer's `looked` lines (specs/010-nudge-agent, "The chat feels like an agent", "What Nudge looked at"; task A1),
// with Anthropic faked and the real database. Fri Sep 12 2031, 3 PM in New York: a month only this test's calls use.
const pool = new pg.Pool({ connectionString: process.env.DATABASE_URL, max: 2 });
// Set to make the next queries starting with these words fail, as a dropped connection would.
let failOn: string | null = null;
const query = pool.query.bind(pool) as (...args: unknown[]) => unknown;
pool.query = ((...args: unknown[]) =>
  failOn !== null && String(args[0]).startsWith(failOn) ? Promise.reject(new Error("connection lost")) : query(...args)) as typeof pool.query;
const reported: string[] = [];
let accounts: TestAccounts;
const { call, signedUp, friend, make } = promiseHelpers(() => accounts);
const message = (json: unknown): Message =>
  ({ content: [{ type: "text", text: JSON.stringify(json), citations: null }], stop_reason: "end_turn", usage: { input_tokens: 900, output_tokens: 200 } }) as Message;
// What the fake answers: a promise with Noah (f1) on `day`, or Nudge talking with no card; `look` asks for
// these look-ups first, and `empty` answers them with nothing.
const fake: { answer: "card" | "talk"; day: string; look: [string, unknown][]; empty: boolean } = { answer: "card", day: "2031-09-17", look: [], empty: false };
const ai: Ai = {
  ask: (request) => {
    if (request.max_tokens === SCREEN_MAX_TOKENS) return Promise.resolve(message({ harmful: false, self_harm: false }));
    if (fake.empty && request.messages.length > 1) return Promise.resolve({ ...message({}), content: [] });
    if (fake.look.length > 0 && request.messages.length === 1 && request.tools !== undefined) {
      const content = fake.look.map(([name, input], i) => ({ type: "tool_use", id: `use_${String(i)}`, name, input }));
      return Promise.resolve({ ...message({}), content, stop_reason: "tool_use" } as Message);
    }
    if (fake.answer === "talk") return Promise.resolve(message(formAnswer({ kind: "talk", talk: "That's big news. How long is he away?" })));
    const card = {
      kind: "promise", ref: "", what: "Dinner with Noah", details: "", day: fake.day, dayAsDate: "", dayFromNote: 0, time: "19:00", timeWords: "",
      friends: [{ name: "Noah", friend: "f1", between: [] }], countsAs: "meet_up", pings: [], needed: [],
    };
    return Promise.resolve(message(formAnswer({ kind: "cards", cards: [card] })));
  },
  report: (problem) => { reported.push(problem); },
};

const clearMonth = () => pool.query("delete from ai_calls where created_at >= '2031-09-01' and created_at < '2031-10-01'");
beforeAll(async () => {
  await clearMonth();
  accounts = await testAccounts(pool, { ai });
  accounts.clock.now = new Date("2031-09-12T19:00:00Z");
});
afterAll(async () => {
  await clearMonth();
  await accounts.app.close();
  await pool.end();
});

const consented = async (): Promise<Signed> => {
  const who = await signedUp("America/New_York");
  await allowAi(pool, who.id);
  return who;
};
const tell = async (who: Signed, text: string, actionId = randomUUID()) =>
  (await call(who, "POST", "/v1/agent/messages", { actionId, text, spoken: false, turns: [] })).json<{ looked?: unknown[] }>();
// One line on Sep 1's page, tagged to the friend.
const noteAbout = async (who: Signed, friendId: string, text: string) => {
  const note = await pool.query<{ id: string }>("insert into notes (user_id, day, title) values ($1, '2031-09-01', 'Notes') returning id", [who.id]);
  const line = randomUUID();
  await pool.query("insert into note_lines (id, note_id, user_id, position, text, written_on) values ($1, $2, $3, 0, $4, '2031-09-01')", [line, note.rows[0]?.id, who.id, text]);
  await pool.query("insert into note_tags (note_id, user_id, line_id, friend_id, state) values ($1, $2, $3, $4, 'you')", [note.rows[0]?.id, who.id, line, friendId]);
};

describe("what Nudge looked at", () => {
  // Break: a notes line for a friend none of whose notes went to the AI (the line would claim a step that didn't
  // happen), or the day line missing what's already on that day.
  it("says it looked at Noah's notes only when they went, and what's on the card's day", async () => {
    fake.answer = "card";
    fake.day = "2031-09-17";
    const a = await consented();
    const noah = await friend(a, "Noah");
    // Noah has no notes yet: no notes line; the day is empty, and you've never caught up with him.
    const before = [{ text: "Checked your Wednesday", details: ["Wed, Sep 17: nothing else planned"], friendId: null }];
    const first = randomUUID();
    expect((await tell(a, "Dinner with Noah Wednesday at 7", first)).looked).toEqual(before);

    await noteAbout(a, noah, "Noah's leaving for Lisbon in March");
    await pool.query("update friends set last_caught_up_on = '2031-09-05' where id = $1", [noah]);
    // Another plan with Noah, so he stays the only friend (f1).
    expect((await make(a, { friendIds: [noah], day: "2031-09-17", text: "Run" })).statusCode).toBe(201);
    const actionId = randomUUID();
    const looked = [
      { text: "Looked at your notes about Noah", details: [], friendId: noah },
      { text: "Checked your Wednesday", details: ["Wed, Sep 17: Run with Noah", "Nothing with Noah since Sep 5"], friendId: null },
    ];
    expect((await tell(a, "Dinner with Noah Wednesday at 7", actionId)).looked).toEqual(looked);
    // A resend (Try again after a lost answer) never says it looked at notes added since (from /code-review).
    expect((await tell(a, "Dinner with Noah Wednesday at 7", actionId)).looked).toEqual(looked);
    expect((await tell(a, "Dinner with Noah Wednesday at 7", first)).looked).toEqual(looked.slice(1));
  });

  // Break: the lines kept with the answer, which put a promise's phone number and a friend's name into the log that
  // holds masked words only (from review of #815).
  it("keeps no words of the lines in the answer's log", async () => {
    fake.answer = "card";
    fake.day = "2031-09-17";
    const a = await consented();
    const noah = await friend(a, "Noah");
    await noteAbout(a, noah, "Noah loves ramen");
    expect((await make(a, { friendIds: [noah], day: "2031-09-17", text: "Run 555-123-4567" })).statusCode).toBe(201);
    const actionId = randomUUID();
    const { looked } = await tell(a, "Dinner with Noah Wednesday at 7", actionId);
    expect(looked).toContainEqual({ text: "Checked your Wednesday", details: ["Wed, Sep 17: Run 555-123-4567 with Noah"], friendId: null });
    const kept = await pool.query<{ output_text: string }>("select output_text from ai_calls where purpose = 'tell' and action_id = $1", [actionId]);
    expect(kept.rows).toHaveLength(1);
    expect(kept.rows[0]?.output_text).not.toContain("555-123-4567");
    expect(kept.rows[0]?.output_text).not.toContain("Looked at");
  });

  // Break: "Checked your Saturday" for a day over a week away, where "Saturday" would read as this one.
  it("names a day over a week away by its date", async () => {
    fake.answer = "card";
    fake.day = "2031-09-27";
    const a = await consented();
    await friend(a, "Noah");
    expect((await tell(a, "Dinner with Noah on the 27th")).looked).toEqual([
      { text: "Checked Sat, Sep 27", details: ["Sat, Sep 27: nothing else planned"], friendId: null },
    ]);
  });

  // Break: a day line under an answer with no card, where code checked no day.
  it("has no day line for a talk answer with no card", async () => {
    fake.answer = "talk";
    const a = await consented();
    const noah = await friend(a, "Noah");
    expect((await tell(a, "Noah's leaving for Lisbon")).looked).toEqual([]);
    await noteAbout(a, noah, "Noah loves ramen");
    expect((await tell(a, "Noah's leaving for Lisbon")).looked).toEqual([{ text: "Looked at your notes about Noah", details: [], friendId: noah }]);
  });

  // docs/copy.md, "Names in sentences". Break: a name saved with an emoji shown as saved inside a sentence.
  it("says a friend's plain name", async () => {
    fake.answer = "talk";
    const a = await consented();
    const noah = await friend(a, "Noah ❤️");
    await noteAbout(a, noah, "Noah loves ramen");
    expect((await tell(a, "Noah's leaving for Lisbon")).looked).toEqual([{ text: "Looked at your notes about Noah", details: [], friendId: noah }]);
  });

  // docs/copy.md, "Names in sentences". Break: a plan's title without who it's with, or, of several plans, whichever
  // the database lists first. Five untimed plans, so an order by id passes by luck 1 time in 6.
  it("names the day's earliest plan and who it's with", async () => {
    fake.answer = "card";
    fake.day = "2031-09-17";
    const a = await consented();
    await friend(a, "Noah");
    const rachel = await friend(a, "Rachel");
    for (const text of ["Laundry", "Gym", "Read", "Clean", "Shop"]) expect((await make(a, { friendIds: [rachel], day: "2031-09-17", text })).statusCode).toBe(201);
    expect((await make(a, { friendIds: [rachel], day: "2031-09-17", time: "09:00", text: "Breakfast" })).statusCode).toBe(201);
    expect((await tell(a, "Dinner with Noah Wednesday at 7")).looked).toEqual([
      { text: "Checked your Wednesday", details: ["Wed, Sep 17: Breakfast with Rachel and 5 more"], friendId: null },
    ]);
  });

  // Break: a problem working out these lines losing the answer itself, already made and paid for (from /code-review).
  it("still answers, with no lines, when they can't be worked out", async () => {
    fake.answer = "card";
    fake.day = "2031-09-17";
    const a = await consented();
    await friend(a, "Noah");
    reported.length = 0;
    failOn = "update ai_calls set output_text";
    const answer = await tell(a, "Dinner with Noah Wednesday at 7").finally(() => { failOn = null; });
    expect(answer).toMatchObject({ outcome: "answered", answer: { kind: "cards" }, looked: [] });
    expect(reported).toEqual(["The looked lines failed"]);
  });

  // Specs/010-nudge-agent, "What you see". Break: a look-up with no line, one under the lines about the card, the
  // card's day said twice, or a resend with none (or with the words searched for, which are never kept).
  it("puts the look-ups' lines first, and a resend's without what they found", async () => {
    fake.answer = "card";
    fake.day = "2031-09-17";
    const a = await consented();
    const noah = await friend(a, "Noah");
    await noteAbout(a, noah, "Noah loves ramen, call 555-123-4567");
    fake.look = [["find_notes", { words: ["ramen"], friends: [], when: "" }], ["days", { when: "Sep 17" }]];
    const actionId = randomUUID();
    const day = { text: "Checked your Wednesday", details: ["Wed, Sep 17: nothing else planned"], friendId: null };
    expect((await tell(a, "Dinner with Noah Wednesday at 7", actionId)).looked).toEqual([
      { text: "Looked at your notes for ramen", details: ["Noah, Sep 1: Noah loves ramen, call …"], friendId: null },
      { text: "Looked at your notes about Noah", details: [], friendId: noah },
      day,
    ]);
    const again = (await tell(a, "Dinner with Noah Wednesday at 7", actionId)).looked;
    expect(again).toHaveLength(3);
    expect(again).toEqual(expect.arrayContaining([{ text: "Looked at your notes", details: [], friendId: null }, { text: "Checked your plans", details: [], friendId: null }, day]));
    // Break: a resend saying Nudge looked at notes its answer never read, as the call that did came back empty.
    fake.answer = "talk";
    fake.empty = true;
    const second = randomUUID();
    const first = await tell(a, "Who likes ramen?", second);
    expect(first).toMatchObject({ outcome: "answered", looked: [] });
    expect(await tell(a, "Who likes ramen?", second)).toEqual(first);
    fake.look = [];
    fake.empty = false;
  });
});
