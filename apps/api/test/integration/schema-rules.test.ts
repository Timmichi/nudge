import { randomUUID } from "node:crypto";
import pg from "pg";
import { afterAll, describe, expect, it } from "vitest";

// Rules every table follows, checked on the real migrated database rather than the schema file (spec 003, "The tables";
// specs/data-model.md). Break: a new table or migration that forgets one of them.
const pool = new pg.Pool({ connectionString: process.env.DATABASE_URL, max: 2 });

afterAll(async () => {
  await pool.end();
});

// Our tables: everything in public except Prisma's own bookkeeping.
const tables = async (): Promise<string[]> =>
  (
    await pool.query<{ name: string }>(
      `select table_name as name from information_schema.tables
       where table_schema = 'public' and table_type = 'BASE TABLE' and table_name <> '_prisma_migrations'
       order by 1`,
    )
  ).rows.map((r) => r.name);

describe("every table", () => {
  it("is checked: the list includes users, friends, the bubble tables and ai_calls", async () => {
    expect(await tables()).toEqual(
      expect.arrayContaining(["users", "friends", "bubbles", "bubble_members", "bubble_changes", "ai_calls"]),
    );
  });

  // Founder, 2026-12-06: "there should always be a created-at whenever something is created"; both, no exceptions.
  it("has created_at and updated_at, timestamptz(3), filled in by the database", async () => {
    const columns = await pool.query<{ table: string; column: string; type: string; precision: number; fill: string }>(
      `select table_name as table, column_name as column, data_type as type, datetime_precision as precision,
              coalesce(column_default, '') as fill
       from information_schema.columns
       where table_schema = 'public' and column_name in ('created_at', 'updated_at')`,
    );
    const missing: string[] = [];
    for (const table of await tables()) {
      for (const column of ["created_at", "updated_at"]) {
        const found = columns.rows.find((c) => c.table === table && c.column === column);
        const ok =
          found?.type === "timestamp with time zone" && found.precision === 3 && /CURRENT_TIMESTAMP|now\(\)/.test(found.fill);
        if (!ok) missing.push(`${table}.${column}`);
      }
    }
    expect(missing).toEqual([]);
  });

  it("has the set_updated_at trigger", async () => {
    const triggers = await pool.query<{ table: string }>(
      `select event_object_table as table from information_schema.triggers
       where trigger_schema = 'public' and event_manipulation = 'UPDATE' and action_statement like '%set_updated_at()%'`,
    );
    const withTrigger = new Set(triggers.rows.map((r) => r.table));
    expect((await tables()).filter((t) => !withTrigger.has(t))).toEqual([]);
  });

  // Postgres doesn't index foreign keys by itself; without one, deleting an account scans every history row.
  it("has an index led by each foreign key column", async () => {
    const unindexed = await pool.query<{ fk: string }>(
      `select c.conrelid::regclass::text || '.' || a.attname as fk
       from pg_constraint c
       join pg_attribute a on a.attrelid = c.conrelid and a.attnum = c.conkey[1]
       where c.contype = 'f' and c.connamespace = 'public'::regnamespace
         and not exists (select 1 from pg_index i where i.indrelid = c.conrelid and i.indkey[0] = c.conkey[1])`,
    );
    expect(unindexed.rows).toEqual([]);
  });
});

describe("updated_at", () => {
  // Break: a trigger that never fires, or fires on updates that change nothing (every app open saves the time zone).
  it("moves on a real change and stays on a change to nothing", async () => {
    const id = randomUUID();
    await pool.query("insert into users (id, time_zone, created_at, updated_at) values ($1, 'Europe/Paris', '2026-01-01T00:00:00Z', '2026-01-01T00:00:00Z')", [id]);
    const updatedAt = async () =>
      (await pool.query<{ at: Date }>("select updated_at as at from users where id = $1", [id])).rows[0]?.at.toISOString();

    await pool.query("update users set time_zone = 'Europe/Paris' where id = $1", [id]);
    expect(await updatedAt()).toBe("2026-01-01T00:00:00.000Z");

    await pool.query("update users set time_zone = 'Asia/Tokyo' where id = $1", [id]);
    expect(await updatedAt()).not.toBe("2026-01-01T00:00:00.000Z");
  });
});
