import { randomUUID } from "node:crypto";
import pg from "pg";
import { afterAll, describe, expect, it } from "vitest";

// The F5 columns, checks and keys (specs/006-nudges, "The tables"), before any route uses them: the database refuses
// what the spec rules out even if the API or the nightly job forgot.
const pool = new pg.Pool({ connectionString: process.env.DATABASE_URL, max: 2 });

afterAll(async () => {
  await pool.end();
});

async function userWithFriend(): Promise<{ userId: string; noah: string }> {
  const userId = randomUUID();
  await pool.query("insert into users (id, time_zone) values ($1, 'America/New_York')", [userId]);
  const friend = await pool.query<{ id: string }>("insert into friends (user_id, name) values ($1, 'Noah') returning id", [
    userId,
  ]);
  return { userId, noah: friend.rows[0]?.id ?? "" };
}

interface Columns {
  kind?: string;
  nudgeType?: string | null;
  dueOn?: string;
  rerolls?: number;
}

// A bubble with the F5 columns given; the rest as the spec's example row A (Noah's rhythm nudge, on Sat Dec 12).
const bubble = async (c: Columns): Promise<string> => {
  const kind = c.kind ?? "nudge";
  const made = await pool.query<{ id: string }>(
    `insert into bubbles (kind, nudge_type, text, counts_as, day, first_day, due_on, rerolls_left, written_by)
     values ($1, $2, 'Send that playlist', 'text', '2026-12-12', $3, $4, $5, 'nudge') returning id`,
    [kind, c.nudgeType === undefined ? "rhythm" : c.nudgeType, kind === "promise" ? "2026-12-12" : null, c.dueOn ?? null, c.rerolls ?? null],
  );
  return made.rows[0]?.id ?? "";
};
const rhythmNudge = () => bubble({ dueOn: "2026-12-14", rerolls: 3 });
const birthdayNudge = () => bubble({ nudgeType: "birthday" });

const row = (bubbleId: string, userId: string, friendId: string, nudgeKey: string, state = "open") =>
  pool.query(
    "insert into bubble_members (bubble_id, user_id, friend_id, nudge_key, state, done_on) values ($1, $2, $3, $4, $5, $6)",
    [bubbleId, userId, friendId, nudgeKey, state, state === "done" ? "2026-12-19" : null],
  );

describe("the nudge tables", () => {
  // Break: the due-day check missing (a promise or a birthday nudge keeping one). A rhythm nudge may have none: "Catch
  // up with Mom" after you let go of a promise with her.
  it("allow a due day only on a rhythm nudge", async () => {
    await expect(rhythmNudge()).resolves.toBeDefined();
    await expect(bubble({})).resolves.toBeDefined();
    await expect(bubble({ kind: "promise", dueOn: "2026-12-14" })).rejects.toThrow(/bubbles_due_on/);
    await expect(bubble({ nudgeType: "birthday", dueOn: "2026-12-19" })).rejects.toThrow(/bubbles_due_on/);
  });

  // Break: the reroll check missing or too loose (a fourth reroll, rerolls left on a promise or a birthday nudge), or
  // any author let in.
  it("keep rerolls to 0 to 3, on a rhythm nudge only, and the author to nudge or you", async () => {
    await expect(bubble({ dueOn: "2026-12-14", rerolls: 0 })).resolves.toBeDefined();
    await expect(bubble({ dueOn: "2026-12-14", rerolls: 4 })).rejects.toThrow(/bubbles_rerolls_left/);
    await expect(bubble({ kind: "promise", rerolls: 3 })).rejects.toThrow(/bubbles_rerolls_left/);
    await expect(bubble({ nudgeType: "birthday", rerolls: 3 })).rejects.toThrow(/bubbles_rerolls_left/);
    const id = await bubble({ kind: "promise", nudgeType: null });
    await expect(pool.query("update bubbles set written_by = 'friend' where id = $1", [id])).rejects.toThrow(
      /bubbles_written_by/,
    );
  });

  // Break: the rhythm index over every row (a closed nudge would block the next stretch's), or none at all.
  it("hold one open rhythm nudge per friend, and let the next take the key once it closes", async () => {
    const { userId, noah } = await userWithFriend();
    const first = await rhythmNudge();
    await row(first, userId, noah, `rhythm:${noah}`);
    const second = await rhythmNudge();
    await expect(row(second, userId, noah, `rhythm:${noah}`)).rejects.toThrow(/bubble_members_open_rhythm_key/);
    await pool.query("update bubble_members set state = 'not_needed' where bubble_id = $1", [first]);
    await expect(row(second, userId, noah, `rhythm:${noah}`)).resolves.toBeDefined();
  });

  // Break: the birthday index partial on open rows, so an answered birthday nudge comes back the same night.
  it("make each birthday nudge once, even after it's answered", async () => {
    const { userId, noah } = await userWithFriend();
    await row(await birthdayNudge(), userId, noah, `birthday:${noah}:2026:day`, "done");
    await expect(row(await birthdayNudge(), userId, noah, `birthday:${noah}:2026:day`)).rejects.toThrow(
      /bubble_members_birthday_key/,
    );
    await expect(row(await birthdayNudge(), userId, noah, `birthday:${noah}:2027:day`)).resolves.toBeDefined();
  });

  // Break: a key in another shape, or for another friend, slipping past both unique indexes.
  it.each([
    ["a misspelt key", (friend: string) => `Rhythm:${friend}`],
    ["a key for another friend", () => `rhythm:${randomUUID()}`],
    ["a birthday key with no year", (friend: string) => `birthday:${friend}:day`],
  ])("refuse %s", async (_case, key) => {
    const { userId, noah } = await userWithFriend();
    await expect(row(await rhythmNudge(), userId, noah, key(noah))).rejects.toThrow(/bubble_members_nudge_key/);
  });

  // Break: Skip or Not today left out of the change kinds, so neither could be undone.
  it("record a Skip and a Not today as changes", async () => {
    const { userId } = await userWithFriend();
    const id = await rhythmNudge();
    const change = (kind: string) =>
      pool.query(
        "insert into bubble_changes (user_id, bubble_id, kind, action_id, old, new) values ($1, $2, $3, $4, '{}', '{}')",
        [userId, id, kind, randomUUID()],
      );
    await expect(change("skipped")).resolves.toBeDefined();
    await expect(change("not_today")).resolves.toBeDefined();
  });

  // Break: nudges a day without its default or limits, birthday nudges off by default, a waiting rhythm of 0 days, or
  // Next day going backwards.
  it("give a friend 1 nudge a day and birthday nudges, and keep the settings in range", async () => {
    const { userId, noah } = await userWithFriend();
    const read = await pool.query("select nudges_a_day, birthday_nudges from friends where id = $1", [noah]);
    expect(read.rows).toEqual([{ nudges_a_day: 1, birthday_nudges: true }]);
    const set = (sql: string, id: string) => pool.query(sql, [id]);
    await expect(set("update friends set nudges_a_day = 4 where id = $1", noah)).rejects.toThrow(/friends_nudges_a_day/);
    await expect(set("update friends set nudges_a_day = 0 where id = $1", noah)).rejects.toThrow(/friends_nudges_a_day/);
    await expect(set("update friends set next_rhythm_days = 0 where id = $1", noah)).rejects.toThrow(
      /friends_next_rhythm_days_range/,
    );
    await expect(set("update users set days_ahead = -1 where id = $1", userId)).rejects.toThrow(/users_days_ahead/);
  });
});

describe("ai_calls", () => {
  const call = async (userId: string | null, result: string, cost: string): Promise<string> => {
    const made = await pool.query<{ id: string }>(
      `insert into ai_calls (user_id, purpose, model, input_tokens, output_tokens, cost_usd, result)
       values ($1, 'nightly_nudges', 'claude-haiku-5-5', 1500, 400, $2, $3) returning id`,
      [userId, cost, result],
    );
    return made.rows[0]?.id ?? "";
  };

  // Break: cost_usd as a float or with a fixed number of places, which changes a call's $0.00035 (spec: 1,500 tokens
  // in and 400 out at $0.10 and $0.50 per million).
  it("keep a call's cost exactly, and refuse a result that isn't one", async () => {
    const id = await call(null, "ok", "0.00035");
    const read = await pool.query("select cost_usd::text as cost from ai_calls where id = $1", [id]);
    expect(read.rows).toEqual([{ cost: "0.00035" }]);
    await expect(call(null, "maybe", "0")).rejects.toThrow(/ai_calls_result/);
  });

  // Question G. Break: ON DELETE CASCADE, so deleting an account takes its calls out of this month's count.
  it("keep the calls of a deleted account, with no owner", async () => {
    const { userId } = await userWithFriend();
    const id = await call(userId, "ok", "0.00035");
    await pool.query("delete from users where id = $1", [userId]);
    const read = await pool.query("select user_id from ai_calls where id = $1", [id]);
    expect(read.rows).toEqual([{ user_id: null }]);
  });
});
