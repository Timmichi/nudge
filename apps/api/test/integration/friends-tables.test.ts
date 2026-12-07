import { randomUUID } from "node:crypto";
import pg from "pg";
import { afterAll, describe, expect, it } from "vitest";

// The F2 tables themselves (specs/003-friends, "The tables"), before any route uses them: deleting your account must
// take your friends and their history with it, and the checks must refuse what the spec rules out even if the API
// forgot to.
const pool = new pg.Pool({ connectionString: process.env.DATABASE_URL, max: 2 });

afterAll(async () => {
  await pool.end();
});

async function userWithFriend(): Promise<{ userId: string; friendId: string }> {
  const userId = randomUUID();
  await pool.query("insert into users (id, time_zone) values ($1, 'Europe/Paris')", [userId]);
  const friend = await pool.query<{ id: string }>(
    "insert into friends (user_id, name, rhythm_days) values ($1, 'Sam', 14) returning id",
    [userId],
  );
  const friendId = friend.rows[0]?.id ?? "";
  await pool.query("insert into pip_changes (user_id, friend_id, to_pips, reason) values ($1, $2, 3, 'new_friend')", [
    userId,
    friendId,
  ]);
  await pool.query(
    "insert into friend_changes (user_id, friend_id, kind, from_value, to_value) values ($1, $2, 'rhythm', '14', '7')",
    [userId, friendId],
  );
  return { userId, friendId };
}

const count = async (table: string, friendId: string): Promise<number> => {
  const column = table === "friends" ? "id" : "friend_id";
  const result = await pool.query<{ n: number }>(`select count(*)::int as n from ${table} where ${column} = $1`, [
    friendId,
  ]);
  return result.rows[0]?.n ?? -1;
};

describe("the friends tables", () => {
  it("lose a deleted account's friends and all their history", async () => {
    const { userId, friendId } = await userWithFriend();
    await pool.query("delete from users where id = $1", [userId]);
    for (const table of ["friends", "pip_changes", "friend_changes"]) expect(await count(table, friendId)).toBe(0);
  });

  it("lose a deleted friend's history, and only theirs", async () => {
    const sam = await userWithFriend();
    const other = await userWithFriend();
    await pool.query("delete from friends where id = $1", [sam.friendId]);
    expect(await count("pip_changes", sam.friendId)).toBe(0);
    expect(await count("friend_changes", sam.friendId)).toBe(0);
    expect(await count("pip_changes", other.friendId)).toBe(1);
  });

  it.each([
    ["an empty name", "''", "null", "null", "null", "3"],
    ["a 61-character name", "repeat('a', 61)", "null", "null", "null", "3"],
    ["a rhythm of 0 days", "'Sam'", "0", "null", "null", "3"],
    ["a rhythm over a year", "'Sam'", "366", "null", "null", "3"],
    ["6 pips", "'Sam'", "null", "null", "null", "6"],
    ["a birthday month without a day", "'Sam'", "null", "3", "null", "3"],
    ["month 13", "'Sam'", "null", "13", "1", "3"],
  ])("refuse %s", async (_case, name, rhythm, month, day, pips) => {
    const userId = randomUUID();
    await pool.query("insert into users (id, time_zone) values ($1, 'Europe/Paris')", [userId]);
    await expect(
      pool.query(
        `insert into friends (user_id, name, rhythm_days, birthday_month, birthday_day, pips)
         values ($1, ${name}, ${rhythm}, ${month}, ${day}, ${pips})`,
        [userId],
      ),
    ).rejects.toThrow(/violates check constraint/);
  });

  it("refuse a birthday year with no month and day", async () => {
    const userId = randomUUID();
    await pool.query("insert into users (id, time_zone) values ($1, 'Europe/Paris')", [userId]);
    await expect(
      pool.query("insert into friends (user_id, name, birthday_year) values ($1, 'Sam', 1990)", [userId]),
    ).rejects.toThrow(/friends_birthday/);
  });
});
