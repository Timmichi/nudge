// A day's note as a page (specs/015-notes, plan.md "Routes"): the Notes list and one page with its lines, tags and
// dates. A friend in Recently deleted isn't shown. Saving a page is save-page.ts.
import type pg from "pg";
import { onDay } from "../../rules/words.js";

export interface PageLine {
  id: string;
  text: string;
  writtenOn: string;
  // Yours or Nudge's; removed ones aren't sent.
  tags: { friendId: string; state: "you" | "auto" }[];
  // "Sam?" or "Who?": the words and the friends it could be.
  unsure: { said: string; friendIds: string[] }[];
  me: "you" | "auto" | null;
  // In What Nudge knows: you or Nudge put it there; removed ones aren't sent.
  known: "you" | "nudge" | null;
  // The line's own mark, "Nudge won't use this".
  wontUse: boolean;
  dates: { place: number; on: string; until: string | null; span: "day" | "days" | "week" | "month"; sure: boolean }[];
}

export interface Page {
  // The note's id; null for a day with no note yet.
  id: string | null;
  day: string;
  title: string;
  // The note's last change, to send back with the next save; null before the first save.
  version: string | null;
  // The whole note is marked "Nudge won't use this"; its lines' own marks are theirs.
  wontUse: boolean;
  lines: PageLine[];
}

export interface PageSummary {
  day: string;
  title: string;
  firstWords: string;
  faces: string[];
}

export interface PageStore {
  // Your pages before `before`, newest first, 30 at a time; `more` when there are older ones.
  pages(userId: string, before: string): Promise<{ days: PageSummary[]; more: boolean }>;
  // Your page for `day`; an empty one (version null) when there's no note yet.
  page(userId: string, day: string): Promise<Page>;
}

export type Db = Pick<pg.PoolClient, "query">;

export const FIRST_WORDS = 80;
const PAGES = 30;
const FACES = 5;

export const titleFor = (day: string) => onDay(day, { weekday: "long", month: "short", day: "numeric" });

// SQL: a line `l` of note_lines as PageLine: its tags and "Sam?"s (friends in Recently deleted left out) and dates.
export const LINE_COLUMNS = `l.id::text as id, l.text, l.written_on::text as "writtenOn",
            coalesce((select json_agg(json_build_object('friendId', t.friend_id, 'state', t.state) order by t.created_at, t.friend_id)
                      from note_tags t join friends f on f.id = t.friend_id and f.deleted_at is null
                      where t.line_id = l.id and t.user_id = l.user_id and t.state in ('you', 'auto')), '[]') as tags,
            coalesce((select json_agg(json_build_object('said', u.said, 'friendIds', u.ids) order by u.said)
                      from (select t.said, json_agg(t.friend_id order by t.created_at, t.friend_id) as ids
                            from note_tags t join friends f on f.id = t.friend_id and f.deleted_at is null
                            where t.line_id = l.id and t.user_id = l.user_id and t.state = 'unsure'
                            group by t.said, t.person) u), '[]') as unsure,
            case when l.about_me in ('you', 'auto') then l.about_me end as me,
            case when l.known in ('you', 'nudge') then l.known end as known, l.known is not distinct from 'removed' as "wontUse",
            coalesce((select json_agg(json_build_object('place', d.place, 'on', d.starts_on, 'until', d.ends_on, 'span', d.span,
                                                        'sure', d.state <> 'guessed') order by d.place)
                      from note_line_dates d where d.line_id = l.id and d.user_id = l.user_id and d.state <> 'removed'), '[]') as dates`;

// SQL: the note `n`'s last change, as the app sends it back with the next save.
export const VERSION = `to_char(n.updated_at at time zone 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS.MS"Z"')`;

export interface FoundNote {
  id: string;
  day: string;
  version: string;
  deleted: boolean;
}

// The one note a day's page stands for, on the routes that go by day: a day can hold several notes (spec 015, "One
// running list"), so it's the day's first note, or its first one in Recently deleted when they're all there. Always
// the same one, so an app that knows only days never saves into one note and reads another.
export async function dayNote(db: Db, userId: string, day: string): Promise<FoundNote | null> {
  const found = await db.query<FoundNote>(
    `select n.id::text as id, n.day::text as day, ${VERSION} as version, n.deleted_at is not null as deleted
     from notes n where n.user_id = $1 and n.day = $2
     order by n.deleted_at is not null, n.created_at, n.id limit 1`,
    [userId, day],
  );
  return found.rows[0] ?? null;
}

// Your note by its id, in Recently deleted or not.
export async function yourNote(db: Db, userId: string, noteId: string): Promise<FoundNote | null> {
  const found = await db.query<FoundNote>(
    `select n.id::text as id, n.day::text as day, ${VERSION} as version, n.deleted_at is not null as deleted
     from notes n where n.user_id = $1 and n.id = $2::uuid`,
    [userId, noteId],
  );
  return found.rows[0] ?? null;
}

// Your note with its lines, or null when it isn't yours or is in Recently deleted.
export async function readNote(db: Db, userId: string, noteId: string): Promise<Page | null> {
  const note = await db.query<{ id: string; day: string; title: string; version: string; wontUse: boolean }>(
    `select n.id::text as id, n.day::text as day, n.title, ${VERSION} as version, n.wont_use as "wontUse"
     from notes n where n.user_id = $1 and n.id = $2::uuid and n.deleted_at is null`,
    [userId, noteId],
  );
  const found = note.rows[0];
  if (found === undefined) return null;
  const lines = await db.query<PageLine>(
    `select ${LINE_COLUMNS}
     from note_lines l where l.note_id = $1 order by l.position`,
    [found.id],
  );
  return { ...found, lines: lines.rows };
}

// Your page for `day`; an empty one (version null) when there's no note yet, or it's in Recently deleted.
export async function readPage(db: Db, userId: string, day: string): Promise<Page> {
  const note = await dayNote(db, userId, day);
  const page = note === null ? null : await readNote(db, userId, note.id);
  return page ?? { id: null, day, title: titleFor(day), version: null, wontUse: false, lines: [] };
}

export function createPageStore(pool: pg.Pool): PageStore {
  return {
    async pages(userId, before) {
      const found = await pool.query<PageSummary>(
        `select n.day::text as day, n.title,
                coalesce((select left(l.text, $3) from note_lines l where l.note_id = n.id order by l.position limit 1), '') as "firstWords",
                array(select t.friend_id::text from note_tags t join friends f on f.id = t.friend_id and f.deleted_at is null
                      join note_lines l on l.id = t.line_id
                      where t.note_id = n.id and t.state in ('you', 'auto')
                      group by t.friend_id order by min(l.position), min(t.created_at), t.friend_id limit $4) as faces
         from (select distinct on (day) id, day, title from notes
               where user_id = $1 and day < $2 and deleted_at is null order by day desc, created_at, id) n
         order by n.day desc limit $5`,
        [userId, before, FIRST_WORDS, FACES, PAGES + 1],
      );
      return { days: found.rows.slice(0, PAGES), more: found.rows.length > PAGES };
    },

    page: (userId, day) => readPage(pool, userId, day),
  };
}
