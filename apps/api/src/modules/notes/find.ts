// Finding lines across pages (specs/015-notes, spec items 4 and 5): search, and a friend's lines on their page. Pages in
// Recently deleted are left out. Newest day first, a day's newest note first, its lines in order, 50 lines at a time in whole days.
import type pg from "pg";
import { LINE_COLUMNS, type PageLine } from "./pages.js";

export type FoundLine = PageLine & { day: string };
export interface Found {
  lines: FoundLine[];
  more: boolean;
}

export interface LineFinder {
  // Your lines holding every word of `words` (any case), tagged to `friendId` when given, on days before `before`.
  search(userId: string, words: string[], friendId: string | null, before: string | null): Promise<Found>;
  // The lines tagged to your friend (yours or Nudge's), on days before `before`; null when they aren't yours or are
  // in Recently deleted.
  friendLines(userId: string, friendId: string, before: string | null): Promise<Found | null>;
}

const LINES = 50;

// A word as an ilike pattern that matches it anywhere, so "100%" is the words "100%", not a wildcard.
const anywhere = (word: string) => `%${word.replace(/[\\%_]/g, "\\$&")}%`;

// Your lines that pass `where` (SQL on line `l`, `$1` your id, `$2` before or null, then `params`), whole days until
// 50 lines.
async function findLines(pool: pg.Pool, userId: string, before: string | null, where: string, params: unknown[]): Promise<Found> {
  const found = await pool.query<FoundLine & { older: boolean }>(
    `with hits as (
       select l.id, l.position, n.id as note_id, n.created_at, n.day from note_lines l join notes n on n.id = l.note_id
       where l.user_id = $1 and n.user_id = $1 and n.deleted_at is null and ($2::date is null or n.day < $2::date) and ${where}),
     days as (select day, sum(count(*)) over (order by day desc) - count(*) as earlier from hits group by day)
     select ${LINE_COLUMNS}, h.day::text as day, exists (select 1 from days where earlier >= $3) as older
     from hits h join note_lines l on l.id = h.id and l.user_id = $1
     where h.day in (select day from days where earlier < $3)
     order by h.day desc, h.created_at desc, h.note_id, h.position`,
    [userId, before, LINES, ...params],
  );
  const lines = found.rows.map((r): FoundLine => ({ id: r.id, text: r.text, writtenOn: r.writtenOn, tags: r.tags, unsure: r.unsure, me: r.me, known: r.known, dates: r.dates, day: r.day }));
  return { lines, more: found.rows[0]?.older ?? false };
}

const taggedTo = (param: string) =>
  `exists (select 1 from note_tags t where t.line_id = l.id and t.user_id = l.user_id and t.friend_id = ${param} and t.state in ('you', 'auto'))`;

export function createLineFinder(pool: pg.Pool): LineFinder {
  return {
    search(userId, words, friendId, before) {
      return findLines(pool, userId, before, `l.text ilike all($4::text[]) and ($5::uuid is null or ${taggedTo("$5::uuid")})`, [
        words.map(anywhere),
        friendId,
      ]);
    },
    async friendLines(userId, friendId, before) {
      const friend = await pool.query("select 1 from friends where user_id = $1 and id = $2 and deleted_at is null", [userId, friendId]);
      if (friend.rowCount === 0) return null;
      return findLines(pool, userId, before, taggedTo("$4::uuid"), [friendId]);
    },
  };
}
