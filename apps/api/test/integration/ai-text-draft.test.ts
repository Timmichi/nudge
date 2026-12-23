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

function fakeAnthropic(reply: Message | Error | ((request: MessageCreateParamsNonStreaming) => Message)) {
  const sent: { request: MessageCreateParamsNonStreaming; within: number | undefined }[] = [];
  const ai: Ai = {
    ask: (request, wait) => {
      sent.push({ request, within: wait?.within });
      return reply instanceof Error ? Promise.reject(reply) : Promise.resolve(typeof reply === "function" ? reply(request) : reply);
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

const ask: DraftAsk = { shortName: "Noah", what: "Ask about the interview", details: "It was on Tuesday.", countsAs: "text", notes: [] };
const userContent = (sent: { request: MessageCreateParamsNonStreaming }[]): unknown => {
  const content = sent[0]?.request.messages[0]?.content;
  return typeof content === "string" ? JSON.parse(content) : content;
};

describe("draftText", () => {
  // Section 5: "for a text draft the bubble's what and details", the friend's short name, and for a change "the words
  // in the bubble and the change asked for", as data. Break: the change not sent, sent in the system prompt (where it'd
  // read as rules), or the call logged without its bubble and actionId (drafts couldn't be counted per bubble).
  it("sends the friend, what, details, your words and the change as data, and logs the call with its bubble and actionId", async () => {
    const { user, draft } = await newUser();
    const anthropic = fakeAnthropic(answer("  Hey Noah, coffee soon? How did Tuesday go?  "));
    const change = { asked: "mention coffee", current: "Hey Noah, how did Tuesday go?" };
    expect(await draftText(anthropic.ai, pool, user, { ...ask, change }, draft, NOW)).toEqual({
      status: "drafted",
      text: "Hey Noah, coffee soon? How did Tuesday go?",
    });
    expect(userContent(anthropic.sent)).toEqual({
      friend: "Noah",
      what: ask.what,
      details: ask.details,
      kind: "text",
      current: "Hey Noah, how did Tuesday go?",
      change: "mention coffee",
    });
    expect(JSON.stringify(anthropic.sent[0]?.request.system)).not.toContain("coffee");
    expect(await logged(user.id)).toEqual([{ purpose: "text_draft", result: "ok", bubble_id: draft.bubbleId, action_id: draft.actionId }]);
  });

  // E: the chips are Warmer, Shorter and More casual. Break: a chip sent as the bare word, or as the wrong change.
  it.each([
    ["warmer", "Make it warmer"],
    ["shorter", "Make it shorter"],
    ["casual", "Make it more casual"],
  ])("asks the chip %s as %s", async (asked, sent) => {
    const { user, draft } = await newUser();
    const anthropic = fakeAnthropic(answer("Hey"));
    await draftText(anthropic.ai, pool, user, { ...ask, change: { asked, current: "Hi" } }, draft, NOW);
    expect(userContent(anthropic.sent)).toMatchObject({ change: sent });
  });

  // "Phone numbers and emails in them are swapped for markers before the call and put back after" (a number typed
  // into the draft survives Warmer); a date or a time isn't a number. Break: a number or address sent to Anthropic,
  // the marker left in the words, or a date masked (the change then can't touch it and is wasted).
  it("masks the phone numbers and emails in your words and puts them back", async () => {
    const { user, draft } = await newUser();
    const anthropic = fakeAnthropic(answer("So good to hear from you! Call me on [phone 1] or write to [email 1]"));
    const current = "Call me on (415) 555-0199 or write to sam@example.com, 2026-12-20, 9.30 - 10.45";
    const drafted = await draftText(anthropic.ai, pool, user, { ...ask, change: { asked: "warmer", current } }, draft, NOW);
    expect(drafted).toEqual({ status: "drafted", text: "So good to hear from you! Call me on (415) 555-0199 or write to sam@example.com" });
    expect(userContent(anthropic.sent)).toMatchObject({ current: "Call me on [phone 1] or write to [email 1], 2026-12-20, 9.30 - 10.45" });
  });

  // The same with a time right after a number, and with a number typed in pairs, which both used to go out as typed.
  // Break: either sent, or not put back exactly.
  it("masks a number before a time and one typed in pairs, and puts both back", async () => {
    const { user, draft } = await newUser();
    const anthropic = fakeAnthropic(answer("Ring [phone 1] 2pm or [phone 2], can't wait!"));
    const current = "Call 415–555–0132 2pm or +33 6 12 34 56 78";
    const drafted = await draftText(anthropic.ai, pool, user, { ...ask, change: { asked: "warmer", current } }, draft, NOW);
    expect(drafted).toEqual({ status: "drafted", text: "Ring 415–555–0132 2pm or +33 6 12 34 56 78, can't wait!" });
    expect(userContent(anthropic.sent)).toMatchObject({ current: "Call [phone 1] 2pm or [phone 2]" });
  });

  // "A marker from change is never put back (dropped if the AI returns it), so 'don't mention ana@x.com' never adds
  // the address." Break: the change's address sent to Anthropic, or put into the draft.
  it("never sends the change's own contact details, and never puts them in the words", async () => {
    const { user, draft } = await newUser();
    const anthropic = fakeAnthropic(answer("See you at 6 [email 1]"));
    const change = { asked: "don't mention ana@x.com", current: "See you at 6" };
    expect(await draftText(anthropic.ai, pool, user, { ...ask, change }, draft, NOW)).toEqual({ status: "drafted", text: "See you at 6" });
    expect(JSON.stringify(anthropic.sent)).not.toContain("ana@x.com");
  });

  // "If one of them comes back missing, it answers current unchanged, with the change still used." Break: a draft
  // that silently lost your number, or the call not counted.
  it("answers your words unchanged when your number comes back missing, the call still counted", async () => {
    const { user, draft } = await newUser();
    const anthropic = fakeAnthropic(answer("Text me soon!"));
    const change = { asked: "shorter", current: "Text me at 415-555-0199 when you land" };
    expect(await draftText(anthropic.ai, pool, user, { ...ask, change }, draft, NOW)).toEqual({ status: "drafted", text: change.current });
    expect(await logged(user.id)).toMatchObject([{ result: "ok" }]);
  });

  // Spec 010, decision 11: phone numbers and emails are stripped from everything sent; the bubble's own come back letter
  // for letter when the draft uses them. Break: the bubble's what, details or the friend's name sent as typed, the marker
  // left in the text, or the number written another way.
  it("masks the bubble's own phone numbers and emails, and puts back the ones the draft uses", async () => {
    const { user, draft } = await newUser();
    const bubble = { ...ask, shortName: "Noah 212 555 0177", what: "Send Noah my number, +1 (415) 555–0199", details: "Or my email, a$&b@example.com" };
    const anthropic = fakeAnthropic(answer("Hey Noah, my new number is [phone 1]. Text me!"));
    expect(await draftText(anthropic.ai, pool, user, bubble, draft, NOW)).toEqual({
      status: "drafted",
      text: "Hey Noah, my new number is +1 (415) 555–0199. Text me!",
    });
    expect(userContent(anthropic.sent)).toEqual({
      friend: "Noah",
      what: "Send Noah my number, [phone 1]",
      details: "Or my email, [email 1]",
      kind: "text",
    });
    const other = await draftText(fakeAnthropic(answer("[Phone 1] is me! Or [email 1]")).ai, pool, user, bubble, draft, NOW);
    expect(other).toEqual({ status: "drafted", text: "+1 (415) 555–0199 is me! Or a$&b@example.com" });
    // A marker that isn't the bubble's: no draft, instead of one with a hole or a marker.
    expect(await draftText(fakeAnthropic(answer("Hey Noah [phone 2]")).ai, pool, user, bubble, draft, NOW)).toEqual({ status: "nudge_unavailable" });
  });

  // Spec 010, decision 11: a name goes without the number saved in it. Break: "Noah [phone 1]" sent, so a draft that
  // copies the name comes back empty.
  it("drafts a text that copies the name of a friend saved with a number", async () => {
    const { user, draft } = await newUser();
    const anthropic = fakeAnthropic((request) => answer(`Hey ${(userContent([{ request }]) as { friend: string }).friend}, how did it go?`));
    const drafted = await draftText(anthropic.ai, pool, user, { ...ask, shortName: "Noah 212 555 0177" }, draft, NOW);
    expect(drafted).toEqual({ status: "drafted", text: "Hey Noah, how did it go?" });
  });

  // A change must keep the details in your words now, and may use the bubble's. "A marker from change is never put
  // back", even one the bubble has too, typed another way. Break: a change refused for leaving out the bubble's number, your own words'
  // number lost, or an address you said not to mention put in.
  it("on a change, keeps your words' details, may use the bubble's, and never uses the change's", async () => {
    const { user, draft } = await newUser();
    const bubble = { ...ask, details: "Her number is 415-555-0199, or ana@x.com" };
    const change = { asked: "warmer", current: "Call me on 650-555-0111" };
    const changed = async (text: string, asked = change.asked) => {
      const drafted = await draftText(fakeAnthropic(answer(text)).ai, pool, user, { ...bubble, change: { ...change, asked } }, draft, NOW);
      return drafted.status === "drafted" ? drafted.text : drafted.status;
    };
    expect(await changed("[Phone 1] is my number")).toBe("650-555-0111 is my number");
    const both = "Ring me on [phone 1], or Ana on [phone 2]";
    expect(await changed(both)).toBe("Ring me on 650-555-0111, or Ana on 415-555-0199");
    expect(await changed("Ring Ana on [phone 2]")).toBe(change.current);
    expect(await changed("Ring me on [phone 1], or write to [email 1]", "don't mention ana@x.com")).toBe(change.current);
    // Typed another way it has its own marker: neither that one nor the bubble's is put back.
    for (const email of ["[email 1]", "[email 2]"]) expect(await changed(`Ring me on [phone 1], or ${email}`, "don't mention Ana@X.com")).toBe(change.current);
    for (const asked of ["leave out 4155550199", "leave out +1 (415) 555-0199"]) expect(await changed(both, asked)).toBe(change.current);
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
