// What happened with one friend, for their page (specs/003-friends "Friend history"): read from the rows the app already
// keeps, and nothing written. Every query is by your own id.
import type pg from "pg";
import { readOnly } from "../../db.js";
import { todayFor } from "../../rules/day.js";
import { friendHistory, historyPage, type HistoryPage, type HistoryRow } from "../../rules/friend-history.js";
import type { Person } from "../checkin/store.js";
import { countFriends } from "./count.js";

export interface HistoryReads {
  // One page, newest first, going on from `after` (rules/friend-history.ts historyPage). The caller checks the friend is
  // yours.
  friendHistory(person: Person, friend: { id: string; shortName: string }, now: Date, after: string | null): Promise<HistoryPage>;
}

// `at`: when it was marked done, or when it was made.
const ROWS = `
  select b.id, b.kind, b.text, b.counts_as as "countsAs", b.day::text as day, m.state, m.done_on::text as "doneOn",
    (select coalesce(sum(e.amount), 0)::int from star_events e
     where e.user_id = m.user_id and e.bubble_id = m.bubble_id and e.friend_id = m.friend_id) as stars,
    floor(extract(epoch from coalesce((select max(c.created_at) from bubble_changes c
      where c.bubble_id = b.id and c.kind = 'done' and c.undone_at is null), b.created_at)) * 1000)::float8 as at
  from bubble_members m join bubbles b on b.id = m.bubble_id
  where m.user_id = $1 and m.friend_id = $2 and b.deleted_at is null`;

export const historyReads = (pool: pg.Pool): HistoryReads => ({
  friendHistory: (person, { id, shortName }, now, after) =>
    readOnly(pool, async (db) => {
      const today = todayFor(person, now).date;
      const counted = (await countFriends(db, person.id, today)).find((f) => f.friendId === id.toLowerCase());
      if (counted === undefined) return { items: [], next: null };
      const rows = await db.query<HistoryRow>(ROWS, [person.id, id]);
      const names = await db.query<{ name: string }>("select first_name as name from friends where user_id = $1 and first_name is not null", [person.id]);
      const { promises, misses } = counted;
      const all = friendHistory({ shortName, rows: rows.rows, promises, misses }, names.rows.map((r) => r.name), today);
      return historyPage(all, after);
    }),
});
