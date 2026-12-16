import { randomUUID } from "node:crypto";
import Anthropic from "@anthropic-ai/sdk";
import type { Message, MessageCreateParamsNonStreaming } from "@anthropic-ai/sdk/resources/messages";
import pg from "pg";
import { afterAll, beforeAll, beforeEach, describe, expect, it, vi } from "vitest";
import type { Ai } from "../../src/modules/ai/nudges.js";
import { testAccounts, type TestAccounts } from "../support/accounts.js";
import { promiseHelpers, type Signed } from "../support/promises.js";

// POST /v1/bubbles/:id/draft (specs/007-hold-drop, "Show up now", "The API", decision B). Anthropic and the clock are
// faked; the database and the rest are real. Expected from the spec: Text bubbles only, for a friend on it; the first
// draft and 3 new (like the dice); 409 no_drafts_left, daily_limit, nudge_unavailable, not_open; a resent actionId
// answers the saved draft with no call, even at the limit; draft_replaced when it's for another friend now or cleared.
const pool = new pg.Pool({ connectionString: process.env.DATABASE_URL, max: 2 });

// Anthropic, faked: answers each call with the next reply (or throws it, or waits for it), and keeps what it was sent.
const replies: (Message | Error | Promise<Message>)[] = [];
const sent: MessageCreateParamsNonStreaming[] = [];
const ai: Ai = {
  ask: (request) => {
    sent.push(request);
    const reply = replies.shift();
    if (reply === undefined) return Promise.reject(new Error("no reply set"));
    return reply instanceof Error ? Promise.reject(reply) : Promise.resolve(reply);
  },
  report: () => undefined,
};
const answer = (text: string): Message =>
  ({
    id: "msg_test",
    type: "message",
    role: "assistant",
    model: "claude-haiku-5-5",
    content: [{ type: "text", text: JSON.stringify({ text }), citations: null }],
    stop_reason: "end_turn",
    stop_sequence: null,
    usage: { input_tokens: 300, output_tokens: 60 },
  }) as Message;

let accounts: TestAccounts;
const { call: request, signedUp, friend, make } = promiseHelpers(() => accounts);
const draft = (who: Signed, id: string, friendId: string, body: Record<string, unknown> = {}) =>
  request(who, "POST", `/v1/bubbles/${id}/draft`, { actionId: randomUUID(), friendId, ...body });
// A change (E): what to change and the words in the bubble now.
const change = (who: Signed, id: string, friendId: string, asked: string, current: string, actionId: string = randomUUID()) =>
  request(who, "POST", `/v1/bubbles/${id}/draft`, { actionId, friendId, change: asked, current });
const result = async (reply: ReturnType<typeof draft>): Promise<[number, unknown]> => {
  const r = await reply;
  return [r.statusCode, r.json<unknown>()];
};

// Los Angeles (UTC-8). Thursday 10 December 2026, 10 am there.
const la = (local: string) => new Date(new Date(`${local}Z`).getTime() + 8 * 3600_000);
let a: Signed;
let sam: string;
let priya: string;

// A Text promise, today unless a day is given, with Sam unless others are given.
const textPromise = async (friendIds = [sam], day = "2026-12-10", countsAs = "text"): Promise<string> =>
  (await make(a, { friendIds, day, text: "Ask about the interview", details: "It was on Tuesday.", countsAs })).json<{ id: string }>()
    .id;

// 40 AI calls today already (F5's cap).
const atDailyLimit = () =>
  pool.query(
    `insert into ai_calls (user_id, purpose, model, input_tokens, output_tokens, cost_usd, result, created_at)
     select $1, 'reroll', 'claude-haiku-5-5', 1500, 400, 0.00035, 'ok', $2 from generate_series(1, 40)`,
    [a.id, la("2026-12-10T09:00:00")],
  );

beforeAll(async () => {
  accounts = await testAccounts(pool, { ai });
});

beforeEach(async () => {
  replies.length = 0;
  sent.length = 0;
  accounts.clock.now = la("2026-12-10T10:00:00");
  a = await signedUp("America/Los_Angeles");
  sam = await friend(a, "Sam");
  priya = await friend(a, "Priya");
});

afterAll(async () => {
  await accounts.app.close();
  await pool.end();
});

describe("POST /v1/bubbles/:id/draft", () => {
  // Decision B and E: 4 drafts in all, the first plus 3 changes; "a first draft for another friend uses one too".
  // (What is sent: ai-text-draft.test.ts.) Break: a fifth draft allowed, or the count not going down.
  it("gives the first draft and 3 changes, then no_drafts_left", async () => {
    const both = await textPromise([sam, priya]);
    replies.push(answer("Hey Sam! How did the interview go?"), answer("Sam!! How did it go?"));
    replies.push(answer("Hey Priya! How did the interview go?"), answer("Priya, news?"));
    expect(await result(draft(a, both, sam))).toEqual([200, { text: "Hey Sam! How did the interview go?", draftsLeft: 3 }]);
    expect(await result(change(a, both, sam, "warmer", "Hey Sam! How did it go?"))).toEqual([200, { text: "Sam!! How did it go?", draftsLeft: 2 }]);
    expect((await result(draft(a, both, priya)))[1]).toMatchObject({ draftsLeft: 1 });
    expect((await result(change(a, both, priya, "shorter", "Hey Priya!")))[1]).toMatchObject({ draftsLeft: 0 });
    expect(await result(change(a, both, priya, "casual", "Priya, news?"))).toEqual([409, { error: "no_drafts_left" }]);
    expect(sent).toHaveLength(4);
  });

  // "A resent actionId that already got a draft answers the saved draft, with no AI call and no draft used, even at
  // the limit". Break: a resend calling Nudge again, using a draft, or refused at the limit.
  it("answers a resend with the saved draft and no call, even after the last draft and at the daily limit", async () => {
    const id = await textPromise();
    for (const text of ["One", "Two", "Three"]) replies.push(answer(text));
    for (let i = 0; i < 3; i += 1) await draft(a, id, sam);
    replies.push(answer("Four"));
    const last = { actionId: randomUUID(), friendId: sam };
    expect(await result(request(a, "POST", `/v1/bubbles/${id}/draft`, last))).toEqual([200, { text: "Four", draftsLeft: 0 }]);
    await atDailyLimit();
    expect(await result(request(a, "POST", `/v1/bubbles/${id}/draft`, last))).toEqual([200, { text: "Four", draftsLeft: 0 }]);
    expect(sent).toHaveLength(4);
  });

  // "A resent actionId whose call failed is tried again like a new one"; nudge_unavailable when the AI fails, with no
  // draft used. Break: a failed call counted as a draft, or its resend answered with nothing.
  it("answers nudge_unavailable when the call fails, and tries a resend again", async () => {
    const id = await textPromise();
    const body = { actionId: randomUUID(), friendId: sam };
    replies.push(new Anthropic.APIConnectionTimeoutError(), answer("Hey Sam!"));
    expect(await result(request(a, "POST", `/v1/bubbles/${id}/draft`, body))).toEqual([409, { error: "nudge_unavailable" }]);
    expect(await result(request(a, "POST", `/v1/bubbles/${id}/draft`, body))).toEqual([200, { text: "Hey Sam!", draftsLeft: 3 }]);
  });

  // "If that draft is now for another friend, or was cleared (the bubble deleted and restored), 409 draft_replaced."
  // Break: a resend answering a draft written for someone else, or words deleted with the bubble coming back.
  it("answers draft_replaced when the saved draft is for another friend now, or was cleared", async () => {
    const both = await textPromise([sam, priya]);
    const forSam = { actionId: randomUUID(), friendId: sam };
    replies.push(answer("Hey Sam!"), answer("Hey Priya!"));
    await request(a, "POST", `/v1/bubbles/${both}/draft`, forSam);
    expect((await result(draft(a, both, priya)))[1]).toEqual({ text: "Hey Priya!", draftsLeft: 2 });
    expect(await result(request(a, "POST", `/v1/bubbles/${both}/draft`, forSam))).toEqual([409, { error: "draft_replaced" }]);

    const tomorrow = await textPromise([sam], "2026-12-11");
    const body = { actionId: randomUUID(), friendId: sam };
    replies.push(answer("See you tomorrow!"));
    await request(a, "POST", `/v1/bubbles/${tomorrow}/draft`, body);
    expect((await request(a, "DELETE", `/v1/bubbles/${tomorrow}`)).statusCode).toBe(204);
    expect(await result(request(a, "POST", `/v1/bubbles/${tomorrow}/draft`, body))).toEqual([409, { error: "not_open" }]);
    expect((await request(a, "POST", `/v1/bubbles/${tomorrow}/restore`)).statusCode).toBe(200);
    expect(await result(request(a, "POST", `/v1/bubbles/${tomorrow}/draft`, body))).toEqual([409, { error: "draft_replaced" }]);
  });

  // "After the bubble is done or deleted, 409 not_open." Break: drafting for a bubble already kept, or its old words
  // answered to a resend after it was done, or the draft kept.
  it("answers not_open once it's done, even to a resend", async () => {
    const id = await textPromise();
    const body = { actionId: randomUUID(), friendId: sam };
    replies.push(answer("Hey Sam!"));
    await request(a, "POST", `/v1/bubbles/${id}/draft`, body);
    expect((await request(a, "POST", `/v1/bubbles/${id}/done`, { actionId: randomUUID() })).statusCode).toBe(200);
    expect(await result(request(a, "POST", `/v1/bubbles/${id}/draft`, body))).toEqual([409, { error: "not_open" }]);
    expect(await result(draft(a, id, sam))).toEqual([409, { error: "not_open" }]);
    const kept = await pool.query("select draft_text, draft_friend_id from bubbles where id = $1", [id]);
    expect(kept.rows).toEqual([{ draft_text: null, draft_friend_id: null }]);
  });

  // "Done covers only the friends picked": keeping Sam's part leaves Priya's draft, still open for her. Break: any
  // done clearing the draft, so Priya's resend answers draft_replaced and costs another draft.
  it("keeps another friend's draft when only one part is done", async () => {
    const both = await textPromise([sam, priya]);
    const forPriya = { actionId: randomUUID(), friendId: priya };
    replies.push(answer("Hey Priya!"));
    await request(a, "POST", `/v1/bubbles/${both}/draft`, forPriya);
    expect((await request(a, "POST", `/v1/bubbles/${both}/done`, { actionId: randomUUID(), friendIds: [sam] })).statusCode).toBe(200);
    expect(await result(request(a, "POST", `/v1/bubbles/${both}/draft`, forPriya))).toEqual([200, { text: "Hey Priya!", draftsLeft: 3 }]);
  });

  // A resend never answers words that no longer fit the bubble. Break: a draft answered after its friend was taken off
  // the promise, or after it stopped being a Text.
  it("answers draft_replaced once the friend is off it or it's no longer a Text", async () => {
    const both = await textPromise([sam, priya], "2026-12-11");
    const forPriya = { actionId: randomUUID(), friendId: priya };
    const forSam = { actionId: randomUUID(), friendId: sam };
    replies.push(answer("Hey Priya!"), answer("Hey Sam!"));
    await request(a, "POST", `/v1/bubbles/${both}/draft`, forPriya);
    expect((await request(a, "PATCH", `/v1/bubbles/${both}`, { friendIds: [sam] })).statusCode).toBe(200);
    expect(await result(request(a, "POST", `/v1/bubbles/${both}/draft`, forPriya))).toEqual([409, { error: "draft_replaced" }]);
    await request(a, "POST", `/v1/bubbles/${both}/draft`, forSam);
    expect((await request(a, "PATCH", `/v1/bubbles/${both}`, { countsAs: "call" })).statusCode).toBe(200);
    expect(await result(request(a, "POST", `/v1/bubbles/${both}/draft`, forSam))).toEqual([409, { error: "draft_replaced" }]);
  });

  // "Text kind only", also when the kind changes while the call is out. Break: a Call bubble getting a text draft.
  it("saves no draft when it stops being a Text while the call is out", async () => {
    const id = await textPromise();
    let answerIt: (m: Message) => void = () => undefined;
    replies.push(new Promise((resolve) => (answerIt = resolve)));
    const drafting = result(draft(a, id, sam));
    await vi.waitFor(() => {
      expect(sent).toHaveLength(1);
    });
    expect((await request(a, "PATCH", `/v1/bubbles/${id}`, { countsAs: "call" })).statusCode).toBe(200);
    answerIt(answer("Hey Sam!"));
    expect(await drafting).toEqual([400, { error: "bad_request" }]);
    const kept = await pool.query("select draft_text from bubbles where id = $1", [id]);
    expect(kept.rows).toEqual([{ draft_text: null }]);
  });

  // Section 5: 40 calls a Nudge day; "at the cap no call is made". Break: a call made over the cap, or the 409 missing.
  it("answers daily_limit at 40 calls today, with no call made", async () => {
    const id = await textPromise();
    await atDailyLimit();
    expect(await result(draft(a, id, sam))).toEqual([409, { error: "daily_limit" }]);
    expect(sent).toHaveLength(0);
  });

  // "Text kind only"; with several friends Text starts with who (one friend on it); never a promise to yourself.
  // Break: drafting for a Call, for someone not on the bubble or for nobody, or for someone else's bubble.
  it("refuses another kind, a friend not on it, a promise to yourself, and anyone else's bubble", async () => {
    const call = await textPromise([sam], "2026-12-10", "call");
    const id = await textPromise();
    const yourself = await textPromise([]);
    const b = await signedUp("America/Los_Angeles");
    expect(await result(draft(a, call, sam))).toEqual([400, { error: "bad_request" }]);
    expect(await result(draft(a, id, priya))).toEqual([400, { error: "bad_request" }]);
    expect(await result(draft(a, yourself, sam))).toEqual([400, { error: "bad_request" }]);
    expect(await result(draft(b, id, sam))).toEqual([404, { error: "not_found" }]);
    expect(sent).toHaveLength(0);
  });
});
