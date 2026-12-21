import type pg from "pg";
import { daySql } from "../../rules/day.js";
import { KEPT_DAYS } from "../../rules/recently-deleted.js";
import { wipeFriend } from "../friends/friends.js";
import { lockWithFriends } from "./change.js";
import { inTransaction } from "../../db.js";

// SQL: `deletedAt` (a promise's or a friend's deleted_at), owned by user `u`, is 31 or more of u's Nudge days before
// the moment $1.
const due = (deletedAt: string): string => `${deletedAt} is not null
  and ${daySql(deletedAt, "u.time_zone")} + ${String(KEPT_DAYS + 1)} <= ${daySql("$1::timestamptz", "u.time_zone")}`;
// SQL: the owners whose time zone Postgres knows.
const known = "known as materialized (select id, time_zone from users where time_zone in (select name from pg_timezone_names))";
const unknownZone = "u.time_zone not in (select name from pg_timezone_names)";

// The wipe job (spec: "wiped ... by a pg-boss job 30 days on"; it runs hourly): deletes for good every promise and
// every friend deleted 31 or more local days before `now`, so one deleted on Dec 10 can be restored until Jan 9 and is
// gone on Jan 10, in each person's own time zone. Each goes in its own transaction, locked as every change locks it
// (a promise: its friends, then it; a friend: them, then their bubbles), and only if it's still due then, so a restore
// or "Delete now" at the same moment wins cleanly. What their rows earned is added to stars_from_wiped first (kept for
// a rollback to F7 task 1; the star ledger keeps their rows). Those of people whose time zone Postgres doesn't know are
// skipped (counted, for the log) rather than failing everyone's wipe.
export async function wipeRecentlyDeleted(
  pool: pg.Pool,
  now: Date,
): Promise<{ promises: number; friends: number; reminders: number; notes: number; skipped: number }> {
  const promises = await pool.query<{ user_id: string; bubble_id: string }>(
    `with ${known}
     select distinct p.user_id, b.id as bubble_id
     from bubbles b join bubble_members p on p.bubble_id = b.id join known u on u.id = p.user_id where ${due("b.deleted_at")}`,
    [now],
  );
  const friends = await pool.query<{ user_id: string; friend_id: string }>(
    `with ${known}
     select f.user_id, f.id as friend_id from friends f join known u on u.id = f.user_id where ${due("f.deleted_at")}`,
    [now],
  );
  const skipped = await pool.query<{ n: number }>(
    `select ((select count(distinct b.id) from bubbles b join bubble_members p on p.bubble_id = b.id
               join users u on u.id = p.user_id where b.deleted_at is not null and ${unknownZone})
          + (select count(*) from friends f join users u on u.id = f.user_id
               where f.deleted_at is not null and ${unknownZone}))::int as n`,
  );
  let wipedPromises = 0;
  for (const { user_id: userId, bubble_id: bubbleId } of promises.rows) {
    wipedPromises += await inTransaction(pool, async (db) => {
      await lockWithFriends(db, userId, bubbleId);
      const still = await db.query(`select 1 from bubbles b join users u on u.id = $2 where b.id = $3 and ${due("b.deleted_at")}`, [
        now,
        userId,
        bubbleId,
      ]);
      if (still.rowCount === 0) return 0;
      await db.query(
        `update users set stars_from_wiped = stars_from_wiped
           + (select coalesce(sum(stars_earned), 0) from bubble_members where bubble_id = $2 and user_id = $1)
         where id = $1`,
        [userId, bubbleId],
      );
      await db.query("delete from bubbles where id = $1", [bubbleId]);
      return 1;
    });
  }
  let wipedFriends = 0;
  for (const { user_id: userId, friend_id: friendId } of friends.rows) {
    wipedFriends += await inTransaction(pool, async (db) => {
      // Locked as it's checked (after wipeFriend's lock for your actions, taken in the same order), so a restore at
      // the same moment either comes first (and they stay) or waits.
      await db.query("select pg_advisory_xact_lock(hashtext('keep:' || $1))", [userId]);
      const still = await db.query(
        `select 1 from friends f join users u on u.id = f.user_id where f.id = $2 and ${due("f.deleted_at")} for update of f`,
        [now, friendId],
      );
      if (still.rowCount === 0) return 0;
      return (await wipeFriend(db, userId, friendId)) ? 1 : 0;
    });
  }
  // Reminders (F11): nothing hangs off one but its pings, which go with it.
  const reminders = await pool.query(
    `with ${known} delete from reminders r using known u where r.user_id = u.id and ${due("r.deleted_at")}`,
    [now],
  );
  // Notes (specs/015-notes, item 9): their lines, tags and dates go with them.
  const notes = await pool.query(`with ${known} delete from notes n using known u where n.user_id = u.id and ${due("n.deleted_at")}`, [now]);
  return {
    promises: wipedPromises,
    friends: wipedFriends,
    reminders: reminders.rowCount ?? 0,
    notes: notes.rowCount ?? 0,
    skipped: skipped.rows[0]?.n ?? 0,
  };
}
