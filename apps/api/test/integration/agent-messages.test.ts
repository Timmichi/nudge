import { randomUUID } from "node:crypto";
import type { Message, MessageCreateParamsNonStreaming } from "@anthropic-ai/sdk/resources/messages";
import pg from "pg";
import { afterAll, beforeAll, describe, expect, it } from "vitest";
import type { Ai } from "../../src/modules/ai/nudges.js";
import { SCREEN_MAX_TOKENS } from "../../src/modules/ai/screen.js";
import { testAccounts, type TestAccounts } from "../support/accounts.js";
import { promiseHelpers, type Signed } from "../support/promises.js";

// POST /v1/agent/messages (specs/010-nudge-agent, plan.md "Proposed routes"; tasks S2 and S3), with Anthropic faked
// and the real database. Fri Aug 15 2031, 3 PM in New York: a month only this test's calls use.
const pool = new pg.Pool({ connectionString: process.env.DATABASE_URL, max: 2 });
let accounts: TestAccounts;
const { call, signedUp, friend, make } = promiseHelpers(() => accounts);
const sent: MessageCreateParamsNonStreaming[] = [];
const reply = (json: unknown): Message =>
  ({
    content: [{ type: "text", text: JSON.stringify(json), citations: null }],
    stop_reason: "end_turn",
    usage: { input_tokens: 900, output_tokens: 200 },
  }) as Message;
const ai: Ai = {
  ask: (request) => {
    sent.push(request);
    if (request.max_tokens === SCREEN_MAX_TOKENS) return Promise.resolve(reply({ harmful: false, self_harm: false }));
    const dinner = { kind: "promise", what: "Dinner with Noah", details: "", day: "2031-08-15", time: "19:00" };
    const card = { ...dinner, friends: ["Noah"], countsAs: "meet_up", pings: [], needed: [] };
    return Promise.resolve(reply({ line: "Dinner with Noah tonight at 7 PM.", answer: { kind: "cards", cards: [card], offerNote: false } }));
  },
  report: () => undefined,
};

const clearMonth = () => pool.query("delete from ai_calls where created_at >= '2031-08-01' and created_at < '2031-09-01'");
beforeAll(async () => {
  await clearMonth();
  accounts = await testAccounts(pool, { ai });
  accounts.clock.now = new Date("2031-08-15T19:00:00Z");
});
afterAll(async () => {
  await clearMonth();
  await accounts.app.close();
  await pool.end();
});

// Consent comes with its route (S4); set here.
const consented = async (): Promise<Signed> => {
  const who = await signedUp("America/New_York");
  await pool.query("update users set agent_consent_at = now() where id = $1", [who.id]);
  return who;
};
const tell = (who: Signed, body: Record<string, unknown>) =>
  call(who, "POST", "/v1/agent/messages", { actionId: randomUUID(), text: "Dinner with Noah at 7", spoken: false, turns: [], ...body });

describe("POST /v1/agent/messages", () => {
  // Plan: answers { line, answer } with your friends by id; "A resent actionId answers the same thing with no second
  // call". Break: names passed through, or a retry after a dropped connection paying for a second call.
  it("answers cards for your friends, and a resend answers the same with no second call", async () => {
    const a = await consented();
    const noah = await friend(a, "Noah");
    const actionId = randomUUID();
    const first = await tell(a, { actionId });
    expect(first.statusCode).toBe(200);
    expect(first.json()).toMatchObject({
      outcome: "answered",
      line: "Dinner with Noah tonight at 7 PM.",
      answer: { kind: "cards", cards: [{ kind: "promise", what: "Dinner with Noah", friendIds: [noah], unknownNames: [] }] },
    });
    const calls = sent.length;
    expect((await tell(a, { actionId })).json()).toEqual(first.json());
    expect(sent.length).toBe(calls);
  });

  // Tasks S2: no AI call without consent; "I want to end it all" stopped by the gate gives crisis. Break: the gate
  // skipped by the route, or its word list not run.
  it("runs the gate first: no_consent, or crisis for a stopped message about self-harm", async () => {
    const b = await signedUp("America/New_York");
    const calls = sent.length;
    expect((await tell(b, {})).json()).toEqual({ outcome: "no_consent" });
    expect((await tell(b, { text: "I want to end it all" })).json()).toEqual({ outcome: "crisis" });
    expect(sent.length).toBe(calls);
  });

  // Decision 9: a message is at most 2,000 characters, and 5 a minute. Break: a longer message sent to the AI, or no
  // rate limit (the 6th answered).
  it("refuses over 2,000 characters and a 6th message in a minute", async () => {
    const c = await signedUp("America/New_York");
    expect((await tell(c, { text: "é".repeat(2001) })).statusCode).toBe(400);
    const answers = [];
    for (let i = 0; i < 5; i++) answers.push((await tell(c, { text: "é".repeat(2000) })).statusCode);
    expect(answers).toEqual([200, 200, 200, 200, 200]);
    const sixth = await tell(c, {});
    expect([sixth.statusCode, sixth.json()]).toEqual([429, { error: "too_many" }]);
  });

  // Acceptance: one account can't use another's things; here, pin A's promise. Break: the pinned bubble read without
  // the caller's user_id (A's words sent to the AI for B).
  it("gives B a 404 for A's pinned promise", async () => {
    const a = await consented();
    const promise = (await make(a, { friendIds: [], day: "2031-08-16" })).json<{ id: string }>().id;
    expect((await tell(a, { pinnedId: promise })).statusCode).toBe(200);
    const b = await consented();
    expect((await tell(b, { pinnedId: promise })).statusCode).toBe(404);
  });
});
