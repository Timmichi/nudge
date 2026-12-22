import { randomUUID } from "node:crypto";
import { readFile } from "node:fs/promises";
import pg from "pg";
import { afterAll, beforeEach, describe, expect, it } from "vitest";
import { forgetOldWords, logCall } from "../../src/modules/ai/calls.js";

// The agent's columns and checks (specs/010-nudge-agent, plan.md "Proposed tables"), before any route uses them: the
// database refuses what the spec rules out even if the API forgot. The calls happen in June 2031, which only this test
// uses and clears.
const pool = new pg.Pool({ connectionString: process.env.DATABASE_URL, max: 2 });
// Sun Jun 15 2031, noon UTC.
const NOW = new Date("2031-06-15T12:00:00Z");

const clearMonth = () => pool.query("delete from ai_calls where created_at >= '2031-06-01' and created_at < '2031-07-01'");
beforeEach(clearMonth);
afterAll(async () => {
  await clearMonth();
  await pool.end();
});

async function newUser(): Promise<string> {
  const id = randomUUID();
  await pool.query("insert into users (id, time_zone) values ($1, 'America/New_York')", [id]);
  return id;
}

interface Row {
  purpose?: string;
  result?: string;
  actionId?: string | null;
  words?: { input: string | null; output: string | null };
  at?: Date;
}
const call = async (userId: string, row: Row = {}): Promise<string> =>
  (
    await pool.query<{ id: string }>(
      `insert into ai_calls (user_id, purpose, model, input_tokens, output_tokens, cost_usd, result, action_id,
                             input_text, output_text, created_at)
       values ($1, $2, 'claude-haiku-5-5', 0, 0, 0, $3, $4, $5, $6, $7) returning id`,
      [
        userId,
        row.purpose ?? "tell",
        row.result ?? "ok",
        row.actionId === undefined ? randomUUID() : row.actionId,
        row.words?.input ?? null,
        row.words?.output ?? null,
        row.at ?? NOW,
      ],
    )
  ).rows[0]?.id ?? "";

const wordsOf = async (id: string) =>
  (
    await pool.query<{ input_text: string | null; output_text: string | null }>(
      "select input_text, output_text from ai_calls where id = $1",
      [id],
    )
  ).rows[0];

const words = { input: "Dinner with Noah Friday at 7", output: '{"line":"Here\'s a plan for Noah."}' };

describe("ai_calls for the agent", () => {
  // Plan: purposes gain tell, tidy, screen, look_up and (spec 015) read_lines; results gain off_topic, cannot_help, crisis and
  // blocked. Break: one of them left out of a check, so the agent's first call of that kind fails to log.
  it("take the agent's purposes and results", async () => {
    const userId = await newUser();
    for (const result of ["off_topic", "cannot_help", "crisis"]) await call(userId, { result });
    await call(userId, { purpose: "tidy", actionId: null });
    await call(userId, { purpose: "screen", result: "blocked" });
    await call(userId, { purpose: "screen", actionId: null });
    // Notes' reading call (spec 015, migration 0026), a background job with no actionId.
    await call(userId, { purpose: "read_lines", actionId: null });
    // A chat call that asked for look-ups (migration 0035), with its message's actionId.
    await call(userId, { purpose: "look_up" });
    await expect(call(userId, { result: "maybe" })).rejects.toThrow(/ai_calls_result/);
    await expect(call(userId, { purpose: "chat", actionId: null })).rejects.toThrow(/ai_calls_purpose/);
  });

  // Strikes toward the pause are the safety check's (decision 9). Break: a tell logged as blocked, which would then
  // count a strike for an ordinary refusal.
  it("refuse blocked on anything but the safety check", async () => {
    const userId = await newUser();
    await expect(call(userId, { result: "blocked" })).rejects.toThrow(/ai_calls_blocked/);
  });

  // "A resent actionId answers the same thing with no second call." Break: a tell logged without its actionId, so a
  // resend can't be recognised; or an actionId on a nightly call.
  it("take a tell only with its actionId, and an actionId only on a draft, a tell or its screen", async () => {
    const userId = await newUser();
    await expect(call(userId, { actionId: null })).rejects.toThrow(/ai_calls_action_id/);
    await expect(call(userId, { purpose: "look_up", actionId: null })).rejects.toThrow(/ai_calls_action_id/);
    await expect(call(userId, { purpose: "nightly_nudges" })).rejects.toThrow(/ai_calls_action_id/);
    await expect(call(userId, { purpose: "tidy" })).rejects.toThrow(/ai_calls_action_id/);
  });

  // Decision 5 ("never the words") and the AI calls table ("its log row keeps the facts only, never the words").
  // Break: the words check missing, so a tidy or a crisis keeps what you said.
  it("refuse words on a tidy or a crisis", async () => {
    const userId = await newUser();
    await call(userId, { words });
    await expect(call(userId, { purpose: "tidy", actionId: null, words })).rejects.toThrow(/ai_calls_words/);
    await expect(call(userId, { result: "crisis", words })).rejects.toThrow(/ai_calls_words/);
    await expect(call(userId, { purpose: "screen", result: "crisis", words: { input: null, output: "x" } })).rejects.toThrow(
      /ai_calls_words/,
    );
  });

  // Decision 10: "cleared at once when the account is deleted"; the call itself still counts towards the month.
  // Break: the trigger missing, so deleting the account fails (the words check) or keeps the words.
  it("empty a deleted account's words and keep its calls", async () => {
    const userId = await newUser();
    const id = await call(userId, { words });
    await pool.query("delete from users where id = $1", [userId]);
    expect(await wordsOf(id)).toEqual({ input_text: null, output_text: null });
  });
});

describe("forgetOldWords", () => {
  // Decision 10: words "kept 14 days for debugging, then cleared". Break: the wrong window (13 or 15 days), or the
  // whole row deleted (it still counts towards the caps).
  it("empties the words of calls 14 days old and keeps younger ones", async () => {
    const userId = await newUser();
    const day = 86_400_000;
    const old = await call(userId, { words, at: new Date(NOW.getTime() - 14 * day) });
    const young = await call(userId, { words, at: new Date(NOW.getTime() - 14 * day + 60_000) });
    await forgetOldWords(pool, NOW);
    expect(await wordsOf(old)).toEqual({ input_text: null, output_text: null });
    expect(await wordsOf(young)).toEqual({ input_text: words.input, output_text: words.output });
  });
});

describe("ai_calls.lookups", () => {
  const lookups = [{ tool: "find_notes", words: 3, friend: "all" as const, found: 7, chars: 812, ms: 14, ok: true }];

  // Spec, "Keeping it safe", Logs: "ai_calls.lookups keeps, past the 14 days, only each look-up's name and sizes".
  // Break: the column not written, or wiped with the words.
  it("keep a look-up's name and sizes after its words are wiped", async () => {
    const userId = await newUser();
    const asked = { userId, purpose: "look_up" as const, inputTokens: 900, outputTokens: 60, result: "ok" as const };
    const at = new Date(NOW.getTime() - 14 * 86_400_000);
    await logCall(pool, { ...asked, actionId: randomUUID(), words: { input: "Who likes sushi?", output: "sushi" }, lookups }, at);
    await forgetOldWords(pool, NOW);
    const row = await pool.query("select input_text, output_text, lookups from ai_calls where user_id = $1", [userId]);
    expect(row.rows).toEqual([{ input_text: null, output_text: null, lookups }]);
  });

  // Spec: "empty for other calls". Break: an answer's call logged with them, so they're counted twice.
  it("refuse look-ups on any other call", async () => {
    const userId = await newUser();
    const answer = { userId, purpose: "tell" as const, inputTokens: 900, outputTokens: 60, result: "ok" as const };
    await expect(logCall(pool, { ...answer, actionId: randomUUID(), lookups }, NOW)).rejects.toThrow(/ai_calls_lookups/);
  });
});

describe("users", () => {
  // The gate reads both before any AI call (decisions 8 and 9). Break: a column missing or not a moment.
  it("have the agent's consent and pause, empty on a new account", async () => {
    const userId = await newUser();
    const row = await pool.query("select agent_consent_at, agent_paused_until from users where id = $1", [userId]);
    expect(row.rows).toEqual([{ agent_consent_at: null, agent_paused_until: null }]);
    await pool.query("update users set agent_consent_at = $2, agent_paused_until = $2 where id = $1", [userId, NOW]);
  });

  // Migration 0028 (spec 010, "Fixed words", the consent sheet's version): everyone who tapped Allow before it saw the
  // words before talk first, version 1, so they're asked again; no Allow stays empty. Run on a copy of users without
  // the column, in a schema of its own, undone by the rollback. Break: the old Allows filled in as today's version (2),
  // or Not now given a version.
  it("give an Allow from before the version the words before talk first (1)", async () => {
    const client = await pool.connect();
    try {
      await client.query("begin");
      await client.query("create schema consent_version");
      await client.query("set local search_path to consent_version, public");
      await client.query("create table consent_version.users (like public.users including all)");
      await client.query("alter table consent_version.users drop column agent_consent_version");
      const [allowed, notNow] = [randomUUID(), randomUUID()];
      await client.query(
        `insert into users (id, time_zone, agent_consent_at) values ($1, 'America/New_York', $3), ($2, 'America/New_York', null)`,
        [allowed, notNow, NOW],
      );
      const migration = new URL("../../prisma/migrations/0028_consent_version/migration.sql", import.meta.url);
      await client.query(await readFile(migration, "utf8"));
      const rows = await client.query("select id, agent_consent_version from users order by agent_consent_version");
      expect(rows.rows).toEqual([
        { id: allowed, agent_consent_version: 1 },
        { id: notNow, agent_consent_version: null },
      ]);
    } finally {
      await client.query("rollback");
      client.release();
    }
  });
});
