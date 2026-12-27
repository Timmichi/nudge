// Counting the flame (specs/008-stars-streak "The streak" and "Tables"): it reads what happened, works out the missed
// days and the flame's days by the rules (rules/late.ts, rules/flame.ts), and writes what differs to misses and
// streak_days. Counting twice changes nothing, so the hourly job and every read of the flame both call it, and an
// earlier day logged late, or an Undo, needs nothing of its own. The caller's transaction holds your 'keep:' lock.
import { flameDays, type FlameDay, type FlameFriend, type OutCause } from "../../rules/flame.js";
import { ANSWER_DAYS, lateDays, type FriendHistory } from "../../rules/late.js";
import { addDays } from "../../rules/today.js";
import type { Db } from "../promises/read.js";
import { readHistory } from "./history.js";

export type CountedFriend = FriendHistory & FlameFriend;

export interface Counted {
  friends: CountedFriend[];
  // The flame today, or null before your first catch-up.
  today: FlameDay | null;
}

interface StreakRow {
  day: string;
  change: FlameDay["change"];
  count: number;
  friend_id: string | null;
  why: OutCause["why"] | null;
}

function flameDayOf({ day, change, count, friend_id, why }: StreakRow): FlameDay {
  // A wiped friend's id is gone; the day stays out all the same.
  if (change === "out") return { day, change, count, cause: { friendId: friend_id ?? "", why: why ?? "removed" } };
  return { day, change, count, cause: null };
}

// The last day that can't change any more: the newest from before the last 6 days, or from before a friend was wiped
// (friends.ts wipeFriend), as nothing left can work those out again.
async function lastFixedDay(db: Db, userId: string, oldest: string): Promise<FlameDay | null> {
  const rows = await db.query<StreakRow>(
    `select day::text as day, change, count, friend_id, why from streak_days
     where user_id = $1 and (day < $2 or fixed) order by day desc limit 1`,
    [userId, oldest],
  );
  const row = rows.rows[0];
  return row === undefined ? null : flameDayOf(row);
}

async function writeMisses(db: Db, userId: string, friends: CountedFriend[], from: string): Promise<void> {
  const misses = friends.flatMap(({ friendId, misses }) =>
    misses.map(({ day, reason, bubbleId, ended }) => ({ friendId, day, reason, bubbleId, endedOn: ended?.on ?? null, endedBy: ended?.by ?? null })),
  );
  // Older ones that ended stay as they were written.
  const written = JSON.stringify(misses.filter((m) => m.day >= from || m.endedOn === null || m.endedOn >= from));
  await db.query(
    `delete from misses m where m.user_id = $1 and (m.day >= $2 or m.ended_on is null)
       and not exists (select 1 from jsonb_to_recordset($3::jsonb) as r("friendId" uuid, "day" date)
                       where r."friendId" = m.friend_id and r."day" = m.day)`,
    [userId, from, written],
  );
  await db.query(
    `insert into misses (user_id, friend_id, day, reason, bubble_id, ended_on, ended_by)
     select $1, r."friendId", r."day", r."reason", r."bubbleId", r."endedOn", r."endedBy"
     from jsonb_to_recordset($2::jsonb)
       as r("friendId" uuid, "day" date, "reason" text, "bubbleId" uuid, "endedOn" date, "endedBy" text)
     on conflict (user_id, friend_id, day) do update
       set reason = excluded.reason, bubble_id = excluded.bubble_id, ended_on = excluded.ended_on, ended_by = excluded.ended_by
       where (misses.reason, misses.bubble_id, misses.ended_on, misses.ended_by)
         is distinct from (excluded.reason, excluded.bubble_id, excluded.ended_on, excluded.ended_by)`,
    [userId, written],
  );
}

async function writeDays(db: Db, userId: string, days: FlameDay[], from: string): Promise<void> {
  const written = JSON.stringify(
    days.map(({ day, change, count, cause }) => ({ day, change, count, friendId: cause?.friendId ?? null, why: cause?.why ?? null })),
  );
  await db.query(
    `delete from streak_days s where s.user_id = $1 and s.day >= $2
       and not exists (select 1 from jsonb_to_recordset($3::jsonb) as r("day" date) where r."day" = s.day)`,
    [userId, from, written],
  );
  await db.query(
    `insert into streak_days (user_id, day, change, count, friend_id, why)
     select $1, r."day", r."change", r."count", nullif(r."friendId", '')::uuid, r."why"
     from jsonb_to_recordset($2::jsonb) as r("day" date, "change" text, "count" int, "friendId" text, "why" text)
     on conflict (user_id, day) do update
       set change = excluded.change, count = excluded.count, friend_id = excluded.friend_id, why = excluded.why
       where (streak_days.change, streak_days.count, streak_days.friend_id, streak_days.why)
         is distinct from (excluded.change, excluded.count, excluded.friend_id, excluded.why)`,
    [userId, written],
  );
}

// Your friends with their missed days, read and not written: for a look that changes nothing, like the chat's.
export async function countFriends(db: Db, userId: string, today: string): Promise<CountedFriend[]> {
  const history = await readHistory(db, userId);
  return history.map((friend) => ({ ...friend, ...lateDays(friend, today) }));
}

export const lastCountedOf = (friend: CountedFriend): string | null => [...friend.catchUps, ...friend.cancelledOn].sort().at(-1) ?? null;

export async function countStreak(db: Db, userId: string, today: string): Promise<Counted> {
  const friends = await countFriends(db, userId, today);
  const before = await lastFixedDay(db, userId, addDays(today, -ANSWER_DAYS));
  // Nothing fixed yet: from the start, the day the first friend was added.
  const firstDay = [today, ...friends.flatMap((f) => [f.addedOn, ...f.catchUps])].sort()[0] ?? today;
  const from = before === null ? firstDay : addDays(before.day, 1);
  const days = flameDays(friends, from, today, before);
  await writeMisses(db, userId, friends, before === null ? firstDay : addDays(today, -ANSWER_DAYS));
  await writeDays(db, userId, days, from);
  return { friends, today: days.at(-1) ?? before };
}
