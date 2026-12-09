import type pg from "pg";
import { lockWithFriends } from "./change.js";
import { KEPT_DAYS } from "../../rules/recently-deleted.js";
import { inTransaction } from "./store.js";

// SQL: bubble `b`, owned by user `u`, was deleted 31 or more of u's local days before the moment $1.
const due = `b.deleted_at is not null
  and (b.deleted_at at time zone u.time_zone)::date + ${String(KEPT_DAYS + 1)} <= ($1::timestamptz at time zone u.time_zone)::date`;

// The wipe job (spec: "wiped ... by a pg-boss job 30 days on"; it runs hourly): deletes for good every promise deleted
// 31 or more local days before `now`, so a promise deleted on Dec 10 can be restored until Jan 9 and is gone on Jan 10,
// in each person's own time zone. Each promise goes in its own transaction, locked as every change locks it (its
// friends, then it), and only if it's still due then, so a restore or "Delete now" at the same moment wins cleanly.
// What its rows earned is added to stars_from_wiped first. Promises of people whose time zone Postgres doesn't know
// are skipped (counted, for the log) rather than failing everyone's wipe.
export async function wipeRecentlyDeleted(pool: pg.Pool, now: Date): Promise<{ wiped: number; skipped: number }> {
  const found = await pool.query<{ user_id: string; bubble_id: string }>(
    `with known as materialized (select id, time_zone from users where time_zone in (select name from pg_timezone_names))
     select distinct p.user_id, b.id as bubble_id
     from bubbles b join bubble_members p on p.bubble_id = b.id join known u on u.id = p.user_id where ${due}`,
    [now],
  );
  const skipped = await pool.query<{ n: number }>(
    `select count(distinct b.id)::int as n from bubbles b join bubble_members p on p.bubble_id = b.id
     join users u on u.id = p.user_id
     where b.deleted_at is not null and u.time_zone not in (select name from pg_timezone_names)`,
  );
  let wiped = 0;
  for (const { user_id: userId, bubble_id: bubbleId } of found.rows) {
    wiped += await inTransaction(pool, async (db) => {
      await lockWithFriends(db, userId, bubbleId);
      const still = await db.query(`select 1 from bubbles b join users u on u.id = $2 where b.id = $3 and ${due}`, [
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
  return { wiped, skipped: skipped.rows[0]?.n ?? 0 };
}
