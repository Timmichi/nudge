import { randomUUID } from "node:crypto";
import { readFile } from "node:fs/promises";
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
    "insert into friends (user_id, name, first_name, rhythm_days) values ($1, 'Sam', 'Sam', 14) returning id",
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
    ["an empty name", "name", "''"],
    ["a 61-character name", "name", "repeat('a', 61)"],
    ["an empty first name", "first_name", "''"],
    ["a 61-character first name", "first_name", "repeat('a', 61)"],
    ["an empty middle name", "middle_name", "''"],
    ["a 61-character middle name", "middle_name", "repeat('a', 61)"],
    ["an empty last name", "last_name", "''"],
    ["a 61-character last name", "last_name", "repeat('a', 61)"],
    ["an empty contact id", "contact_id", "''"],
    ["a 201-character contact id", "contact_id", "repeat('a', 201)"],
    ["a rhythm of 0 days", "rhythm_days", "0"],
    ["a rhythm over a year", "rhythm_days", "366"],
    ["6 pips", "pips", "6"],
    ["a birthday month without a day", "birthday_month", "3"],
    ["pronouns that aren't one of the three", "pronouns", "'her'"],
  ])("refuse %s", async (_case, column, value) => {
    const userId = randomUUID();
    await pool.query("insert into users (id, time_zone) values ($1, 'Europe/Paris')", [userId]);
    // Sam, with the one column under test replaced.
    const row = new Map([["name", "'Sam'"], ["first_name", "'Sam'"], [column, value]]);
    await expect(
      pool.query(
        `insert into friends (user_id, ${[...row.keys()].join(", ")}) values ($1, ${[...row.values()].join(", ")})`,
        [userId],
      ),
    ).rejects.toThrow(/violates check constraint/);
  });

  it("refuse month 13", async () => {
    const userId = randomUUID();
    await pool.query("insert into users (id, time_zone) values ($1, 'Europe/Paris')", [userId]);
    await expect(
      pool.query("insert into friends (user_id, name, birthday_month, birthday_day) values ($1, 'Sam', 13, 1)", [
        userId,
      ]),
    ).rejects.toThrow(/friends_birthday/);
  });

  // Spec 015: the names you've tagged a friend by ("Pri"), none on a new friend, at most 20. Break: the column
  // missing or with no default, so adding a friend fails; or no limit.
  it("start with no other names, and take up to 20", async () => {
    const { userId, friendId } = await userWithFriend();
    const names = (await pool.query<{ other_names: string[] }>("select other_names from friends where id = $1", [friendId])).rows[0];
    expect(names?.other_names).toEqual([]);
    const many = Array.from({ length: 21 }, (_, i) => `Name ${String(i)}`);
    await expect(pool.query("update friends set other_names = $2 where id = $1", [friendId, many])).rejects.toThrow(/friends_other_names/);
    await pool.query("update friends set other_names = $2 where id = $1 and user_id = $3", [friendId, many.slice(0, 20), userId]);
  });

  it("refuse a birthday year with no month and day", async () => {
    const userId = randomUUID();
    await pool.query("insert into users (id, time_zone) values ($1, 'Europe/Paris')", [userId]);
    await expect(
      pool.query("insert into friends (user_id, name, birthday_year) values ($1, 'Sam', 1990)", [userId]),
    ).rejects.toThrow(/friends_birthday/);
  });
});

// Break: a split that loses the rest of the name, keeps the space, splits at the last space instead of the first, or
// changes the old name the release before still reads.
// The expected names come from specs/003-friends ("Names and contact photo", "Existing friends"): the first word is
// the first name, the rest the last name.
describe("the names migration", () => {
  it("splits each existing name at its first space", async () => {
    const migration = await readFile(
      new URL("../../prisma/migrations/0006_friend_names/migration.sql", import.meta.url),
      "utf8",
    );
    const client = await pool.connect();
    try {
      // A friends table as it was before the migration, in a schema of its own, all undone by the rollback.
      await client.query("begin");
      await client.query("create schema names_migration");
      await client.query("set local search_path to names_migration");
      await client.query(`create table friends (
        id int primary key,
        name text not null constraint friends_name_length check (char_length(name) between 1 and 60)
      )`);
      await client.query(`insert into friends (id, name) values
        (1, 'Sam'), (2, 'Sam Kim'), (3, 'Mary Jane Watson'), (4, 'Ana  Lopez'), (5, 'Jo-Ann O''Neil'),
        (6, E'Ben\\tLi'), (7, 'Sam  Kim '), (8, 'Jo '), (9, E'\\tSam Kim')`);
      await client.query(migration);
      const names = await client.query("select first_name, last_name, middle_name, contact_id from friends order by id");
      expect(names.rows).toEqual([
        { first_name: "Sam", last_name: null, middle_name: null, contact_id: null },
        { first_name: "Sam", last_name: "Kim", middle_name: null, contact_id: null },
        { first_name: "Mary", last_name: "Jane Watson", middle_name: null, contact_id: null },
        { first_name: "Ana", last_name: "Lopez", middle_name: null, contact_id: null },
        { first_name: "Jo-Ann", last_name: "O'Neil", middle_name: null, contact_id: null },
        { first_name: "Ben", last_name: "Li", middle_name: null, contact_id: null },
        { first_name: "Sam", last_name: "Kim", middle_name: null, contact_id: null },
        { first_name: "Jo", last_name: null, middle_name: null, contact_id: null },
        { first_name: "Sam", last_name: "Kim", middle_name: null, contact_id: null },
      ]);
      // The old single name stays as it was, for the release before (expand, then contract).
      const kept = await client.query<{ name: string }>("select name from friends where id = 7");
      expect(kept.rows).toEqual([{ name: "Sam  Kim " }]);

      // Break: the release before adding or renaming a friend through "name" alone leaves the parts empty or stale,
      // or a write that sets the parts itself (the API's) gets split again, losing a middle name.
      type Parts = { first_name: string; middle_name: string | null; last_name: string | null };
      const parts = async (id: number) =>
        (await client.query<Parts>("select first_name, middle_name, last_name from friends where id = $1", [id]))
          .rows[0];
      await client.query("insert into friends (id, name) values (20, 'Ana Lopez')");
      expect(await parts(20)).toEqual({ first_name: "Ana", middle_name: null, last_name: "Lopez" });
      await client.query(
        "update friends set name = 'Ana Maria Diaz', first_name = 'Ana', middle_name = 'Maria', last_name = 'Diaz' where id = 20",
      );
      expect(await parts(20)).toEqual({ first_name: "Ana", middle_name: "Maria", last_name: "Diaz" });
      await client.query("update friends set name = 'Anna Diaz' where id = 20");
      expect(await parts(20)).toEqual({ first_name: "Anna", middle_name: null, last_name: "Diaz" });
    } finally {
      await client.query("rollback");
      client.release();
    }
  });
});
