import { randomUUID } from "node:crypto";
import { readFile } from "node:fs/promises";
import pg from "pg";
import { afterAll, expect, it } from "vitest";

// Migration 0041 (specs/015-notes, "A line Nudge won't use") on copies of the tables as they were before it, with rows in
// them, in a schema of their own, all undone by the rollback.
const pool = new pg.Pool({ connectionString: process.env.DATABASE_URL, max: 1 });
afterAll(() => pool.end());

// Break: a note lost or marked by itself; a removed line's search numbers kept, or another line's lost; or a note the old
// server saves meanwhile, which doesn't name the column, refused.
it("marks no note, and only removed lines lose their numbers", async () => {
  const client = await pool.connect();
  try {
    await client.query("begin");
    await client.query("create schema wont_use_move");
    await client.query("set local search_path to wont_use_move, public");
    for (const table of ["notes", "note_lines", "note_line_vectors"]) {
      await client.query(`create table wont_use_move.${table} (like public.${table} including all)`);
    }
    await client.query("alter table notes drop column wont_use");
    const [you, note, removed, kept, plain] = [randomUUID(), randomUUID(), randomUUID(), randomUUID(), randomUUID()];
    const addNote = (id: string) => client.query("insert into notes (id, user_id, day, title) values ($1, $2, '2026-12-14', 'Mon')", [id, you]);
    await addNote(note);
    for (const [at, [id, known]] of ([[removed, "removed"], [kept, "you"], [plain, null]] as const).entries()) {
      await client.query("insert into note_lines (id, note_id, user_id, position, text, written_on, known) values ($1, $2, $3, $4, 'Tea', '2026-12-14', $5)", [id, note, you, at, known]);
      await client.query("insert into note_line_vectors (line_id, user_id, vector, model) values ($1, $2, $3, 'voyage-4-lite/512')", [id, you, Buffer.alloc(512)]);
    }

    await client.query(await readFile(new URL("../../prisma/migrations/0041_note_wont_use/migration.sql", import.meta.url), "utf8"));

    const later = randomUUID();
    await addNote(later);
    expect((await client.query("select id from notes where not wont_use order by id")).rows).toEqual([note, later].toSorted().map((id) => ({ id })));
    const numbers = await client.query<{ line_id: string }>("select line_id from note_line_vectors order by line_id");
    expect(numbers.rows.map((r) => r.line_id)).toEqual([kept, plain].toSorted());
  } finally {
    await client.query("rollback");
    client.release();
  }
});
