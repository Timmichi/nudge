// Deleting a day's page and bringing it back (specs/015-notes, spec item 9): the page waits 30 days in Recently
// deleted, hidden from the Notes list, its page, search, a friend's lines and the AI, with its lines and tags kept.
import type pg from "pg";
import { inTransaction } from "../../db.js";
import { dayAt } from "../../rules/day.js";
import { wipedOn } from "../../rules/recently-deleted.js";
import { type Page, readPage } from "./pages.js";

export interface NoteBin {
  // Moves your page for `day` to Recently deleted at `now`; false when you have no note that day.
  deleteNote(userId: string, day: string, now: Date): Promise<boolean>;
  // Brings it back and answers it, or answers it as it is when it isn't deleted; null when you have no note that
  // day, or its 30 days are up by `realToday` in `timeZone` (whether or not the wipe has run).
  restoreNote(userId: string, timeZone: string, realToday: string, day: string): Promise<Page | null>;
}

export function createNoteBin(pool: pg.Pool): NoteBin {
  return {
    async deleteNote(userId, day, now) {
      const deleted = await pool.query(
        "update notes set deleted_at = coalesce(deleted_at, $3) where user_id = $1 and day = $2",
        [userId, day, now],
      );
      return deleted.rowCount !== 0;
    },
    restoreNote(userId, timeZone, realToday, day) {
      return inTransaction(pool, async (db) => {
        // Under the note lock, as a save takes it, so a save at the same moment sees the page deleted or back.
        await db.query("select pg_advisory_xact_lock(hashtext('note:' || $1))", [userId]);
        const found = await db.query<{ deleted_at: Date | null }>(
          "select deleted_at from notes where user_id = $1 and day = $2 for update",
          [userId, day],
        );
        const row = found.rows[0];
        if (row === undefined) return null;
        if (row.deleted_at !== null) {
          if (realToday >= wipedOn(dayAt(timeZone, row.deleted_at).date)) return null;
          await db.query("update notes set deleted_at = null where user_id = $1 and day = $2", [userId, day]);
        }
        return readPage(db, userId, day);
      });
    },
  };
}
