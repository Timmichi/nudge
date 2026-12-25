// Finding lines across pages (specs/015-notes, "Searching notes" and spec item 4): search, and a friend's lines on their
// page. Pages in Recently deleted are left out. Newest day first, a day's newest note first, its lines in order, 50 lines at a time in whole days.
import type pg from "pg";
import { LINE_COLUMNS, type PageLine } from "./pages.js";

// `aboutAll`: tagged to every friend asked for, so always true with one friend or none.
export type FoundLine = PageLine & { noteId: string; day: string; aboutAll: boolean };
export interface Found {
  lines: FoundLine[];
  more: boolean;
}

// Where the last page ended: its last line's day, and which group that line was in.
export interface PageEnd {
  day: string;
  aboutAll: boolean;
}

export interface LineFinder {
  // Your lines holding every word of `words` (any case) and, when `friendIds` has any, tagged to at least one of them
  // (each named once): the lines about all of them first, then the rest, after the page that ended at `after`.
  search(userId: string, words: string[], friendIds: string[], after: PageEnd | null): Promise<Found>;
  // The lines tagged to your friend (yours or Nudge's), on days before `before`; null when they aren't yours or are
  // in Recently deleted.
  friendLines(userId: string, friendId: string, before: string | null): Promise<Found | null>;
}

const LINES = 50;

// A word as an ilike pattern that matches it anywhere, so "100%" is the words "100%", not a wildcard.
export const anywhere = (word: string) => `%${word.replace(/[\\%_]/g, "\\$&")}%`;

// Your lines ($1) on pages outside Recently deleted, tagged to at least one of the friends in $4 (any line when it's
// empty). A friend who isn't yours or is in Recently deleted finds nothing, but still counts toward "all", so deleting one
// between two pages skips no line.
export const LINES_IN_REACH = `
  select l.id, l.text, l.position, n.id as note_id, n.created_at, n.day,
    t.friends = cardinality($4::uuid[]) as about_all
  from note_lines l join notes n on n.id = l.note_id
  cross join lateral (select count(*) as friends from note_tags t join friends f on f.id = t.friend_id and f.user_id = t.user_id
    where t.line_id = l.id and t.user_id = l.user_id and t.friend_id = any($4::uuid[]) and t.state in ('you', 'auto') and f.deleted_at is null) t
  where l.user_id = $1 and n.user_id = $1 and n.deleted_at is null and (t.friends > 0 or cardinality($4::uuid[]) = 0)`;

// Your lines in reach of `friendIds` holding every word, those about all of them first, whole days until 50 lines. A row
// comparison puts true after false, so `(about_all, day) < (…)` is everything that comes later in this order.
async function findLines(pool: pg.Pool, userId: string, words: string[], friendIds: string[], after: PageEnd | null): Promise<Found> {
  const found = await pool.query<FoundLine & { older: boolean }>(
    `with hits as (select * from (${LINES_IN_REACH}) l where l.text ilike all($3::text[])),
     later as (select * from hits where $5::date is null or (about_all, day) < ($6::boolean, $5::date)),
     days as (select about_all, day, sum(count(*)) over (order by about_all desc, day desc) - count(*) as earlier from later group by about_all, day)
     select ${LINE_COLUMNS}, h.note_id::text as "noteId", h.day::text as day, h.about_all as "aboutAll", exists (select 1 from days where earlier >= $2) as older
     from later h join days d on d.about_all = h.about_all and d.day = h.day join note_lines l on l.id = h.id and l.user_id = $1
     where d.earlier < $2
     order by h.about_all desc, h.day desc, h.created_at desc, h.note_id, h.position`,
    [userId, LINES, words.map(anywhere), friendIds, after?.day ?? null, after?.aboutAll ?? null],
  );
  const lines = found.rows.map((r): FoundLine => ({ id: r.id, text: r.text, writtenOn: r.writtenOn, tags: r.tags, unsure: r.unsure, me: r.me, known: r.known, wontUse: r.wontUse, dates: r.dates, noteId: r.noteId, day: r.day, aboutAll: r.aboutAll }));
  return { lines, more: found.rows[0]?.older ?? false };
}

export function createLineFinder(pool: pg.Pool): LineFinder {
  return {
    search(userId, words, friendIds, after) {
      return findLines(pool, userId, words, friendIds, after);
    },
    async friendLines(userId, friendId, before) {
      const friend = await pool.query("select 1 from friends where user_id = $1 and id = $2 and deleted_at is null", [userId, friendId]);
      if (friend.rowCount === 0) return null;
      return findLines(pool, userId, [], [friendId], before === null ? null : { day: before, aboutAll: true });
    },
  };
}
