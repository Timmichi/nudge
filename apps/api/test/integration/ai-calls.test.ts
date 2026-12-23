import { randomUUID } from "node:crypto";
import pg from "pg";
import { afterAll, beforeEach, describe, expect, it } from "vitest";
import { capHit, logCall, type AiUser } from "../../src/modules/ai/calls.js";
import { numbersFor, VoyageError } from "../../src/modules/ai/voyage.js";

// The AI's caps and its log (specs/006-nudges "The nightly job and the AI"), on the real ai_calls table. The calls
// happen in February to April 2031, which only the AI tests use and each test clears first, so the app-wide monthly
// count starts at 0.
const pool = new pg.Pool({ connectionString: process.env.DATABASE_URL, max: 2 });
// Fri Mar 14 2031, 3 PM in New York.
const NOW = new Date("2031-03-14T19:00:00Z");

const clearMonths = () =>
  pool.query("delete from ai_calls where created_at >= '2031-02-01' and created_at < '2031-05-01'");
beforeEach(clearMonths);
afterAll(async () => {
  await clearMonths();
  await pool.end();
});

async function newUser(): Promise<AiUser> {
  const id = randomUUID();
  await pool.query("insert into users (id, time_zone) values ($1, 'America/New_York')", [id]);
  return { id, timeZone: "America/New_York" };
}

// `count` calls already made at `at`, by `userId` (null: a deleted account's); a tell or look_up call has its message's actionId.
const made = (userId: string | null, count: number, result: string, at: string, purpose = "nightly_nudges") =>
  pool.query(
    `insert into ai_calls (user_id, purpose, model, input_tokens, output_tokens, cost_usd, result, created_at, action_id)
     select $1, $5, 'claude-haiku-5-5', 1500, 400, 0.00035, $2, $3, case when $5 in ('tell', 'look_up') then gen_random_uuid() end
     from generate_series(1, $4)`,
    [userId, result, at, count, purpose],
  );

describe("logCall", () => {
  // Spec: $0.10 and $0.50 per million tokens, so 1,500 in and 400 out is $0.00035; the pricing page: a prompt over
  // 100,000 tokens pays $0.50 and $2.50 for the whole request. Break: a float cost, or one price for every prompt.
  it("log each call with its exact cost", async () => {
    const user = await newUser();
    const call = { userId: user.id, purpose: "nightly_nudges" as const, result: "ok" as const };
    await logCall(pool, { ...call, inputTokens: 1500, outputTokens: 400 }, NOW);
    await logCall(pool, { ...call, inputTokens: 100_001, outputTokens: 400 }, NOW);
    await logCall(pool, { ...call, inputTokens: 0, outputTokens: 0, result: "capped" }, NOW);
    const logged = await pool.query(
      `select result, input_tokens, cost_usd::text as cost, created_at from ai_calls where user_id = $1
       order by cost_usd desc`,
      [user.id],
    );
    expect(logged.rows).toEqual([
      { result: "ok", input_tokens: 100_001, cost: "0.0510005", created_at: NOW },
      { result: "ok", input_tokens: 1500, cost: "0.00035", created_at: NOW },
      { result: "capped", input_tokens: 0, cost: "0", created_at: NOW },
    ]);
  });

  // Question G. Break: the insert refused (the account's row is gone), so a call Anthropic charged for is lost from the
  // month's count and the night stops with an error.
  it("log the call of an account deleted while it was out, with no owner", async () => {
    const user = await newUser();
    await pool.query("delete from users where id = $1", [user.id]);
    const call = { userId: user.id, purpose: "nightly_nudges" as const, inputTokens: 1500, outputTokens: 400 };
    await logCall(pool, { ...call, result: "ok" }, NOW);
    const month = await pool.query("select user_id, cost_usd::text as cost from ai_calls where created_at = $1", [NOW]);
    expect(month.rows).toEqual([{ user_id: null, cost: "0.00035" }]);
  });
});

describe("logCall for a message", () => {
  // Spec 010, decision 10: a message's call keeps its words 14 days, by its actionId, so a resend is recognised; an
  // account deleted while the call was out keeps none (ai_calls_words). Break: the words or actionId not saved, or the
  // insert refused for a deleted account.
  it("log a message's actionId and words, and no words for a deleted account", async () => {
    const user = await newUser();
    const gone = await newUser();
    await pool.query("delete from users where id = $1", [gone.id]);
    const actionId = randomUUID();
    const call = { purpose: "tell" as const, result: "ok" as const, inputTokens: 900, outputTokens: 200, actionId };
    const words = { input: "Dinner with Noah Fri 7", output: '{"outcome":"off_topic"}' };
    await logCall(pool, { ...call, userId: user.id, words }, NOW);
    await logCall(pool, { ...call, userId: gone.id, words, actionId: randomUUID() }, NOW);
    const rows = await pool.query(
      `select user_id, action_id, input_text, output_text from ai_calls where purpose = 'tell' and created_at = $1
       order by user_id nulls last`,
      [NOW],
    );
    expect(rows.rows).toEqual([
      { user_id: user.id, action_id: actionId, input_text: words.input, output_text: words.output },
      { user_id: null, action_id: expect.any(String) as string, input_text: null, output_text: null },
    ]);
  });
});

describe("numbersFor", () => {
  // Spec 015: "Each request is one embed row in ai_calls: tokens, cost, time and result, never words." $0.02 per million
  // tokens. Break: Claude's model or price on it, a failed request not logged, or the line's words kept.
  it("logs a request to Voyage AI with its cost, whatever came of it, and no words", async () => {
    const user = await newUser();
    const ask = (voyage: Parameters<typeof numbersFor>[0]) => numbersFor(voyage, pool, user.id, ["Priya has knee surgery"], "document", 1000);
    const numbers = [new Int8Array(512)];
    expect(await ask(() => Promise.resolve({ vectors: numbers, tokens: 1500 }))).toBe(numbers);
    await expect(ask(() => Promise.reject(new VoyageError("bad_answer", "no")))).rejects.toThrow("no");
    await expect(ask(() => Promise.reject(new VoyageError("failed", "down")))).rejects.toThrow("down");
    const rows = await pool.query(
      `select purpose, model, input_tokens, output_tokens, cost_usd::text as cost, result, duration_ms >= 0 as timed, input_text, output_text
       from ai_calls where user_id = $1 order by result desc`,
      [user.id],
    );
    const row = { purpose: "embed", model: "voyage-4-lite", input_tokens: 0, output_tokens: 0, cost: "0", timed: true, input_text: null, output_text: null };
    expect(rows.rows).toEqual([{ ...row, input_tokens: 1500, cost: "0.00003", result: "ok" }, { ...row, result: "failed" }, { ...row, result: "bad_answer" }]);
  });
});

// Which cap a call now would go over: your day ("day", back at 3 AM) or the app's month ("month"); null for none.
describe("capHit", () => {
  // Spec: 40 calls per account a Nudge day. A refusal and a bad answer were answered (and charged), so they count.
  // Break: no daily cap, or one that stops a call early.
  it("stop at 40 answered calls today", async () => {
    const user = await newUser();
    await made(user.id, 37, "ok", "2031-03-14T13:00:00Z");
    await made(user.id, 1, "refused", "2031-03-14T13:00:00Z");
    await made(user.id, 1, "bad_answer", "2031-03-14T13:00:00Z");
    expect(await capHit(pool, user, NOW, "nightly_nudges")).toBeNull();
    await made(user.id, 1, "ok", "2031-03-14T13:00:00Z");
    expect(await capHit(pool, user, NOW, "nightly_nudges")).toBe("day");
    // Someone else's day is their own.
    expect(await capHit(pool, await newUser(), NOW, "nightly_nudges")).toBeNull();
  });

  // Break: counting failed and capped calls, so a night of outages uses up the day; or requests to Voyage AI (spec 015),
  // so searching notes uses up tomorrow's nudges.
  it("not count failed or capped calls, or Voyage AI's", async () => {
    const user = await newUser();
    await made(user.id, 40, "ok", "2031-03-14T13:00:00Z", "embed");
    await made(user.id, 40, "failed", "2031-03-14T13:00:00Z");
    await made(user.id, 40, "capped", "2031-03-14T13:00:00Z");
    expect(await capHit(pool, user, NOW, "nightly_nudges")).toBeNull();
  });

  // Spec 010, decision 4 (talk first): one message is one of the chat's 100, and the safety check beside it is logged
  // but doesn't count; off-topic, can't help and crisis answers were charged, so they count. Break: screen rows counted
  // (a message uses two), or the agent's new results left out (free messages past the cap).
  it("count the agent's answered messages, never its safety checks", async () => {
    const user = await newUser();
    await made(user.id, 97, "ok", "2031-03-14T13:00:00Z", "tell");
    await made(user.id, 40, "ok", "2031-03-14T13:00:00Z", "screen");
    await made(user.id, 40, "blocked", "2031-03-14T13:00:00Z", "screen");
    await made(user.id, 1, "off_topic", "2031-03-14T13:00:00Z", "tell");
    await made(user.id, 1, "cannot_help", "2031-03-14T13:00:00Z", "tell");
    expect(await capHit(pool, user, NOW, "tell")).toBeNull();
    await made(user.id, 1, "crisis", "2031-03-14T13:00:00Z", "tell");
    expect(await capHit(pool, user, NOW, "tell")).toBe("day");
  });

  // Talk first (spec 010, "Decided", 2026-12-20): chat messages, Tidy counted in them, get 100 a day of their own;
  // nightly nudges, rerolls and Text drafts keep their 40. Break: one count for both, so a long talk stops tomorrow's
  // nudges and rerolls, or 40 rerolls stop the chat.
  it("give the chat 100 a day of its own, apart from the other 40", async () => {
    const user = await newUser();
    await made(user.id, 98, "ok", "2031-03-14T13:00:00Z", "tell");
    await made(user.id, 1, "ok", "2031-03-14T13:00:00Z", "tidy");
    expect([await capHit(pool, user, NOW, "tell"), await capHit(pool, user, NOW, "reroll")]).toEqual([null, null]);
    await made(user.id, 1, "ok", "2031-03-14T13:00:00Z", "tidy");
    expect([await capHit(pool, user, NOW, "tidy"), await capHit(pool, user, NOW, "text_draft")]).toEqual(["day", null]);
    const other = await newUser();
    await made(other.id, 39, "ok", "2031-03-14T13:00:00Z", "reroll");
    await made(other.id, 1, "ok", "2031-03-14T13:00:00Z", "nightly_nudges");
    expect([await capHit(pool, other, NOW, "nightly_nudges"), await capHit(pool, other, NOW, "tell")]).toEqual(["day", null]);
  });

  // Spec 010, "The loop": "Each call counts toward the 100 a day and the month." Break: look_up left with the other 40,
  // so look-ups use up tomorrow's nudges and never the chat's day.
  it("count a call that asked for look-ups in the chat's 100", async () => {
    const user = await newUser();
    await made(user.id, 49, "ok", "2031-03-14T13:00:00Z", "tell");
    await made(user.id, 50, "ok", "2031-03-14T13:00:00Z", "look_up");
    expect([await capHit(pool, user, NOW, "tell"), await capHit(pool, user, NOW, "reroll")]).toEqual([null, null]);
    await made(user.id, 1, "ok", "2031-03-14T13:00:00Z", "look_up");
    expect([await capHit(pool, user, NOW, "tell"), await capHit(pool, user, NOW, "reroll")]).toEqual(["day", null]);
  });

  // Spec 015, "Limits": Notes' reading call has 100 a day of its own, apart from the chat's and the other 40. Break: the
  // reading call counted in the chat's 100 (a long page stops the chat) or the nightly 40.
  it("give Notes' reading call 100 a day of its own", async () => {
    const user = await newUser();
    await made(user.id, 99, "ok", "2031-03-14T13:00:00Z", "read_lines");
    await made(user.id, 39, "ok", "2031-03-14T13:00:00Z", "reroll");
    expect(await Promise.all(["read_lines", "tell", "reroll"].map((p) => capHit(pool, user, NOW, p as "tell")))).toEqual([null, null, null]);
    await made(user.id, 1, "ok", "2031-03-14T13:00:00Z", "read_lines");
    await made(user.id, 99, "ok", "2031-03-14T13:00:00Z", "tell");
    expect(await Promise.all(["read_lines", "tell", "reroll"].map((p) => capHit(pool, user, NOW, p as "tell")))).toEqual(["day", null, null]);
  });

  // The day ends at 3 AM. Break: counting by the calendar date or the last 24 hours, so 2:30 AM's calls (the Nudge day
  // before) use up today's.
  it("start each day's count at 3 AM", async () => {
    const user = await newUser();
    await made(user.id, 40, "ok", "2031-03-14T06:30:00Z"); // 2:30 AM Mar 14 in New York: Mar 13's Nudge day
    expect(await capHit(pool, user, new Date("2031-03-14T06:45:00Z"), "nightly_nudges")).toBe("day"); // 2:45 AM, still Mar 13
    expect(await capHit(pool, user, new Date("2031-03-14T07:30:00Z"), "nightly_nudges")).toBeNull(); // 3:30 AM, Mar 14
  });

  // Break: one window for both counts, so the day's count starts again at midnight UTC on the 1st, part way through a
  // Nudge day (8 PM in New York).
  it("keep counting a day that runs into the next month", async () => {
    const user = await newUser();
    await made(user.id, 40, "ok", "2031-03-31T15:00:00Z"); // 11 AM Mar 31 in New York
    expect(await capHit(pool, user, new Date("2031-04-01T01:00:00Z"), "nightly_nudges")).toBe("day"); // 9 PM, still Mar 31
  });

  // Spec: 20,000 a month for the whole app, deleted accounts' calls included. Break: a cap per user only, or one
  // counting last month's calls.
  it("stop everyone at 20,000 answered calls this month", async () => {
    const user = await newUser();
    await made(null, 20_000, "ok", "2031-02-28T12:00:00Z");
    await made(null, 19_999, "ok", "2031-03-02T12:00:00Z");
    expect(await capHit(pool, user, NOW, "nightly_nudges")).toBeNull();
    await made(null, 1, "ok", "2031-03-02T12:00:00Z");
    expect(await capHit(pool, user, NOW, "nightly_nudges")).toBe("month");
    // Both: the month's, since waiting for 3 AM wouldn't help.
    await made(user.id, 40, "ok", "2031-03-14T13:00:00Z");
    expect(await capHit(pool, user, NOW, "nightly_nudges")).toBe("month");
  });
});
