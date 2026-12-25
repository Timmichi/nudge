// The Notes tab's one running list (specs/015-notes, "One running list"): every note, newest first, as many a day as
// you wrote, or only a friend's.
import type pg from "pg";
import { LINE_COLUMNS, type Page, type PageLine, readNote, VERSION } from "./pages.js";

export interface ListedNote {
  id: string;
  day: string;
  version: string;
  wontUse: boolean;
  lines: PageLine[];
}

export interface NoteList {
  // Your notes older than the note `before`, 30 at a time, only those tagged to `friendId` when given; `more` when
  // there are older ones. Null when the friend or that note isn't yours, or the friend is in Recently deleted.
  noteList(userId: string, friendId: string | null, before: string | null): Promise<{ notes: ListedNote[]; more: boolean } | null>;
  // One note with its lines; null when it isn't yours or is in Recently deleted.
  oneNote(userId: string, noteId: string): Promise<Page | null>;
}

const NOTES = 30;

export function createNoteList(pool: pg.Pool): NoteList {
  return {
    async noteList(userId, friendId, before) {
      const known = await pool.query<{ friend: boolean; note: boolean }>(
        `select $2::uuid is null or exists (select 1 from friends where user_id = $1 and id = $2::uuid and deleted_at is null) as friend,
                $3::uuid is null or exists (select 1 from notes where user_id = $1 and id = $3::uuid) as note`,
        [userId, friendId, before],
      );
      if (!known.rows[0]?.friend || !known.rows[0].note) return null;
      // A note with every line taken out has nothing to show.
      const found = await pool.query<Omit<ListedNote, "lines">>(
        `select n.id::text as id, n.day::text as day, ${VERSION} as version, n.wont_use as "wontUse"
         from notes n
         where n.user_id = $1 and n.deleted_at is null
           and exists (select 1 from note_lines l where l.note_id = n.id)
           and ($2::uuid is null or exists (select 1 from note_tags t where t.note_id = n.id and t.user_id = $1
                                            and t.friend_id = $2::uuid and t.state in ('you', 'auto')))
           and ($3::uuid is null or (n.day, n.created_at, n.id) < (select b.day, b.created_at, b.id from notes b where b.id = $3::uuid and b.user_id = $1))
         order by n.day desc, n.created_at desc, n.id desc limit $4`,
        [userId, friendId, before, NOTES + 1],
      );
      const notes = found.rows.slice(0, NOTES);
      const lines = await pool.query<PageLine & { noteId: string }>(
        `select l.note_id::text as "noteId", ${LINE_COLUMNS}
         from note_lines l where l.user_id = $1 and l.note_id = any($2::uuid[]) order by l.position`,
        [userId, notes.map((n) => n.id)],
      );
      return {
        notes: notes.map((note) => ({ ...note, lines: lines.rows.filter((l) => l.noteId === note.id) })),
        more: found.rows.length > NOTES,
      };
    },
    oneNote: (userId, noteId) => readNote(pool, userId, noteId),
  };
}
