import { randomUUID } from "node:crypto";
import { readFile } from "node:fs/promises";
import pg from "pg";
import { afterAll, expect, it } from "vitest";
import { dueBubbleAgain } from "../../src/modules/nudges/due-bubble.js";

// Migration 0049 (specs/008-stars-streak: a promise never moves a due day) on a promise made from a rhythm nudge before
// this change, which held the one place Leo has for "Catch up with Leo". Run on the real tables, undone by the rollback.
// Break: no new bubble for Leo while that promise is open, or an open one losing its place, so a second is made.
const pool = new pg.Pool({ connectionString: process.env.DATABASE_URL, max: 1 });

afterAll(async () => {
  await pool.end();
});

it("frees the place an open promise held, and leaves an open nudge's", async () => {
  const sql = await readFile(new URL("../../prisma/migrations/0049_due_bubble_key/migration.sql", import.meta.url), "utf8");
  const client = await pool.connect();
  const you = randomUUID();
  const [leo, mia] = [randomUUID(), randomUUID()];
  const bubble = async (kind: "nudge" | "promise", friendId: string) => {
    const id = randomUUID();
    await client.query(
      `insert into bubbles (id, kind, nudge_type, text, counts_as, day, due_on, first_day, promised_counts_as)
       values ($1, $2, 'rhythm', 'Call', 'call', '2026-12-10', case when $2 = 'nudge' then '2026-12-10'::date end, case when $2 = 'promise' then '2026-12-10'::date end, case when $2 = 'promise' then 'call' end)`,
      [id, kind],
    );
    await client.query("insert into bubble_members (bubble_id, user_id, friend_id, nudge_key) values ($1, $2, $3, $4)", [id, you, friendId, `rhythm:${friendId}`]);
  };
  try {
    await client.query("begin");
    await client.query("insert into users (id, time_zone) values ($1, 'UTC')", [you]);
    await client.query("insert into friends (id, user_id, name) values ($1, $3, 'Leo'), ($2, $3, 'Mia')", [leo, mia, you]);
    await bubble("promise", leo);
    await bubble("nudge", mia);

    await client.query(sql);

    const held = await client.query<{ friend_id: string }>("select friend_id from bubble_members where user_id = $1 and nudge_key is not null", [you]);
    expect(held.rows).toEqual([{ friend_id: mia }]);
    await expect(dueBubbleAgain(client, you, leo, { day: "2026-12-10", dueOn: "2026-12-10" })).resolves.toEqual(expect.any(String));
  } finally {
    await client.query("rollback");
    client.release();
  }
});
