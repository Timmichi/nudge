import { randomUUID } from "node:crypto";
import Anthropic from "@anthropic-ai/sdk";
import type { Message, MessageCreateParamsNonStreaming } from "@anthropic-ai/sdk/resources/messages";
import pg from "pg";
import { afterAll, beforeEach, describe, expect, it } from "vitest";
import type { Ai } from "../../src/modules/ai/nudges.js";
import { draftText, type DraftAsk } from "../../src/modules/ai/text-draft.js";

// A Text draft's call to Anthropic (specs/007-hold-drop, "Show up now"; nudge-rebuild-spec section 5, job 3):
// Anthropic is faked, ai_calls is the real table. The calls happen in May 2031, which only this test uses and clears.
const pool = new pg.Pool({ connectionString: process.env.DATABASE_URL, max: 2 });
// Wed May 14 2031, 3 PM in New York.
const NOW = new Date("2031-05-14T19:00:00Z");

const clearMonth = () => pool.query("delete from ai_calls where created_at >= '2031-05-01' and created_at < '2031-06-01'");
beforeEach(clearMonth);
afterAll(async () => {
  await clearMonth();
  await pool.end();
});

// A user with a Text bubble, and the ids a draft call is logged with.
async function newUser() {
  const id = randomUUID();
  await pool.query("insert into users (id, time_zone) values ($1, 'America/New_York')", [id]);
  const bubble = await pool.query<{ id: string }>(
    "insert into bubbles (kind, text, counts_as, day) values ('promise', 'Ask about the interview', 'text', '2031-05-14') returning id",
  );
  const draft = { bubbleId: bubble.rows[0]?.id ?? "", actionId: randomUUID() };
  return { user: { id, timeZone: "America/New_York" }, draft };
}
const logged = async (userId: string) =>
  (
    await pool.query<{ purpose: string; result: string; bubble_id: string | null; action_id: string | null }>(
      "select purpose, result, bubble_id, action_id from ai_calls where user_id = $1",
      [userId],
    )
  ).rows;

function fakeAnthropic(reply: Message | Error) {
  const sent: { request: MessageCreateParamsNonStreaming; within: number | undefined }[] = [];
  const ai: Ai = {
    ask: (request, within) => {
      sent.push({ request, within });
      return reply instanceof Error ? Promise.reject(reply) : Promise.resolve(reply);
    },
    report: () => undefined,
  };
  return { ai, sent };
}
const answer = (text: string, stop: Message["stop_reason"] = "end_turn"): Message =>
  ({
    id: "msg_test",
    type: "message",
    role: "assistant",
    model: "claude-haiku-5-5",
    content: [{ type: "text", text: JSON.stringify({ text }), citations: null }],
    stop_reason: stop,
    stop_sequence: null,
    usage: { input_tokens: 300, output_tokens: 60 },
  }) as Message;

const ask: DraftAsk = { shortName: "Noah", what: "Ask about the interview", details: "It was on Tuesday.", countsAs: "text" };
const userContent = (sent: { request: MessageCreateParamsNonStreaming }[]): unknown => {
  const content = sent[0]?.request.messages[0]?.content;
  return typeof content === "string" ? JSON.parse(content) : content;
};

describe("draftText", () => {
  // Section 5: "for a text draft the bubble's what and details", the friend's short name, and a redo's words as data.
  // Break: the redo's words not sent, sent in the system prompt (where they'd read as rules), or the call logged
  // without its bubble and actionId (drafts couldn't be counted per bubble, or a resend recognised).
  it("sends the friend, what, details and your words as data, and logs the call with its bubble and actionId", async () => {
    const { user, draft } = await newUser();
    const anthropic = fakeAnthropic(answer("  Hey Noah, how did Tuesday go?  "));
    expect(await draftText(anthropic.ai, pool, user, { ...ask, tell: "mention coffee" }, draft, NOW)).toEqual({
      status: "drafted",
      text: "Hey Noah, how did Tuesday go?",
    });
    expect(userContent(anthropic.sent)).toEqual({ friend: "Noah", what: ask.what, details: ask.details, kind: "text", tell: "mention coffee" });
    expect(JSON.stringify(anthropic.sent[0]?.request.system)).not.toContain("coffee");
    expect(await logged(user.id)).toEqual([{ purpose: "text_draft", result: "ok", bubble_id: draft.bubbleId, action_id: draft.actionId }]);
  });

  // The answer is checked before it's used: 1 to 500 characters (bubbles.draft_text), and a refusal is no draft.
  // Break: an empty or over-long draft passed on (the save fails), or a refusal answered as words.
  it.each([
    ["an empty answer", answer("   "), "bad_answer"],
    ["an answer over 500 characters", answer("a".repeat(501)), "bad_answer"],
    ["a refusal", answer("", "refusal"), "refused"],
  ])("answers nudge_unavailable to %s", async (_case, reply, result) => {
    const { user, draft } = await newUser();
    expect(await draftText(fakeAnthropic(reply).ai, pool, user, ask, draft, NOW)).toEqual({ status: "nudge_unavailable" });
    expect(await logged(user.id)).toMatchObject([{ result }]);
  });

  // As a reroll: at most 15 seconds, and a failed call costs nothing. Break: waiting the nightly job's 5 minutes.
  it("gives up after 15 seconds", async () => {
    const { user, draft } = await newUser();
    const anthropic = fakeAnthropic(new Anthropic.APIUserAbortError());
    expect(await draftText(anthropic.ai, pool, user, ask, draft, NOW)).toEqual({ status: "nudge_unavailable" });
    expect(anthropic.sent[0]?.within).toBe(15_000);
    expect(await logged(user.id)).toMatchObject([{ result: "failed", action_id: draft.actionId }]);
  });

  // Section 5: drafts count toward the 40 a day. Break: a call made over the cap, or the capped row logged without
  // its actionId (the database refuses it, so the request fails instead of answering daily_limit).
  it("answers daily_limit at your 40 calls today, with no call made", async () => {
    const { user, draft } = await newUser();
    await pool.query(
      `insert into ai_calls (user_id, purpose, model, input_tokens, output_tokens, cost_usd, result, created_at)
       select $1, 'reroll', 'claude-haiku-5-5', 300, 60, 0.00006, 'ok', '2031-05-14T12:00:00Z' from generate_series(1, 40)`,
      [user.id],
    );
    const anthropic = fakeAnthropic(answer("Hey"));
    expect(await draftText(anthropic.ai, pool, user, ask, draft, NOW)).toEqual({ status: "daily_limit" });
    expect(anthropic.sent).toEqual([]);
  });

  // The key comes from the environment only. Break: drafting without one failing some other way.
  it("answers nudge_unavailable without a key", async () => {
    const { user, draft } = await newUser();
    expect(await draftText(null, pool, user, ask, draft, NOW)).toEqual({ status: "nudge_unavailable" });
  });
});
