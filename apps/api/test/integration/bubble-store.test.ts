import { randomUUID } from "node:crypto";
import pg from "pg";
import { afterAll, describe, expect, it } from "vitest";
import { createBubbleStore } from "../../src/modules/today/bubbles.js";

// The bubble store's one read (specs/004-today, "The API"): what Today's 7 days can hold, from your own rows only.
// Break: a query not scoped to you, or one that drops open nudges, keeps out-of-range promises or old done ones.
const pool = new pg.Pool({ connectionString: process.env.DATABASE_URL, max: 2 });
const store = createBubbleStore(pool);

afterAll(async () => {
  await pool.end();
});

async function userWithFriend(): Promise<{ userId: string; friendId: string }> {
  const userId = randomUUID();
  await pool.query("insert into users (id, time_zone) values ($1, 'Europe/Paris')", [userId]);
  const friend = await pool.query<{ id: string }>("insert into friends (user_id, name) values ($1, 'Sam') returning id", [
    userId,
  ]);
  return { userId, friendId: friend.rows[0]?.id ?? "" };
}

async function bubble(userId: string, friendId: string, text: string, values: string): Promise<void> {
  const made = await pool.query<{ id: string }>(
    // A promise's first day and promised kind are its day and kind (specs/005-promises).
    `insert into bubbles (kind, nudge_type, text, counts_as, day, first_day, promised_counts_as)
     select k, n, t, c, d::date, case when k = 'promise' then d::date end, case when k = 'promise' then c end
     from (values (${values})) v(k, n, t, c, d) returning id`,
  );
  const [state, doneOn] = text.startsWith("done") ? ["done", text.slice(5)] : ["open", null];
  await pool.query(
    "insert into bubble_members (bubble_id, user_id, friend_id, state, done_on) values ($1, $2, $3, $4, $5)",
    [made.rows[0]?.id, userId, friendId, state, doneOn],
  );
}

describe("the bubble store", () => {
  it("reads your open nudges, your promises for the 7 days, and what you did today", async () => {
    const a = await userWithFriend();
    const b = await userWithFriend();
    await bubble(a.userId, a.friendId, "nudge", "'nudge', 'just_in_time', 'nudge', 'text', null");
    await bubble(a.userId, a.friendId, "promise today", "'promise', null, 'promise today', 'text', '2026-12-08'");
    await bubble(a.userId, a.friendId, "promise in 6 days", "'promise', null, 'promise in 6 days', 'text', '2026-12-14'");
    await bubble(a.userId, a.friendId, "promise in 7 days", "'promise', null, 'promise in 7 days', 'text', '2026-12-15'");
    await bubble(a.userId, a.friendId, "promise yesterday", "'promise', null, 'promise yesterday', 'text', '2026-12-07'");
    await bubble(a.userId, a.friendId, "done 2026-12-08", "'promise', null, 'done today', 'text', '2026-12-08'");
    await bubble(a.userId, a.friendId, "done 2026-12-07", "'promise', null, 'done yesterday', 'text', '2026-12-07'");
    await bubble(b.userId, b.friendId, "nudge", "'nudge', 'just_in_time', 'B''s nudge', 'text', null");

    const read = await store.forBoards(a.userId, "2026-12-08", "2026-12-14");
    expect(read.map((x) => x.text).sort()).toEqual(["done today", "nudge", "promise in 6 days", "promise today", "promise yesterday"]);
    expect(read.find((x) => x.text === "done today")).toMatchObject({ state: "done", doneOn: "2026-12-08" });
    expect(read.find((x) => x.text === "promise today")).toMatchObject({
      day: "2026-12-08",
      rows: [{ friend: { shortName: "Sam" } }],
    });
  });
});
