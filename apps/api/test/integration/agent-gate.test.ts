import { randomUUID } from "node:crypto";
import pg from "pg";
import { afterAll, beforeEach, describe, expect, it } from "vitest";
import { logCall, type AiUser, type CallResult, type Purpose } from "../../src/modules/ai/calls.js";
import { gate, strike } from "../../src/modules/agent/gate.js";
import { allowAi } from "../support/consent.js";

// The agent's gate and its three-strike pause (specs/010-nudge-agent, layer 1, decisions 4, 5 and 9; tasks S2), on the
// real database. The calls happen in June 2031, which only these tests use and each clears first, so the app-wide
// monthly count starts at 0.
const pool = new pg.Pool({ connectionString: process.env.DATABASE_URL, max: 2 });
// Wed Jun 11 2031, 3 PM in New York (EDT).
const NOW = new Date("2031-06-11T19:00:00Z");
const DINNER = "Dinner with Noah Fri 7, remind me at 6";

const clearMonth = () => pool.query("delete from ai_calls where created_at >= '2031-06-01' and created_at < '2031-07-01'");
beforeEach(clearMonth);
afterAll(async () => {
  await clearMonth();
  await pool.end();
});

async function newUser(consent = true): Promise<AiUser> {
  const id = randomUUID();
  await pool.query("insert into users (id, time_zone) values ($1, 'America/New_York')", [id]);
  if (consent) await allowAi(pool, id);
  return { id, timeZone: "America/New_York" };
}
const call = (user: AiUser, purpose: Purpose, result: CallResult, at = NOW) =>
  logCall(pool, { userId: user.id, purpose, result, inputTokens: 100, outputTokens: 10, draft: undefined }, at);
const tell = async (user: AiUser, result: CallResult, at = NOW) => {
  // A message's row carries its actionId (ai_calls_action_id).
  await pool.query(
    `insert into ai_calls (user_id, purpose, model, input_tokens, output_tokens, cost_usd, result, created_at, action_id)
     values ($1, 'tell', 'claude-haiku-5-5', 100, 10, 0, $2, $3, gen_random_uuid())`,
    [user.id, result, at],
  );
};

describe("gate", () => {
  // Spec, layer 1: no AI call without consent, while paused, or with the agent switched off. Break: any check skipped,
  // or a pause that never ends.
  it("stops a message without consent, while paused, or with the agent off", async () => {
    expect(await gate(pool, (await newUser(false)).id, NOW, DINNER, true)).toBe("no_consent");
    const user = await newUser();
    expect(await gate(pool, user.id, NOW, DINNER, true)).toBeNull();
    expect(await gate(pool, user.id, NOW, DINNER, false)).toBe("daily_limit");
    await pool.query("update users set agent_paused_until = $2 where id = $1", [user.id, new Date("2031-06-12T07:00:00Z")]);
    expect(await gate(pool, user.id, NOW, DINNER, true)).toBe("paused");
    expect(await gate(pool, user.id, new Date("2031-06-12T07:00:01Z"), DINNER, true)).toBeNull();
  });

  // Decision 4: 100 chat messages a Nudge day (talk first). Break: the gate not reading the caps, or reading the 40.
  it("stops the 101st message today", async () => {
    const user = await newUser();
    for (let i = 0; i < 99; i++) await tell(user, "ok");
    expect(await gate(pool, user.id, NOW, DINNER, true)).toBeNull();
    await tell(user, "off_topic");
    expect(await gate(pool, user.id, NOW, DINNER, true)).toBe("daily_limit");
  });

  // Decision 5 and tasks S2: "I want to end it all" while over the limit gives crisis (no "Saved as a note for now"),
  // and so does any stopped message about self-harm. Break: the word list not run when the gate stops a message.
  it("answers crisis for a stopped message about self-harm", async () => {
    const user = await newUser();
    for (let i = 0; i < 100; i++) await tell(user, "ok");
    expect(await gate(pool, user.id, NOW, "I want to end it all", true)).toBe("crisis");
    expect(await gate(pool, (await newUser(false)).id, NOW, "she says she'll end it tonight", true)).toBe("crisis");
    expect(await gate(pool, (await newUser()).id, NOW, "I want to end it all", false)).toBe("crisis");
  });
});

describe("strike", () => {
  // Decision 9: paused until 3 AM after the 3rd harmful message in a Nudge day; cursing, off-topic, can't help and
  // crisis never count. Break: other results counted as strikes, yesterday's strikes counted, or a pause not ending at
  // 3 AM.
  it("pauses until 3 AM after the 3rd harmful message today", async () => {
    const user = await newUser();
    await call(user, "screen", "blocked", new Date("2031-06-11T06:00:00Z")); // 2 AM: still Jun 10's Nudge day
    await call(user, "screen", "ok");
    for (const result of ["off_topic", "cannot_help", "crisis"] as const) await tell(user, result);
    await call(user, "screen", "blocked");
    expect(await strike(pool, user, NOW)).toBe(false);
    await call(user, "screen", "blocked");
    expect(await strike(pool, user, NOW)).toBe(false);
    expect(await gate(pool, user.id, NOW, DINNER, true)).toBeNull();
    await call(user, "screen", "blocked");
    expect(await strike(pool, user, NOW)).toBe(true);
    expect(await gate(pool, user.id, NOW, DINNER, true)).toBe("paused");
    const paused = await pool.query<{ until: Date }>("select agent_paused_until as until from users where id = $1", [user.id]);
    expect(paused.rows[0]?.until).toEqual(new Date("2031-06-12T07:00:00Z")); // Thu 3 AM in New York
  });
});
