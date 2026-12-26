// Next day and Start over (specs/006-nudges "The rules": pretend days only move forward), for staging and the Mac.
// Every query is by your own account id.
import type pg from "pg";
import { inTransaction } from "../../db.js";
import { DAY_ENDS_AT, todayFor } from "../../rules/day.js";
import type { makeDates } from "../regulars/dates.js";

export interface PretendDays {
  // Whether you share a bubble with another account: Next day and Start over are refused then, so pretend days never
  // reach theirs and Start over never deletes your part of their bubble.
  sharesBubbles(userId: string): Promise<boolean>;
  // One more pretend day, with your repeating reminders made up to 7 days after it: your new days_ahead, or null with no
  // account.
  nextDay(userId: string, now: Date): Promise<number | null>;
  // Clears your test data: your bubbles, their changes and their stars; each friend's last catch-up, "more often" due
  // day and waiting "less often" rhythm (a "Sam cancelled" day goes with its bubble); a break started after
  // `realToday` (on a pretend day); nudges_made_for, and days_ahead back to 0; settled days, check-in clocks, pips
  // back to each friend's first and the streak (F7). Every friend's clock starts again on `realToday`, as if you added
  // them then. Friends, rhythms, birthdays and other breaks stay as they stand. False with no account.
  startOver(userId: string, realToday: string): Promise<boolean>;
}

// `goOn` makes a repeat's dates, as for a friend you restore (friends.ts).
export function pretendDays(pool: pg.Pool, goOn: typeof makeDates): PretendDays {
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
    nextDay(userId, now) {
      return inTransaction(pool, async (db) => {
        await db.query("select pg_advisory_xact_lock(hashtext('keep:' || $1))", [userId]);
        const row = await db.query<{ timeZone: string; daysAhead: number }>(
          `update users set days_ahead = days_ahead + 1 where id = $1 returning time_zone as "timeZone", days_ahead as "daysAhead"`,
          [userId],
        );
        const you = row.rows[0];
        if (you === undefined) return null;
        await goOn(db, { id: userId, timeZone: you.timeZone }, todayFor(you, now).date, now);
        return you.daysAhead;
      });
    },
    startOver(userId, realToday) {
      return inTransaction(pool, async (db) => {
        // The job's lock: a run for you saves before this or, finding days_ahead moved, makes nothing.
        await db.query("select pg_advisory_xact_lock(hashtext('keep:' || $1))", [userId]);
        const you = await db.query("select 1 from users where id = $1", [userId]);
        if (you.rowCount !== 1) return false;
        // Friends first, then rows: the order a friend's restore locks them. An emptied bubble goes with its last row.
        // Every friend's clock starts again today, as if you added them today: their added day becomes today, from
        // the moment it began (3 AM, before you could press this, so a friend you add next still comes after them), a
        // millisecond apart in the order you added them, so they keep that order (the job's, and the samples' first
        // three). The real added day isn't shown anywhere, and counting from it would leave a friend more overdue
        // after every Start over.
        await db.query(
          `update friends f set last_caught_up_on = null, rhythm_due_on = null, next_rhythm_days = null,
             break_until = case when f.break_started_on > $2::date then null else f.break_until end,
             break_started_on = case when f.break_started_on > $2::date then null else f.break_started_on end,
             created_at = (($2::date + make_interval(hours => $3)) at time zone u.time_zone) + make_interval(secs => r.n / 1000.0)
           from users u, (select id, row_number() over (order by created_at, id) as n from friends where user_id = $1) r
           where f.user_id = $1 and u.id = $1 and r.id = f.id`,
          [userId, realToday, DAY_ENDS_AT],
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
        // F7's: settled days, check-in clocks, every pip change but the first (each friend back to it), the streak.
        await db.query("delete from settled_days where user_id = $1", [userId]);
        await db.query("delete from check_in_days where user_id = $1", [userId]);
        // The flame's days and the misses, and the rhythm and break changes they're counted from.
        await db.query("delete from streak_days where user_id = $1", [userId]);
        await db.query("delete from misses where user_id = $1", [userId]);
        await db.query("delete from friend_changes where user_id = $1", [userId]);
        await db.query("delete from pip_changes where user_id = $1 and reason <> 'new_friend'", [userId]);
        await db.query(
          `update friends f set pips = coalesce((select c.to_pips from pip_changes c where c.friend_id = f.id
                                                 order by c.at limit 1), f.pips)
           where f.user_id = $1`,
          [userId],
        );
        await db.query(
          `update users set nudges_made_for = null, days_ahead = 0, streak_seen = 0, streak_lost = null,
             full_week_shown_on = null where id = $1`,
          [userId],
        );
        return true;
      });
    },
  };
}
