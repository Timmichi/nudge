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
  dates: { place: number; on: string; until: string | null; span: "day" | "days" | "week" | "month"; sure: boolean }[];
}

export interface Page {
  day: string;
  title: string;
  // The note's last change, to send back with the next save; null before the first save.
  version: string | null;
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
            case when l.known in ('you', 'nudge') then l.known end as known,
            coalesce((select json_agg(json_build_object('place', d.place, 'on', d.starts_on, 'until', d.ends_on, 'span', d.span,
                                                        'sure', d.state <> 'guessed') order by d.place)
                      from note_line_dates d where d.line_id = l.id and d.user_id = l.user_id and d.state <> 'removed'), '[]') as dates`;

export async function readPage(db: Db, userId: string, day: string): Promise<Page> {
  const note = await db.query<{ id: string; title: string; version: string }>(
    `select id, title, to_char(updated_at at time zone 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS.MS"Z"') as version
     from notes where user_id = $1 and day = $2 and deleted_at is null`,
    [userId, day],
  );
  const found = note.rows[0];
  if (found === undefined) return { day, title: titleFor(day), version: null, lines: [] };
  const lines = await db.query<PageLine>(
    `select ${LINE_COLUMNS}
     from note_lines l where l.note_id = $1 order by l.position`,
    [found.id],
  );
  return { day, title: found.title, version: found.version, lines: lines.rows };
}

export function createPageStore(pool: pg.Pool): PageStore {
  return {
    async pages(userId, before) {
      const found = await pool.query<PageSummary>(
        `select n.day::text as day, n.title,
                coalesce((select left(l.text, $3) from note_lines l where l.note_id = n.id order by l.position limit 1), '') as "firstWords",
                array(select t.friend_id::text from note_tags t join friends f on f.id = t.friend_id and f.deleted_at is null
                      where t.note_id = n.id and t.state in ('you', 'auto')
                      group by t.friend_id order by min(t.created_at) limit $4) as faces
         from notes n where n.user_id = $1 and n.day < $2 and n.deleted_at is null
         order by n.day desc limit $5`,
        [userId, before, FIRST_WORDS, FACES, PAGES + 1],
      );
      return { days: found.rows.slice(0, PAGES), more: found.rows.length > PAGES };
    },

    page: (userId, day) => readPage(pool, userId, day),
  };
}
