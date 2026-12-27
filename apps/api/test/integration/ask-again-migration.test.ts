import { randomUUID } from "node:crypto";
import { readFile } from "node:fs/promises";
import pg from "pg";
import { afterAll, expect, it } from "vitest";

// Migration 0048 (specs/008-stars-streak "The check-in": it never closes) on promises the old check-in closed. Run on
// the real tables, undone by the rollback. Break: a promise you answered No to, or gave a new day, asked about again.
const pool = new pg.Pool({ connectionString: process.env.DATABASE_URL, max: 1 });

afterAll(async () => {
  await pool.end();
});

it("asks again only about a promise the old check-in closed with no answer from you", async () => {
  const sql = await readFile(new URL("../../prisma/migrations/0048_ask_again/migration.sql", import.meta.url), "utf8");
  const client = await pool.connect();
  const you = randomUUID();
  const leo = randomUUID();
  // Days before the one it is now for you, which ended its last one at 3 AM.
  const promise = async (daysAgo: number, state: string, makesUpFor: string | null = null): Promise<string> => {
    const id = randomUUID();
    await client.query(
      `insert into bubbles (id, kind, text, counts_as, day, first_day, promised_counts_as, makes_up_for_bubble_id)
       select $1, 'promise', 'Call', 'call', d, d, 'call', $3
       from (select (now() at time zone 'UTC' - interval '3 hours')::date - $2::int as d) on_day`,
      [id, daysAgo, makesUpFor],
    );
    await client.query("insert into bubble_members (bubble_id, user_id, friend_id, state) values ($1, $2, $3, $4)", [id, you, leo, state]);
    return id;
  };
  try {
    await client.query("begin");
    await client.query("insert into users (id, time_zone) values ($1, 'UTC')", [you]);
    await client.query("insert into friends (id, user_id, name) values ($1, $2, 'Leo')", [leo, you]);
    const closed = await promise(6, "missed");
    const tooOld = await promise(7, "missed");
    const saidNo = await promise(3, "missed");
    await client.query(
      `insert into check_in_days (user_id, day, first_shown_at, closes_at, settled_at, settled_by)
       select $1, day, now(), now(), now(), 'submit' from bubbles where id = $2`,
      [you, saidNo],
    );
    const newDay = await promise(2, "missed");
    await promise(-2, "open", newDay);

    await client.query(sql);

    const states = await client.query<{ id: string; state: string }>("select bubble_id as id, state from bubble_members where user_id = $1", [you]);
    const after = Object.fromEntries(states.rows.map((r) => [r.id, r.state]));
    expect([closed, tooOld, saidNo, newDay].map((id) => after[id])).toEqual(["open", "missed", "missed", "missed"]);
  } finally {
    await client.query("rollback");
    client.release();
  }
});
