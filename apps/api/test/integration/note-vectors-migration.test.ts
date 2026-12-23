import { randomUUID } from "node:crypto";
import { readFile } from "node:fs/promises";
import pg from "pg";
import { afterAll, expect, it } from "vitest";

// Migration 0040 (specs/015-notes, "Searching notes") on copies of note_lines and ai_calls as they were before it, with
// rows in them, in a schema of their own, all undone by the rollback.
const pool = new pg.Pool({ connectionString: process.env.DATABASE_URL, max: 1 });
afterAll(() => pool.end());

const BEFORE = ["nightly_nudges", "reroll", "tidy", "screen", "read_lines"];

// Break: a line or a logged call lost or refused; numbers of the wrong size kept; or a line's old numbers left behind
// when its words change or it's deleted, or lost when only its place changes.
it("keeps every line and call, and a line's numbers go with its words", async () => {
  const client = await pool.connect();
  try {
    await client.query("begin");
    await client.query("create schema vectors_move");
    await client.query("set local search_path to vectors_move, public");
    await client.query("create table vectors_move.note_lines (like public.note_lines including all)");
    await client.query("create table vectors_move.ai_calls (like public.ai_calls including all)");
    await client.query("alter table ai_calls drop constraint ai_calls_embed_words, drop constraint ai_calls_purpose");
    await client.query("alter table ai_calls add constraint ai_calls_purpose check (purpose <> 'embed')");
    const you = randomUUID();
    await client.query("insert into users (id, time_zone) values ($1, 'America/Los_Angeles')", [you]);
    const [knee, tea] = [randomUUID(), randomUUID()];
    await client.query(
      `insert into note_lines (id, note_id, user_id, position, text, written_on)
       values ($1, gen_random_uuid(), $3, 0, 'Priya has knee surgery', '2026-12-14'), ($2, gen_random_uuid(), $3, 0, 'Noah likes tea', '2026-12-15')`,
      [knee, tea, you],
    );
    const log = (purpose: string, words: string | null = null) =>
      client.query(
        `insert into ai_calls (user_id, purpose, model, input_tokens, output_tokens, cost_usd, result, input_text)
         values ($1, $2, 'm', 1, 1, 0, 'ok', $3)`,
        [you, purpose, words],
      );
    for (const purpose of BEFORE) await log(purpose);

    await client.query(await readFile(new URL("../../prisma/migrations/0040_note_line_vectors/migration.sql", import.meta.url), "utf8"));

    expect((await client.query("select text from note_lines order by written_on")).rows).toEqual([{ text: "Priya has knee surgery" }, { text: "Noah likes tea" }]);
    expect((await client.query("select purpose from ai_calls order by purpose")).rows.map((r: { purpose: string }) => r.purpose)).toEqual(BEFORE.toSorted());
    const save = (line: string, size = 512) =>
      client.query("insert into note_line_vectors (line_id, user_id, vector, model) values ($1, $2, $3, 'voyage-4-lite/512')", [line, you, Buffer.alloc(size)]);
    const refused = async (what: () => Promise<unknown>, constraint: string) => {
      await client.query("savepoint refused");
      await expect(what()).rejects.toMatchObject({ constraint });
      await client.query("rollback to refused");
    };
    await save(knee);
    await save(tea);
    await log("embed");
    await refused(() => log("embed", "Priya has knee surgery"), "ai_calls_embed_words");
    await client.query("update note_lines set position = 3");
    const left = async () => (await client.query<{ line_id: string }>("select line_id from note_line_vectors order by line_id")).rows.map((r) => r.line_id);
    expect(await left()).toEqual([knee, tea].toSorted());
    await client.query("update note_lines set text = 'Priya has hip surgery' where id = $1", [knee]);
    expect(await left()).toEqual([tea]);
    await refused(() => save(knee, 511), "note_line_vectors_vector");
    await client.query("delete from note_lines where id = $1", [tea]);
    expect(await left()).toEqual([]);
  } finally {
    await client.query("rollback");
    client.release();
  }
});
