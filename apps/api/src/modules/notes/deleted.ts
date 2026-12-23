// Deleting a day's page and bringing it back (specs/015-notes, spec item 9): the page waits 30 days in Recently
// deleted, hidden from the Notes list, its page, search, a friend's lines and the AI, with its lines and tags kept.
import type pg from "pg";
import { inTransaction } from "../../db.js";
import { dayAt, daySql } from "../../rules/day.js";
import { wipedOn } from "../../rules/recently-deleted.js";
import { endLineNudges } from "./line-nudges.js";
import { dayNote, FIRST_WORDS, type Page, readNote, readPage } from "./pages.js";

// A page in Recently deleted: its day, title and first words, when it was deleted and that day (your local date).
export interface DeletedNote {
  day: string;
  title: string;
  firstWords: string;
  deletedAt: Date;
  deletedOn: string;
}

export interface NoteBin {
  // Moves your page for `day` to Recently deleted at `now`; false when you have no note that day.
  deleteNote(userId: string, day: string, now: Date): Promise<boolean>;
  // Brings it back and answers it, or answers it as it is when it isn't deleted; null when you have no note that
  // day, or its 30 days are up by `realToday` in `timeZone` (whether or not the wipe has run).
  restoreNote(userId: string, timeZone: string, realToday: string, day: string): Promise<Page | null>;
  // Delete now: your page for `day` in Recently deleted, gone for good with its lines; false when it isn't there.
  deleteNoteNow(userId: string, day: string): Promise<boolean>;
  // Your deleted pages, newest deleted first, leaving out any the wipe is due to take by `realToday`.
  deletedNotes(userId: string, timeZone: string, realToday: string): Promise<DeletedNote[]>;
}

// SQL: of the day's notes ($2) in Recently deleted, the one deleted last: what Undo and Restore by day mean.
const LAST_DELETED =
  "select id from notes where user_id = $1 and day = $2 and deleted_at is not null order by deleted_at desc, created_at, id limit 1";

export function createNoteBin(pool: pg.Pool): NoteBin {
  return {
    deleteNote(userId, day, now) {
      return inTransaction(pool, async (db) => {
        // Under the note lock, as every save takes it, so a line saved at the same moment lands before the page goes
        // (and goes with it) or is refused after (from /code-review).
        await db.query("select pg_advisory_xact_lock(hashtext('note:' || $1))", [userId]);
        const note = await dayNote(db, userId, day);
        if (note === null) return false;
        await db.query("update notes set deleted_at = coalesce(deleted_at, $3) where user_id = $1 and id = $2", [userId, note.id, now]);
        // Its open nudges end at once and stay ended after Restore (spec item 9).
        const lines = await db.query<{ id: string }>("select id from note_lines where note_id = $1 and user_id = $2", [note.id, userId]);
        await endLineNudges(db, userId, lines.rows.map((l) => l.id));
        return true;
      });
    },
    async deleteNoteNow(userId, day) {
      const result = await pool.query(`delete from notes where id = (${LAST_DELETED})`, [userId, day]);
      return result.rowCount === 1;
    },
    async deletedNotes(userId, timeZone, realToday) {
      const found = await pool.query<DeletedNote>(
        `select n.day::text as day, n.title,
                coalesce((select left(l.text, $3) from note_lines l where l.note_id = n.id order by l.position limit 1), '') as "firstWords",
                n.deleted_at as "deletedAt", ${daySql("n.deleted_at", "$2")}::text as "deletedOn"
         from notes n where n.user_id = $1 and n.deleted_at is not null order by n.deleted_at desc, n.day desc`,
        [userId, timeZone, FIRST_WORDS],
      );
      return found.rows.filter(({ deletedOn }) => wipedOn(deletedOn) > realToday);
    },
    restoreNote(userId, timeZone, realToday, day) {
      return inTransaction(pool, async (db) => {
        // Under the note lock, as a save takes it, so a save at the same moment sees the page deleted or back.
        await db.query("select pg_advisory_xact_lock(hashtext('note:' || $1))", [userId]);
        const found = await db.query<{ id: string; deleted_at: Date }>(
          `select id, deleted_at from notes where id = (${LAST_DELETED})`,
          [userId, day],
        );
        const row = found.rows[0];
        if (row === undefined) return (await dayNote(db, userId, day)) === null ? null : readPage(db, userId, day);
        if (realToday >= wipedOn(dayAt(timeZone, row.deleted_at).date)) return null;
        await db.query("update notes set deleted_at = null where user_id = $1 and id = $2", [userId, row.id]);
        return readNote(db, userId, row.id);
      });
    },
  };
}
