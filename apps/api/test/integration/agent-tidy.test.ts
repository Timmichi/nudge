import type { Message, MessageCreateParamsNonStreaming } from "@anthropic-ai/sdk/resources/messages";
import pg from "pg";
import { afterAll, beforeAll, describe, expect, it } from "vitest";
import type { Ai } from "../../src/modules/ai/nudges.js";
import { CONSENT_VERSION } from "../../src/modules/me/users.js";
import { testAccounts, type TestAccounts } from "../support/accounts.js";
import { promiseHelpers, type Signed } from "../support/promises.js";

// Tidying and consent (specs/010-nudge-agent, "Speaking" and decision 8; tasks S4), with Anthropic faked and the real
// database. Mon Sep 15 2031, 3 PM in New York: a month only this test's calls use.
const pool = new pg.Pool({ connectionString: process.env.DATABASE_URL, max: 2 });
let accounts: TestAccounts;
const { call, signedUp } = promiseHelpers(() => accounts);
const sent: MessageCreateParamsNonStreaming[] = [];
const waits: unknown[] = [];
// What the fake Anthropic tidies the words into.
let tidiedInto = "";
const ai: Ai = {
  ask: (request, wait) => {
    sent.push(request);
    waits.push(wait);
    return Promise.resolve({
      content: [{ type: "text", text: JSON.stringify({ text: tidiedInto }), citations: null }],
      stop_reason: "end_turn",
      usage: { input_tokens: 300, output_tokens: 60 },
    } as Message);
  },
  report: () => undefined,
};

const clearMonth = () => pool.query("delete from ai_calls where created_at >= '2031-09-01' and created_at < '2031-10-01'");
beforeAll(async () => {
  await clearMonth();
  accounts = await testAccounts(pool, { ai });
  accounts.clock.now = new Date("2031-09-15T19:00:00Z");
});
afterAll(async () => {
  await clearMonth();
  await accounts.app.close();
  await pool.end();
});

const SAID = "um dinner with noah friday at 7 uh email him at noah@example.com";
const tidy = (who: Signed, text = SAID) => call(who, "POST", "/v1/agent/tidy", { text });
// The app sends the version of the words its sheet showed (spec 010, "Fixed words").
const allow = (who: Signed, yes: boolean) => call(who, "POST", "/v1/agent/consent", { allow: yes, version: CONSENT_VERSION });

describe("POST /v1/agent/tidy", () => {
  // Decision 11 and the plan: "contact details masked and restored"; the tidy row keeps no words. Break: the email sent
  // to the AI, lost from the box, or kept in the log.
  it("keeps an email through tidying, never sending it", async () => {
    const a = await signedUp("America/New_York");
    await allow(a, true);
    tidiedInto = "Dinner with Noah Friday at 7. Email him at [email 1].";
    expect((await tidy(a)).json()).toEqual({ text: "Dinner with Noah Friday at 7. Email him at noah@example.com.", tidied: true });
    expect(JSON.stringify(sent.at(-1))).not.toContain("noah@example.com");
    const rows = await pool.query("select purpose, result, input_text, output_text from ai_calls where user_id = $1", [a.id]);
    expect(rows.rows).toEqual([{ purpose: "tidy", result: "ok", input_text: null, output_text: null }]);
  });

  // The same for a number said before a time, which used to go out as typed. Break: any of it sent, or the box losing it.
  it("keeps a phone number before a time through tidying, never sending it", async () => {
    const a = await signedUp("America/New_York");
    await allow(a, true);
    tidiedInto = "Call Noah at [phone 1] 2pm.";
    expect((await tidy(a, "um call noah at 415-555-0132 2pm")).json()).toEqual({ text: "Call Noah at 415-555-0132 2pm.", tidied: true });
    expect(JSON.stringify(sent.at(-1))).not.toContain("0132");
  });

  // Spec 010, "The AI calls" (Tim 2026-12-20): the box waits on a tidy as the chat does, at most 10 seconds with one
  // retry. Break: the old 15 seconds with two, or the nightly job's 5 minutes.
  it("waits at most 10 seconds for a tidy, with one retry", async () => {
    const a = await signedUp("America/New_York");
    await allow(a, true);
    tidiedInto = "Dinner with Noah Friday at 7.";
    await tidy(a);
    expect(waits.at(-1)).toEqual({ within: 10_000, retries: 1 });
  });

  // Plan: "falls back to the raw words"; a tidy that lost your email would drop it. Without Allow, no call at all.
  // Break: the tidied words shown without the email, or a call made before Allow.
  it("keeps the raw words when a marker is lost, and makes no call before Allow", async () => {
    const a = await signedUp("America/New_York");
    const calls = sent.length;
    expect((await tidy(a)).json()).toEqual({ text: SAID, tidied: false });
    expect(sent.length).toBe(calls);
    await allow(a, true);
    tidiedInto = "Dinner with Noah Friday at 7.";
    expect((await tidy(a)).json()).toEqual({ text: SAID, tidied: false });
  });
});

describe("POST /v1/agent/consent", () => {
  // Decision 8: Allow and Not now, shown on GET /v1/me with any pause. Break: consent not saved, Not now not taking it
  // back, or the pause hidden from the app.
  it("saves Allow and Not now, and GET /v1/me shows them and the pause", async () => {
    const a = await signedUp("America/New_York");
    const me = async () => (await call(a, "GET", "/v1/me")).json<Record<string, unknown>>();
    expect(await me()).toMatchObject({ agentConsent: false });
    expect((await allow(a, true)).statusCode).toBe(204);
    expect(await me()).toMatchObject({ agentConsent: true });
    await pool.query("update users set agent_paused_until = '2031-09-16T07:00:00Z' where id = $1", [a.id]);
    expect(await me()).toMatchObject({ agentConsent: true, agentPausedUntil: "2031-09-16T07:00:00.000Z" });
    await allow(a, false);
    expect(await me()).toMatchObject({ agentConsent: false });
  });

  // Spec 015, "Who": Voyage AI needs an Allow on version 3's words; the rest of Nudge's AI still needs version 2.
  // Break: a version 2 Allow taken as yes to Voyage AI, or no longer enough for the chat.
  it("says yes to Voyage AI only from an Allow on the words that name it", async () => {
    const a = await signedUp("America/New_York");
    const said = async (body: object) => {
      expect((await call(a, "POST", "/v1/agent/consent", body)).statusCode).toBe(204);
      const { agentConsent, searchConsent } = (await call(a, "GET", "/v1/me")).json<Record<string, unknown>>();
      return [agentConsent, searchConsent];
    };
    expect(await said({ allow: true, version: 2 })).toEqual([true, false]);
    expect(await said({ allow: true, version: 3 })).toEqual([true, true]);
    expect(await said({ allow: false })).toEqual([false, false]);
  });
});
