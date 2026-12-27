import { randomUUID } from "node:crypto";
import pg from "pg";
import { afterAll, describe, expect, it } from "vitest";

// The F3 tables themselves (specs/004-today, "Proposal 1"), before any route uses them: a bubble can only be for your
// own friend, no bubble is left with nobody in it, and the checks refuse what the spec rules out.
const pool = new pg.Pool({ connectionString: process.env.DATABASE_URL, max: 2 });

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

async function bubbleFor(userId: string, friendId: string): Promise<string> {
  const bubble = await pool.query<{ id: string }>(
    `insert into bubbles (kind, text, counts_as, day, first_day, promised_counts_as)
     values ('promise', 'Basketball', 'meet_up', '2026-12-08', '2026-12-08', 'meet_up') returning id`,
  );
  const bubbleId = bubble.rows[0]?.id ?? "";
  await pool.query("insert into bubble_members (bubble_id, user_id, friend_id) values ($1, $2, $3)", [
    bubbleId,
    userId,
    friendId,
  ]);
  return bubbleId;
}

const bubbleExists = async (id: string): Promise<boolean> =>
  (await pool.query("select 1 from bubbles where id = $1", [id])).rowCount === 1;

describe("the bubble tables", () => {
  // Break: bubble_members.friend_id referencing friends(id) alone.
  it("refuse a bubble for someone else's friend", async () => {
    const a = await userWithFriend();
    const b = await userWithFriend();
    await expect(bubbleFor(b.userId, a.friendId)).rejects.toThrow(/bubble_members_friend_id_user_id_fkey/);
  });

  // Break: the delete_empty_bubble trigger missing, or deleting bubbles that still have someone in them.
  it("lose a deleted friend's bubbles, and only theirs", async () => {
    const sam = await userWithFriend();
    const other = await userWithFriend();
    const samsBubble = await bubbleFor(sam.userId, sam.friendId);
    const othersBubble = await bubbleFor(other.userId, other.friendId);
    await pool.query("delete from friends where id = $1", [sam.friendId]);
    expect(await bubbleExists(samsBubble)).toBe(false);
    expect(await bubbleExists(othersBubble)).toBe(true);
  });

  it("lose a deleted account's bubbles", async () => {
    const { userId, friendId } = await userWithFriend();
    const bubbleId = await bubbleFor(userId, friendId);
    await pool.query("delete from users where id = $1", [userId]);
    expect(await bubbleExists(bubbleId)).toBe(false);
  });

  // v1.1's shared bubble (#72): one person leaving must not take it from the others.
  it("keep a bubble while someone is still in it", async () => {
    const a = await userWithFriend();
    const b = await userWithFriend();
    const bubbleId = await bubbleFor(a.userId, a.friendId);
    await pool.query("insert into bubble_members (bubble_id, user_id, friend_id) values ($1, $2, $3)", [
      bubbleId,
      b.userId,
      b.friendId,
    ]);
    await pool.query("delete from users where id = $1", [a.userId]);
    expect(await bubbleExists(bubbleId)).toBe(true);
  });

  it.each([
    ["an unknown kind", "'wish', null, 'Hi', 'text', '2026-12-08'", /bubbles_kind/],
    ["a nudge with no nudge type", "'nudge', null, 'Hi', 'text', null", /bubbles_nudge_type/],
    ["an unknown nudge type", "'nudge', 'yours', 'Hi', 'text', null", /bubbles_nudge_type/],
    ["a promise with no day", "'promise', null, 'Hi', 'text', null", /bubbles_promise_day/],
    ["empty text", "'promise', null, '', 'text', '2026-12-08'", /bubbles_text_length/],
    ["161 code points of text", "'promise', null, repeat('a', 161), 'text', '2026-12-08'", /bubbles_text_length/],
    ["an unknown counts-as", "'promise', null, 'Hi', 'hug', '2026-12-08'", /bubbles_counts_as/],
  ])("refuse %s", async (_case, values, constraint) => {
    await expect(
      pool.query(
        `insert into bubbles (kind, nudge_type, text, counts_as, day, first_day, promised_counts_as)
         select k, n, t, c, d::date, case when k = 'promise' then d::date end, case when k = 'promise' then 'text' end
         from (values (${values})) v(k, n, t, c, d)`,
      ),
    ).rejects.toThrow(constraint);
  });

  // specs/012-reminders, plan.md "Tables". Break: a part of the day saved beside a time, on a nudge, or a word the app
  // doesn't know, which would leave the promise unreadable.
  it.each([
    ["a part of the day and a time", "'promise', '2026-12-08', 'evening', '19:00'"],
    ["a nudge's part of the day", "'nudge', '2026-12-08', 'evening', null"],
    ["an unknown part of the day", "'promise', '2026-12-08', 'night', null"],
  ])("refuse %s", async (_case, values) => {
    await expect(
      pool.query(
        `insert into bubbles (kind, day, part_of_day, time, nudge_type, text, counts_as, first_day, promised_counts_as)
         select k, d::date, p, t::time, case when k = 'nudge' then 'birthday' end, 'Hi', 'text', case when k = 'promise' then d::date end,
                case when k = 'promise' then 'text' end
         from (values (${values})) v(k, d, p, t)`,
      ),
    ).rejects.toThrow(/bubbles_part_of_day/);
  });

  it.each([
    ["done with no day", "'done', null"],
    ["a day done while still open", "'open', '2026-12-08'"],
    ["an unknown state", "'later', null"],
  ])("refuse a person's answer: %s", async (_case, values) => {
    const { userId, friendId } = await userWithFriend();
    const bubble = await pool.query<{ id: string }>(
      `insert into bubbles (kind, text, counts_as, day, first_day, promised_counts_as)
       values ('promise', 'Hi', 'text', '2026-12-08', '2026-12-08', 'text') returning id`,
    );
    await expect(
      pool.query(
        `insert into bubble_members (bubble_id, user_id, friend_id, state, done_on) values ($1, $2, $3, ${values})`,
        [bubble.rows[0]?.id, userId, friendId],
      ),
    ).rejects.toThrow(/bubble_members_(state|done_on)/);
  });
});
