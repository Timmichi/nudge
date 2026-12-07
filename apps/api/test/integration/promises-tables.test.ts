import { randomUUID } from "node:crypto";
import pg from "pg";
import { afterAll, describe, expect, it } from "vitest";

// The F4 columns and checks (specs/005-promises, "The tables"), before any route uses them: the database refuses what
// the spec rules out even if the API forgot.
const pool = new pg.Pool({ connectionString: process.env.DATABASE_URL, max: 2 });

afterAll(async () => {
  await pool.end();
});

async function userWithFriends(): Promise<{ userId: string; sam: string; priya: string }> {
  const userId = randomUUID();
  await pool.query("insert into users (id, time_zone) values ($1, 'Europe/Paris')", [userId]);
  const friends = await pool.query<{ id: string }>(
    "insert into friends (user_id, name) values ($1, 'Sam'), ($1, 'Priya') returning id",
    [userId],
  );
  return { userId, sam: friends.rows[0]?.id ?? "", priya: friends.rows[1]?.id ?? "" };
}

// A Meet up promise for Dec 8, first set for that day.
async function promise(): Promise<string> {
  const made = await pool.query<{ id: string }>(
    `insert into bubbles (kind, text, counts_as, day, first_day, promised_counts_as)
     values ('promise', 'Basketball', 'meet_up', '2026-12-08', '2026-12-08', 'meet_up') returning id`,
  );
  return made.rows[0]?.id ?? "";
}

const member = (bubbleId: string, userId: string, friendId: string | null, state = "open", doneOn: string | null = null) =>
  pool.query("insert into bubble_members (bubble_id, user_id, friend_id, state, done_on) values ($1, $2, $3, $4, $5)", [
    bubbleId,
    userId,
    friendId,
    state,
    doneOn,
  ]);

describe("the promise tables", () => {
  // Break: the unique key left on (bubble_id, user_id), which allows one friend per promise.
  it("hold several friends on one promise", async () => {
    const { userId, sam, priya } = await userWithFriends();
    const bubbleId = await promise();
    await member(bubbleId, userId, sam);
    await member(bubbleId, userId, priya);
    const rows = await pool.query("select 1 from bubble_members where bubble_id = $1", [bubbleId]);
    expect(rows.rowCount).toBe(2);
  });

  // Break: the unique key dropped, or one without the friend in it.
  it("refuse a second row for the same friend", async () => {
    const { userId, sam } = await userWithFriends();
    const bubbleId = await promise();
    await member(bubbleId, userId, sam);
    await expect(member(bubbleId, userId, sam)).rejects.toThrow(/bubble_members_bubble_id_user_id_friend_id_key/);
  });

  // Break: the unique key without NULLS NOT DISTINCT, which lets any number of empty friends through.
  it("refuse a second row on a promise to yourself", async () => {
    const { userId } = await userWithFriends();
    const bubbleId = await promise();
    await member(bubbleId, userId, null);
    await expect(member(bubbleId, userId, null)).rejects.toThrow(/bubble_members_bubble_id_user_id_friend_id_key/);
  });

  // Break: a check missing or too loose (a place allowed on any kind, a promise saved without its first day).
  it.each([
    ["a promise with no first day", "'promise', 'meet_up', null, 'meet_up', null", /bubbles_promise_fields/],
    ["a promise with no promised kind", "'promise', 'meet_up', '2026-12-08', null, null", /bubbles_promise_fields/],
    ["a first day on a nudge", "'nudge', 'meet_up', '2026-12-08', null, null", /bubbles_promise_fields/],
    ["a place on a Text promise", "'promise', 'text', '2026-12-08', 'text', 'The park'", /bubbles_place/],
    ["an empty place", "'promise', 'meet_up', '2026-12-08', 'meet_up', ''", /bubbles_place/],
    ["a place over 200 characters", "'promise', 'help', '2026-12-08', 'help', repeat('a', 201)", /bubbles_place/],
  ])("refuse %s", async (_case, values, constraint) => {
    await expect(
      pool.query(
        `insert into bubbles (kind, nudge_type, text, day, counts_as, first_day, promised_counts_as, place)
         select k, case when k = 'nudge' then 'rhythm' end, 'Hi', '2026-12-08', c, f::date, p, pl
         from (values (${values})) v(k, c, f, p, pl)`,
      ),
    ).rejects.toThrow(constraint);
  });

  // Break: the place check refusing Meet up, or the kind check left without caught_up ("We caught up").
  it("keep a place on Meet up, and a caught_up bubble", async () => {
    await expect(
      pool.query(
        `insert into bubbles (kind, text, counts_as, day, first_day, promised_counts_as, place)
         values ('promise', 'Basketball', 'meet_up', '2026-12-08', '2026-12-08', 'meet_up', 'The park')`,
      ),
    ).resolves.toBeDefined();
    await expect(
      pool.query("insert into bubbles (kind, text, counts_as, day) values ('caught_up', 'Caught up', 'call', '2026-12-08')"),
    ).resolves.toBeDefined();
  });

  // Break: shared promises let in before v1.1, or the makes-up-for check dropped.
  it("refuse a visibility other than private, and a promise making up for itself", async () => {
    const bubbleId = await promise();
    await expect(pool.query("update bubbles set visibility = 'shared' where id = $1", [bubbleId])).rejects.toThrow(
      /bubbles_visibility/,
    );
    await expect(pool.query("update bubbles set makes_up_for_bubble_id = id where id = $1", [bubbleId])).rejects.toThrow(
      /bubbles_makes_up_for_itself/,
    );
  });

  // Break: the old done_on check kept (refuses "I went anyway"), or one that lets any state carry a day.
  it("let 'I went anyway' carry a day, and nothing but done and friend_cancelled", async () => {
    const { userId, sam, priya } = await userWithFriends();
    const bubbleId = await promise();
    await expect(member(bubbleId, userId, sam, "friend_cancelled", "2026-12-08")).resolves.toBeDefined();
    await expect(member(bubbleId, userId, priya, "cancelled", "2026-12-08")).rejects.toThrow(/bubble_members_done_on/);
    await expect(member(bubbleId, userId, priya, "done", null)).rejects.toThrow(/bubble_members_done_on/);
    await expect(member(bubbleId, userId, priya, "cancelled")).resolves.toBeDefined();
  });

  // Break: a broken promise made up twice, which would give its pip back twice (F7).
  it("refuse two promises making up for the same one", async () => {
    const broken = await promise();
    const first = await promise();
    const second = await promise();
    await pool.query("update bubbles set makes_up_for_bubble_id = $1 where id = $2", [broken, first]);
    await expect(
      pool.query("update bubbles set makes_up_for_bubble_id = $1 where id = $2", [broken, second]),
    ).rejects.toThrow(/bubbles_makes_up_for_bubble_id_key/);
  });
});
