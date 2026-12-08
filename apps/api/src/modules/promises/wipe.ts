import { KEPT_DAYS } from "./deleted.js";
import type { Db } from "./read.js";

// The wipe job (spec: "wiped ... by a nightly pg-boss job 30 days on"; it runs hourly): deletes for good every promise
// deleted 31 or more local days before `now`, so a promise deleted on Dec 10 can be restored until Jan 9 and is gone on
// Jan 10, in each person's own time zone. A time zone Postgres doesn't know is skipped rather than failing everyone's
// wipe. Answers how many it wiped.
export async function wipeRecentlyDeleted(db: Db, now: Date): Promise<number> {
  const result = await db.query(
    `delete from bubbles b using bubble_members p, users u
     where p.bubble_id = b.id and u.id = p.user_id and b.deleted_at is not null
       and u.time_zone in (select name from pg_timezone_names)
       and (b.deleted_at at time zone u.time_zone)::date + $2::int <= ($1::timestamptz at time zone u.time_zone)::date`,
    [now, KEPT_DAYS + 1],
  );
  return result.rowCount ?? 0;
}
