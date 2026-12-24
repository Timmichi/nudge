import { randomUUID } from "node:crypto";
import { readFile } from "node:fs/promises";
import pg from "pg";
import { afterAll, describe, expect, it } from "vitest";

// Migration 0042 (specs/016-repeats, plan.md "Tables") on promises and reminders made before repeats. Run on copies of
// the two tables without its columns, in a schema of their own, all undone by the rollback.
const pool = new pg.Pool({ connectionString: process.env.DATABASE_URL, max: 1 });

afterAll(async () => {
  await pool.end();
});

describe("adding repeats", () => {
  // Break: the migration changing, or refusing, a promise or reminder that no repeat made.
  it("leaves existing promises and reminders as they were, made by no repeat", async () => {
    const sql = await readFile(new URL("../../prisma/migrations/0042_repeats/migration.sql", import.meta.url), "utf8");
    const client = await pool.connect();
    try {
      await client.query("begin");
      await client.query("create schema before_repeats");
      await client.query("set local search_path to before_repeats, public");
      for (const table of ["bubbles", "reminders"]) {
        await client.query(`create table before_repeats.${table} (like public.${table} including all)`);
        await client.query(`alter table before_repeats.${table} drop column regular_id, drop column regular_day`);
      }
      const you = randomUUID();
      await client.query("insert into users (id, time_zone) values ($1, 'America/Los_Angeles')", [you]);
      await client.query(
        `insert into bubbles (kind, text, counts_as, day, first_day, promised_counts_as)
         values ('promise', 'Basketball', 'meet_up', '2026-12-08', '2026-12-08', 'meet_up')`,
      );
      await client.query(
        "insert into reminders (user_id, what, day, action_id) values ($1, 'Bring the cake', '2026-12-18', $2)",
        [you, randomUUID()],
      );
      const rows = async () => ({
        promises: (await client.query<object>("select * from bubbles")).rows,
        reminders: (await client.query<object>("select * from reminders")).rows,
      });
      const before = await rows();
      expect([before.promises.length, before.reminders.length]).toEqual([1, 1]);

      // An index can't be built CONCURRENTLY inside a transaction, which the rollback needs.
      await client.query(sql.replaceAll(" CONCURRENTLY", ""));

      const byNoRepeat = (row: object) => ({ ...row, regular_id: null, regular_day: null });
      expect(await rows()).toEqual({
        promises: before.promises.map(byNoRepeat),
        reminders: before.reminders.map(byNoRepeat),
      });
    } finally {
      await client.query("rollback");
      client.release();
    }
  });
});
