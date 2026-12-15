// Next day and Start over (specs/006-nudges "The rules": pretend days only move forward), for staging and the Mac.
// Every query is by your own account id.
import type pg from "pg";
import { inTransaction } from "../../db.js";

export interface PretendDays {
  // Whether you share a bubble with another account: Next day and Start over are refused then, so pretend days never
  // reach theirs and Start over never deletes your part of their bubble.
  sharesBubbles(userId: string): Promise<boolean>;
  // One more pretend day: your new days_ahead, or null with no account.
  nextDay(userId: string): Promise<number | null>;
  // Clears your test data: your bubbles, their changes and their stars; each friend's last catch-up, "more often" due
  // day and waiting "less often" rhythm (a "Sam cancelled" day goes with its bubble); a break started after
  // `realToday` (on a pretend day); nudges_made_for, and days_ahead back to 0. Each friend's added day goes back to
  // when you really added them (the samples move it). Friends, rhythms, birthdays and other breaks stay as they stand.
  // False with no account.
  startOver(userId: string, realToday: string): Promise<boolean>;
}

export function pretendDays(pool: pg.Pool): PretendDays {
  return {
    async sharesBubbles(userId) {
      const shared = await pool.query(
        `select 1 from bubble_members mine join bubble_members other
           on other.bubble_id = mine.bubble_id and other.user_id <> mine.user_id
         where mine.user_id = $1 limit 1`,
        [userId],
      );
      return shared.rowCount === 1;
    },
    async nextDay(userId) {
      const row = await pool.query<{ days_ahead: number }>(
        "update users set days_ahead = days_ahead + 1 where id = $1 returning days_ahead",
        [userId],
      );
      return row.rows[0]?.days_ahead ?? null;
    },
    startOver(userId, realToday) {
      return inTransaction(pool, async (db) => {
        // The job's lock: a run for you saves before this or, finding days_ahead moved, makes nothing.
        await db.query("select pg_advisory_xact_lock(hashtext('keep:' || $1))", [userId]);
        const you = await db.query("select 1 from users where id = $1", [userId]);
        if (you.rowCount !== 1) return false;
        // Friends first, then rows: the order a friend's restore locks them. An emptied bubble goes with its last row.
        // The staging samples move a friend's added day 400 days back and give them a catch-up; with the catch-up
        // cleared, the clock would start at that made-up day, so it goes back to when you really added them: their
        // first pips row, made in the same statement as the friend.
        await db.query(
          `update friends f set last_caught_up_on = null, rhythm_due_on = null, next_rhythm_days = null,
             break_until = case when break_started_on > $2::date then null else break_until end,
             break_started_on = case when break_started_on > $2::date then null else break_started_on end,
             created_at = coalesce((select min(p.at) from pip_changes p
                                    where p.user_id = $1 and p.friend_id = f.id and p.reason = 'new_friend'), f.created_at)
           where user_id = $1`,
          [userId, realToday],
        );
        await db.query("delete from bubble_changes where user_id = $1", [userId]);
        // Your rows' stars go with them, as their stars_earned does; the ledger's rows of bubbles wiped before stay,
        // as stars_from_wiped does.
        await db.query(
          `delete from star_events e using bubble_members p
           where e.user_id = $1 and p.user_id = e.user_id and p.bubble_id = e.bubble_id
             and p.friend_id is not distinct from e.friend_id`,
          [userId],
        );
        await db.query("delete from bubble_members where user_id = $1", [userId]);
        await db.query("update users set nudges_made_for = null, days_ahead = 0 where id = $1", [userId]);
        return true;
      });
    },
  };
}
