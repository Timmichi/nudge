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

// No second copy of a saved promise (specs/010-nudge-agent): Tim promised "Call Rachel about Bible reading" from the
// chat, asked for a reminder on it, and got a new promise card with the same words, which he saved (staging,
// 2026-12-22). POST /v1/agent/messages with Anthropic faked and the real database. Tue Sep 13 2033, 11 AM in Los
// Angeles: a month only this test's calls use.
const pool = new pg.Pool({ connectionString: process.env.DATABASE_URL, max: 2 });
let accounts: TestAccounts;
const { call, signedUp, friend, make } = promiseHelpers(() => accounts);
const TODAY = "2033-09-13";

const reply = (json: unknown): Message =>
  ({ content: [{ type: "text", text: JSON.stringify(json), citations: null }], stop_reason: "end_turn", usage: { input_tokens: 900, output_tokens: 200 } }) as Message;
// The answer the model gives next: the cards it writes, as Tim's staging answer had them ("Here's the updated plan.").
const next = { cards: [] as unknown[] };
// The chat requests sent, newest last (not the safety checks).
const sent: MessageCreateParamsNonStreaming[] = [];
const ai: Ai = {
  ask: (request) => {
    if (request.max_tokens === SCREEN_MAX_TOKENS) return Promise.resolve(reply({ harmful: false, self_harm: false }));
    sent.push(request);
    return Promise.resolve(reply(formAnswer({ kind: "cards", cards: next.cards })));
  },
  report: () => undefined,
};
// What the last chat request told Nudge, besides the notes.
const lastSent = (): Record<string, unknown> =>
  JSON.parse((sent.at(-1)?.messages[0]?.content as { text: string }[])[0]?.text ?? "{}") as Record<string, unknown>;
// A promise card as the model writes one: Rachel is the account's first friend (f1).
const promiseCard = (what: string, day = TODAY) => ({
  kind: "promise",
  ref: "",
  what,
  details: "Rachel is in Philly, so before midnight her time.",
  day,
  dayAsDate: "",
  dayFromNote: 0,
  time: "",
  timeWords: "",
  friends: [{ name: "Rachel", friend: "f1", between: [] }],
  countsAs: "call",
  pings: [],
  needed: [],
});
const reminderCard = {
  kind: "reminder",
  ref: "",
  what: "Read Luke 22",
  details: "",
  friend: null,
  happensOn: "",
  happensOnAsDate: "",
  dayFromNote: 0,
  pings: [{ day: TODAY, dayAsDate: TODAY, time: "17:00", timeWords: "5pm" }],
  needed: [],
};

const clearMonth = () => pool.query("delete from ai_calls where created_at >= '2033-09-01' and created_at < '2033-10-01'");
beforeAll(async () => {
  await clearMonth();
  accounts = await testAccounts(pool, { ai });
  accounts.clock.now = new Date("2033-09-13T18:00:00Z");
});
afterAll(async () => {
  await clearMonth();
  await accounts.app.close();
  await pool.end();
});

// An account in California with Rachel, and Tim's promise saved: "Call Rachel about Bible reading", today, no time.
async function timWithRachel(): Promise<{ who: Signed; rachel: string; promise: string }> {
  const who = await signedUp("America/Los_Angeles");
  await allowAi(pool, who.id);
  const rachel = await friend(who, "Rachel");
  const made = await make(who, { friendIds: [rachel], day: TODAY, text: "Call Rachel about Bible reading", countsAs: "call" });
  expect(made.statusCode).toBe(201);
  return { who, rachel, promise: made.json<{ id: string }>().id };
}
// Tim's chat so far, as the app sends it back: his ask, then Nudge's line and the card it showed, saved since.
const TURNS = [
  { from: "you", text: "Could you create a promise for today, where I have to call Rachel about our Bible reading?" },
  { from: "nudge", text: `Here's a plan for Rachel.\npromise: "Call Rachel about Bible reading", with Rachel, on ${TODAY}, counts as call` },
];
const tell = (who: Signed, text: string) =>
  call(who, "POST", "/v1/agent/messages", { actionId: randomUUID(), text, spoken: false, turns: TURNS });
const TIMS_MESSAGE = "can I also get a reminder for this like 4 hours before we call?";
const ALREADY = `You already have "Call Rachel about Bible reading" today. You can change its time or reminder from the promise itself.`;

describe("a promise card repeating a saved promise", () => {
  // Tim's answer on staging: the same title, day and friend came back as a new card. Break: the guard missing, so the
  // card is shown again with Promise it.
  it("isn't shown: the answer says it's already saved and where to change it", async () => {
    const { who } = await timWithRachel();
    next.cards = [promiseCard("Call Rachel about Bible reading")];
    const answer = await tell(who, TIMS_MESSAGE);
    expect(answer.statusCode).toBe(200);
    expect(answer.json()).toEqual({ outcome: "answered", line: ALREADY, answer: { kind: "talk", cards: [], notes: [] }, looked: [] });
  });

  // Break: titles compared letter for letter, so a changed last word lets a second copy through.
  it("isn't shown with nearly the same words either", async () => {
    const { who } = await timWithRachel();
    next.cards = [promiseCard("Call Rachel about Bible study")];
    expect((await tell(who, TIMS_MESSAGE)).json()).toMatchObject({ line: ALREADY, answer: { kind: "talk", cards: [] } });
  });

  // Break: the guard dropping the whole answer, so a reminder asked for alongside is lost too.
  it("leaves the answer's other cards, offered under the line", async () => {
    const { who } = await timWithRachel();
    next.cards = [promiseCard("Call Rachel about Bible reading"), reminderCard];
    expect((await tell(who, TIMS_MESSAGE)).json()).toMatchObject({
      line: `${ALREADY} Here's a reminder.`,
      answer: { kind: "talk", cards: [{ kind: "reminder", what: "Read Luke 22" }] },
    });
  });

  // Break: matching by title alone, so the same call on another day, or with another friend, can't be made.
  it("is shown for another day or another friend", async () => {
    const { who } = await timWithRachel();
    next.cards = [promiseCard("Call Rachel about Bible reading", "2033-09-14")];
    expect((await tell(who, "call Rachel again tomorrow")).json()).toMatchObject({ answer: { kind: "cards", cards: [{ what: "Call Rachel about Bible reading" }] } });
    await friend(who, "Noah");
    // Noah is f2 on the list sent: friends come in the order they were added.
    next.cards = [{ ...promiseCard("Call Noah about Bible reading"), friends: [{ name: "Noah", friend: "f2", between: [] }] }];
    expect((await tell(who, "call Noah about Bible reading today")).json()).toMatchObject({ line: "Here's a plan for Noah.", answer: { kind: "cards" } });
  });

  // Break: counting a called-off or deleted promise as still there, so it can never be promised again.
  it("is shown once the saved promise is called off or deleted", async () => {
    const tomorrow = "2033-09-14";
    const { who, rachel } = await timWithRachel();
    const again = async () => (await make(who, { friendIds: [rachel], day: tomorrow, text: "Call Rachel about Bible reading", countsAs: "call" })).json<{ id: string }>().id;
    next.cards = [promiseCard("Call Rachel about Bible reading", tomorrow)];
    const ask = async (): Promise<unknown> => (await tell(who, "call Rachel tomorrow about Bible reading")).json();
    const offOne = await again();
    expect(await ask()).toMatchObject({ answer: { kind: "talk", cards: [] } });
    expect((await call(who, "POST", `/v1/bubbles/${offOne}/call-off`, { actionId: randomUUID() })).statusCode).toBe(200);
    expect(await ask()).toMatchObject({ answer: { kind: "cards", cards: [{ what: "Call Rachel about Bible reading" }] } });
    const deletedOne = await again();
    expect(await ask()).toMatchObject({ answer: { kind: "talk", cards: [] } });
    expect((await call(who, "DELETE", `/v1/bubbles/${deletedOne}`)).statusCode).toBe(204);
    expect(await ask()).toMatchObject({ answer: { kind: "cards", cards: [{ what: "Call Rachel about Bible reading" }] } });
  });
});

// Tim's whole message on staging, 2026-12-22.
const TIMS_WHOLE_MESSAGE =
  "Hey, Nudge, can I also get a reminder for this like 4 hours before we call? Um, I'm thinking we need a call before 12 AM. So anytime before that is good. Also, note that she's in Philly right now. So I don't want it to be too late for her. So it should be like 12 AM for her. I'm in California obviously, as you know.";

describe("what Nudge is told about saved promises", () => {
  // Spec 010, "No second copy of a saved promise". Break: the saved promise left out, so Nudge thinks the card it showed
  // is still open.
  it("sends the chat's friends' saved promises with their pings", async () => {
    const { who } = await timWithRachel();
    next.cards = [];
    await tell(who, TIMS_WHOLE_MESSAGE);
    expect(lastSent()).toMatchObject({
      saved: [{ what: "Call Rachel about Bible reading", day: TODAY, time: null, friends: ["f1"], pings: [] }],
    });
  });

  // Break: another friend's promises sent with a chat that isn't about them.
  it("sends no saved promise of a friend the chat isn't about", async () => {
    const { who } = await timWithRachel();
    await friend(who, "Noah");
    await call(who, "POST", "/v1/agent/messages", { actionId: randomUUID(), text: "what should I do with Noah?", spoken: false, turns: [] });
    expect(lastSent().saved).toBeUndefined();
  });

  // From /code-review. Break: a promise for just you left out, so "move it to Sunday" makes a second one; or sent when
  // the chat never named it.
  it("sends a saved promise for just you only when the chat named it", async () => {
    const { who } = await timWithRachel();
    await make(who, { friendIds: [], day: "2033-09-16", text: "Gym", countsAs: "meet_up" });
    const gymTurns = [{ from: "nudge", text: `Here's a plan.\npromise: "Gym", on 2033-09-16, counts as meet_up` }];
    const ask = (turns: unknown[]) => call(who, "POST", "/v1/agent/messages", { actionId: randomUUID(), text: "move it to Sunday", spoken: false, turns });
    await ask(gymTurns);
    expect(lastSent()).toMatchObject({ saved: [{ what: "Gym", day: "2033-09-16", friends: [] }] });
    await ask([]);
    expect(lastSent().saved).toBeUndefined();
  });
});
