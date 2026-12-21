import { randomUUID } from "node:crypto";
import { readFile } from "node:fs/promises";
import pg from "pg";
import { afterAll, describe, expect, it } from "vitest";

// Migration 0025 (specs/015-notes, plan.md "Tables"): each line in notes.body moves into note_lines with its id, in its
// place, written on its note's day; tags become you (was confirmed) or auto (was suggested) and point at a real line.
// Run on a copy of notes and of note_tags as they were before 0025, in a schema of their own, all undone by the
// rollback.
const pool = new pg.Pool({ connectionString: process.env.DATABASE_URL, max: 2 });

afterAll(async () => {
  await pool.end();
});

async function beforeTheMove(run: (client: pg.PoolClient) => Promise<void>): Promise<void> {
  const client = await pool.connect();
  try {
    await client.query("begin");
    await client.query("create schema note_move");
    await client.query("set local search_path to note_move, public");
    await client.query("create table note_move.notes (like public.notes including all)");
    // 0027 dropped notes.body; the copy gets it back as 0015 made it.
    await client.query(`alter table note_move.notes add column body jsonb not null default '[]'`);
    // note_tags as 0015 made it.
    await client.query(`
      create table note_move.note_tags (
        id uuid primary key default gen_random_uuid(), note_id uuid not null, user_id uuid not null, line_id uuid not null,
        friend_id uuid not null, state text not null constraint note_tags_state check (state in ('confirmed', 'suggested')),
        created_at timestamptz(3) not null default current_timestamp, updated_at timestamptz(3) not null default current_timestamp)`);
    await client.query("create unique index on note_move.note_tags (note_id, line_id, friend_id)");
    await run(client);
  } finally {
    await client.query("rollback");
    client.release();
  }
}

const migration = () => readFile(new URL("../../prisma/migrations/0025_note_lines/migration.sql", import.meta.url), "utf8");
const dropBody = () => readFile(new URL("../../prisma/migrations/0027_drop_note_body/migration.sql", import.meta.url), "utf8");

describe("moving note lines into their own table", () => {
  // Break: a line lost, given a new id, put out of order or on the wrong day; a tag left with its old state; or
  // deleting a line leaving its tags behind.
  it("keeps every line, id, place and tag, and a deleted line takes its tags", async () => {
    await beforeTheMove(async (client) => {
      const you = randomUUID();
      await client.query("insert into users (id, time_zone) values ($1, 'America/Los_Angeles')", [you]);
      const priya = (await client.query<{ id: string }>("insert into friends (user_id, name) values ($1, 'Priya') returning id", [you])).rows[0]?.id;
      const [job, vegetarian, away] = [randomUUID(), randomUUID(), randomUUID()];
      const page = async (day: string, lines: { id: string; text: string }[]) =>
        (
          await client.query<{ id: string }>("insert into notes (user_id, day, title, body) values ($1, $2, 'Note', $3::jsonb) returning id", [
            you,
            day,
            JSON.stringify(lines),
          ])
        ).rows[0]?.id ?? "";
      const monday = await page("2026-12-14", [
        { id: job, text: "Priya got the Figma job" },
        { id: vegetarian, text: "She's been vegetarian since last year" },
      ]);
      const tuesday = await page("2026-12-15", [{ id: away, text: "I'm away Jan 3 to 10" }]);
      for (const [line, state] of [[job, "confirmed"], [vegetarian, "suggested"]] as const) {
        await client.query("insert into note_tags (note_id, user_id, line_id, friend_id, state) values ($1, $2, $3, $4, $5)", [
          monday,
          you,
          line,
          priya,
          state,
        ]);
      }

      await client.query(await migration());

      const lines = await client.query(
        "select id, note_id, position, text, written_on::text from note_lines order by written_on, position",
      );
      expect(lines.rows).toEqual([
        { id: job, note_id: monday, position: 0, text: "Priya got the Figma job", written_on: "2026-12-14" },
        { id: vegetarian, note_id: monday, position: 1, text: "She's been vegetarian since last year", written_on: "2026-12-14" },
        { id: away, note_id: tuesday, position: 0, text: "I'm away Jan 3 to 10", written_on: "2026-12-15" },
      ]);
      const tags = async () =>
        (await client.query<{ line_id: string; state: string }>("select line_id, state from note_tags order by state desc")).rows;
      expect(await tags()).toEqual([
        { line_id: job, state: "you" },
        { line_id: vegetarian, state: "auto" },
      ]);

      await client.query("delete from note_lines where id = $1", [job]);
      expect(await tags()).toEqual([{ line_id: vegetarian, state: "auto" }]);
      await client.query("savepoint old_state");
      await expect(
        client.query("update note_tags set state = 'confirmed' where line_id = $1", [vegetarian]),
      ).rejects.toThrow(/note_tags_state/);
      await client.query("rollback to savepoint old_state");
    });
  });

  // From /code-review: a tag whose line isn't in the body is stopped on, never deleted unseen. Break: the migration
  // deleting it and carrying on.
  it("stops, with the count, on a tag whose line isn't in the note", async () => {
    await beforeTheMove(async (client) => {
      const you = randomUUID();
      await client.query("insert into users (id, time_zone) values ($1, 'America/Los_Angeles')", [you]);
      const noah = (await client.query<{ id: string }>("insert into friends (user_id, name) values ($1, 'Noah') returning id", [you])).rows[0]?.id;
      const note = (await client.query<{ id: string }>("insert into notes (user_id, day, title) values ($1, '2026-12-14', 'Note') returning id", [you]))
        .rows[0]?.id;
      await client.query("insert into note_tags (note_id, user_id, line_id, friend_id, state) values ($1, $2, $3, $4, 'confirmed')", [
        note,
        you,
        randomUUID(),
        noah,
      ]);
      await expect(client.query(await migration())).rejects.toThrow(/1 note tags point at a line that is not in notes.body/);
    });
  });

  // Break: 0027 dropping the column without first moving in a line the release before 0025 saved there during the
  // deploy (that line would be lost), or moving in a line again under a new id.
  it("0027 moves in a line saved to the old body after 0025, keeps the others, and drops the column", async () => {
    await beforeTheMove(async (client) => {
      const you = randomUUID();
      await client.query("insert into users (id, time_zone) values ($1, 'America/Los_Angeles')", [you]);
      const [kept, late] = [randomUUID(), randomUUID()];
      const note = (
        await client.query<{ id: string }>("insert into notes (user_id, day, title, body) values ($1, '2026-12-14', 'Note', $2::jsonb) returning id", [
          you,
          JSON.stringify([{ id: kept, text: "Already moved" }]),
        ])
      ).rows[0]?.id;
      await client.query(await migration());
      await client.query("update notes set body = $1::jsonb where id = $2", [
        JSON.stringify([
          { id: kept, text: "Already moved" },
          { id: late, text: "Saved by the old release" },
        ]),
        note,
      ]);

      await client.query(await dropBody());

      const lines = await client.query("select id, position, text from note_lines order by position");
      expect(lines.rows).toEqual([
        { id: kept, position: 0, text: "Already moved" },
        { id: late, position: 1, text: "Saved by the old release" },
      ]);
      const columns = await client.query("select 1 from information_schema.columns where table_schema = 'note_move' and table_name = 'notes' and column_name = 'body'");
      expect(columns.rowCount).toBe(0);
    });
  });
});
