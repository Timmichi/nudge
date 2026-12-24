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

// Whether line `l` may go to Voyage AI, and its numbers be searched: its owner allowed the words that name Voyage AI,
// neither it nor its note is marked "Nudge won't use this", its note isn't in Recently deleted, and it's tagged to a
// friend who isn't there either. Crisis words are checked in code (fillVectors): a note with them sends none of its
// lines.
export const MAY_GO = `l.known is distinct from 'removed'
  and exists (select 1 from users where id = l.user_id and ${SEARCH_CONSENTED_SQL})
  and exists (select 1 from notes n where n.id = l.note_id and n.user_id = l.user_id and n.deleted_at is null and not n.wont_use)
  and exists (select 1 from note_tags t join friends f on f.id = t.friend_id and f.user_id = t.user_id
              where t.line_id = l.id and t.user_id = l.user_id and t.state in ('you', 'auto') and f.deleted_at is null)`;

// A line's or a search's words as they're sent: phone numbers and emails swapped for markers.
export const asSent = (text: string): string => masker().masked(text, false);

// Gets numbers for your lines that may have them and don't, newest first. True when more lines wait for another pass.
// Without a key it does nothing. A failed request throws, and its lines wait for the next pass.
export async function fillVectors(voyage: Voyage | null, pool: pg.Pool, userId: string): Promise<boolean> {
  if (voyage === null) return false;
  // The waiting lines, with the rest of their notes.
  const found = await pool.query<{ id: string; noteId: string; title: string; text: string; position: number; waiting: boolean }>(
    `with waiting as (
       select l.id, l.note_id from note_lines l
       where l.user_id = $1 and btrim(l.text) <> '' and ${MAY_GO}
         and not exists (select 1 from note_line_vectors v where v.line_id = l.id and v.user_id = l.user_id and v.model = $2))
     select l.id::text, n.id::text as "noteId", n.title, l.text, l.position, l.id in (select id from waiting) as waiting
     from note_lines l join notes n on n.id = l.note_id and n.user_id = l.user_id
     where l.user_id = $1 and l.note_id in (select note_id from waiting)
     order by l.written_on desc, l.id`,
    [userId, MADE_BY],
  );
  // Crisis words hold back their whole note: in its title, on any line, or running from one line to the next.
  const notes = new Map<string, string[]>();
  for (const line of found.rows.toSorted((a, b) => a.position - b.position)) {
    const words = notes.get(line.noteId) ?? [line.title];
    notes.set(line.noteId, words);
    words.push(line.text);
  }
  const heldBack = new Set([...notes].filter(([, words]) => [...words, words.join(" ")].some((text) => soundsLikeCrisis(text))).map(([id]) => id));
  const lines = found.rows.filter((l) => l.waiting && !heldBack.has(l.noteId));
  const batch: typeof lines = [];
  let characters = 0;
  for (const line of lines) {
    characters += line.text.length;
    if (batch.length === MOST_LINES || characters > MOST_CHARACTERS) break;
    batch.push(line);
  }
  if (batch.length === 0) return false;
  const vectors = await numbersFor(voyage, pool, userId, batch.map((l) => asSent(l.text)), "document", WAIT_MS);
  // Only for lines that still have the words that were sent and may still go. One being saved right now, or in a note being
  // marked right now, is skipped, so neither waits on this and no numbers are left behind the mark.
  const saved = await pool.query(
    `insert into note_line_vectors (line_id, user_id, vector, model)
     select l.id, l.user_id, sent.vector, $5
     from unnest($2::uuid[], $3::text[], $4::bytea[]) as sent (id, words, vector)
     join note_lines l on l.id = sent.id and l.user_id = $1 and l.text = sent.words
     join notes its on its.id = l.note_id and its.user_id = l.user_id and not its.wont_use
     where ${MAY_GO}
     for share of l, its skip locked
     on conflict (line_id, user_id) do update set vector = excluded.vector, model = excluded.model`,
    [userId, batch.map((l) => l.id), batch.map((l) => l.text), vectors.map((v) => Buffer.from(v.buffer, v.byteOffset, v.byteLength)), MADE_BY],
  );
  // A line skipped here waits for another pass too, which leaves it out when it may no longer go.
  return lines.length > batch.length || (saved.rowCount ?? 0) < batch.length;
}
