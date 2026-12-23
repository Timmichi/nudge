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
const next = { cards: [] as unknown[], talk: null as string | null };
// The chat requests sent, newest last (not the safety checks).
const sent: MessageCreateParamsNonStreaming[] = [];
const ai: Ai = {
  ask: (request) => {
    if (request.max_tokens === SCREEN_MAX_TOKENS) return Promise.resolve(reply({ harmful: false, self_harm: false }));
    sent.push(request);
    return Promise.resolve(reply(formAnswer(next.talk === null ? { kind: "cards", cards: next.cards } : { kind: "talk", talk: next.talk, cards: next.cards })));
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

describe("an answer about a saved promise", () => {
  // Golden set #62, answered with no look-up. Break: Nudge offers to set a time the chat can't set, or cuts an offer to
  // remind you of something new.
  it("loses a closing offer to change it, and no other", async () => {
    const { who } = await timWithRachel();
    const said = async (talk: string): Promise<string> => {
      next.cards = [];
      next.talk = talk;
      const sentBack = await call(who, "POST", "/v1/agent/messages", { actionId: randomUUID(), text: "What have I got planned with Rachel?", spoken: false, turns: [] });
      next.talk = null;
      return sentBack.json<{ line: string }>().line;
    };
    const plan = "You have one plan with Rachel: Call Rachel about Bible reading, today.";
    expect(await said(`${plan} Do you want to set a time for it or add a reminder?`)).toBe(plan);
    const offer = "Tomorrow works too. Do you want a reminder to text Rachel?";
    expect(await said(offer)).toBe(offer);
  });
});

describe("a promise card at about the time of a saved promise", () => {
  // Tim, golden set #2: dinner at 8 with dinner at 7 already saved. Break: the card shown with no word about it, the
  // card itself lost, or its save refused because the answer talks.
  it("comes with a line naming the one you have, and can still be saved", async () => {
    const { who, rachel } = await timWithRachel();
    await make(who, { friendIds: [rachel], day: "2033-09-16", time: "19:00", text: "Dinner", countsAs: "meet_up" });
    await friend(who, "Noah");
    const dinner = { ...promiseCard("Dinner with Noah", "2033-09-16"), friends: [{ name: "Noah", friend: "f2", between: [] }], countsAs: "meet_up" };
    next.cards = [{ ...dinner, time: "20:00" }];
    const actionId = randomUUID();
    const message = { actionId, text: "dinner with Noah on Friday at 8pm", spoken: false, turns: [] };
    expect((await call(who, "POST", "/v1/agent/messages", message)).json()).toMatchObject({
      line: `You already have "Dinner" with Rachel on Fri at 7 PM. Do you still want to make this one?`,
      answer: { kind: "talk", cards: [{ kind: "promise", what: "Dinner with Noah", time: "20:00" }] },
    });
    expect((await call(who, "POST", "/v1/agent/saved", { actionId, card: 0, kind: "promise", edited: [] })).statusCode).toBeLessThan(300);
    next.cards = [{ ...dinner, time: "21:00" }];
    expect((await tell(who, "dinner with Noah on Friday at 9pm")).json()).toMatchObject({ line: "Here's a plan for Noah.", answer: { kind: "cards" } });
  });
});

describe("what a line about a clash says", () => {
  const two = async () => {
    const { who, rachel } = await timWithRachel();
    await make(who, { friendIds: [rachel], day: "2033-09-16", time: "19:00", text: "Call 555-123-4567", countsAs: "call" });
    await make(who, { friendIds: [rachel], day: "2033-09-17", time: "11:00", text: "Brunch", countsAs: "meet_up" });
    return who;
  };
  const drinks = (over: object) => ({ ...promiseCard("Drinks", "2033-09-16"), friends: [], countsAs: "meet_up", time: "20:00", ...over });

  // Break: only the first of two clashes named, so the second is double-booked; or a saved title's phone number kept in
  // the log (from /code-review).
  it("names every saved plan in the way, and logs no phone number", async () => {
    const who = await two();
    next.cards = [drinks({}), drinks({ what: "Lunch", day: "2033-09-17", dayAsDate: "2033-09-17", time: "11:30" })];
    const { line } = (await tell(who, "drinks Friday at 8 and lunch Saturday at 11:30")).json<{ line: string }>();
    expect(line).toBe(`You already have "Call 555-123-4567" with Rachel on Fri at 7 PM and "Brunch" with Rachel on Sat at 11 AM. Do you still want to make these?`);
    const { rows } = await pool.query<{ output_text: string }>("select output_text from ai_calls where user_id = $1 and purpose = 'tell'", [who.id]);
    expect(rows[0]?.output_text).toContain("Brunch");
    expect(rows[0]?.output_text).not.toContain("555-123-4567");
  });

  // Break: no warning for a new card at the same time as another open one (from /code-review).
  it("warns about a new card, whatever else is open, and not again for a change that keeps the time", async () => {
    const who = await two();
    const open = { ref: "card-1", kind: "promise", what: "Movie", details: "", day: "2033-09-16", time: "20:00", friendIds: [], countsAs: "meet_up", pings: [] };
    const line = async (ref: string) => {
      next.cards = [drinks({ ref })];
      const sentBack = await call(who, "POST", "/v1/agent/messages", { actionId: randomUUID(), text: "drinks Friday at 8", spoken: false, turns: [], cards: [open] });
      return sentBack.json<{ line: string }>().line;
    };
    expect(await line("")).toContain("You already have");
    expect(await line("1")).not.toContain("You already have");
  });

  // Break: "Who is Sam?" with two Sams, or the question cut from a long reply (from /code-review).
  it("still asks which friend you mean, however long the talk was", async () => {
    const who = await two();
    await friend(who, "Sam K.");
    await friend(who, "Sam L.");
    next.cards = [];
    await tell(who, "hi");
    const listed = (sent.at(-1)?.system as { text: string }[])[1]?.text.split("\n")[1] ?? "[]";
    const sams = (JSON.parse(listed) as { ref: string; name: string }[]).filter((f) => f.name.startsWith("Sam")).map((f) => f.ref);
    next.cards = [drinks({ friends: [{ name: "Sam", friend: "", between: sams }] })];
    const asks = /^You already have "Call 555-123-4567" with Rachel on Fri at 7 PM\. .*Which Sam do you mean, Sam K\. or Sam L\.\?$/;
    expect((await tell(who, "drinks with Sam Friday at 8")).json<{ line: string }>().line).toMatch(asks);
    next.talk = "That sounds like a good night out. ".repeat(10).trim();
    expect((await tell(who, "drinks with Sam Friday at 8, what do you think")).json<{ line: string }>().line).toMatch(asks);
    next.talk = null;
  });
});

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
});
