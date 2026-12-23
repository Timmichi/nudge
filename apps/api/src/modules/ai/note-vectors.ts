// Numbers for the lines Notes search may find by meaning (specs/015-notes, "Searching notes"): the pass that asks Voyage
// AI for them, in the background job right after Notes' reading call, so Nudge's own tags count.
import type pg from "pg";
import { soundsLikeCrisis } from "../../rules/crisis.js";
import { SEARCH_CONSENTED_SQL } from "../me/users.js";
import { masker } from "./contact-details.js";
import { MADE_BY, numbersFor, type Voyage } from "./voyage.js";

// One request: Voyage AI takes 1,000 texts and a million tokens. A line is at most 2,000 characters (note_lines_text).
const MOST_LINES = 1000;
const MOST_CHARACTERS = 500_000;
// No one is waiting on screen.
const WAIT_MS = 30_000;

// Whether line `l` may go to Voyage AI, and its numbers be searched: its owner allowed the words that name Voyage AI, its
// fact wasn't removed, its note isn't in Recently deleted, and it's tagged to a friend who isn't there either. Crisis
// words are checked in code (soundsLikeCrisis): a line with them is never sent, so it never has numbers.
export const MAY_GO = `l.known is distinct from 'removed'
  and exists (select 1 from users where id = l.user_id and ${SEARCH_CONSENTED_SQL})
  and exists (select 1 from notes n where n.id = l.note_id and n.user_id = l.user_id and n.deleted_at is null)
  and exists (select 1 from note_tags t join friends f on f.id = t.friend_id and f.user_id = t.user_id
              where t.line_id = l.id and t.user_id = l.user_id and t.state in ('you', 'auto') and f.deleted_at is null)`;

// A line's or a search's words as they're sent: phone numbers and emails swapped for markers.
export const asSent = (text: string): string => masker().masked(text, false);

// Gets numbers for your lines that may have them and don't, newest first. True when more lines wait for another pass.
// Without a key it does nothing. A failed request throws, and its lines wait for the next pass.
export async function fillVectors(voyage: Voyage | null, pool: pg.Pool, userId: string): Promise<boolean> {
  if (voyage === null) return false;
  const waiting = await pool.query<{ id: string; text: string }>(
    `select l.id::text, l.text from note_lines l
     where l.user_id = $1 and btrim(l.text) <> '' and ${MAY_GO}
       and not exists (select 1 from note_line_vectors v where v.line_id = l.id and v.user_id = l.user_id and v.model = $2)
     order by l.written_on desc, l.id`,
    [userId, MADE_BY],
  );
  const lines = waiting.rows.filter((l) => !soundsLikeCrisis(l.text));
  let characters = 0;
  const batch = lines.slice(0, MOST_LINES).filter((l) => (characters += l.text.length) <= MOST_CHARACTERS);
  if (batch.length === 0) return false;
  const vectors = await numbersFor(voyage, pool, userId, batch.map((l) => asSent(l.text)), "document", WAIT_MS);
  // Only for lines that still have the words that were sent. One being saved right now is skipped, so a save never waits
  // on this: it's about to ask for a pass of its own.
  await pool.query(
    `insert into note_line_vectors (line_id, user_id, vector, model)
     select l.id, l.user_id, sent.vector, $5
     from unnest($2::uuid[], $3::text[], $4::bytea[]) as sent (id, words, vector)
     join note_lines l on l.id = sent.id and l.user_id = $1 and l.text = sent.words
     for share of l skip locked
     on conflict (line_id, user_id) do update set vector = excluded.vector, model = excluded.model`,
    [userId, batch.map((l) => l.id), batch.map((l) => l.text), vectors.map((v) => Buffer.from(v.buffer, v.byteOffset, v.byteLength)), MADE_BY],
  );
  return lines.length > batch.length;
}
