import type pg from "pg";

// The id of the account's note for `day`, made if there's none, for tests that put lines in with SQL.
export async function noteOn(pool: pg.Pool, userId: string, day: string): Promise<string> {
  const found = await pool.query<{ id: string }>("select id::text from notes where user_id = $1 and day = $2 order by created_at limit 1", [userId, day]);
  if (found.rows[0] !== undefined) return found.rows[0].id;
  const made = await pool.query<{ id: string }>("insert into notes (user_id, day, title) values ($1, $2, 'Notes') returning id::text", [userId, day]);
  if (made.rows[0] === undefined) throw new Error("the note wasn't made");
  return made.rows[0].id;
}
