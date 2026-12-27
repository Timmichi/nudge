// Counting the flame (specs/008-stars-streak "The streak" and "Tables"): it reads what happened, works out the missed
// days and the flame's days by the rules (rules/late.ts, rules/flame.ts), and writes what differs to misses and
// streak_days. Counting twice changes nothing, so the hourly job and every read of the flame both call it, and an
// earlier day logged late, or an Undo, needs nothing of its own. The caller's transaction holds your 'keep:' lock.
import { flameDays, type FlameBefore, type FlameDay, type FlameFriend, type OutCause } from "../../rules/flame.js";
import { ANSWER_DAYS, lateDays, type FriendHistory } from "../../rules/late.js";
import { addDays } from "../../rules/today.js";
import type { Db } from "../promises/read.js";
import { readHistory } from "./history.js";

export type CountedFriend = FriendHistory & FlameFriend;

export interface Counted {
  friends: CountedFriend[];
  // The flame today, or null before your first catch-up.
  today: FlameDay | null;
  // The last day it was saved.
  lastSave: string | null;
}

interface StreakRow {
  day: string;
  change: FlameDay["change"];
  count: number;
  friend_id: string | null;
  why: OutCause["why"] | null;
  saved: boolean;
}

function flameDayOf({ day, change, count, friend_id, why, saved }: StreakRow): FlameDay {
  // A wiped friend's id is gone; the day stays out all the same.
  if (change === "out") return { day, change, count, cause: { friendId: friend_id ?? "", why: why ?? "removed" } };
  // Only on a paused day: a server from before the save may have counted the day again and left this as it was.
  if (saved && change === "paused") return { day, change, count, cause: null, save: "used" };
  return { day, change, count, cause: null };
}

// The last day that can't change any more: the newest from before the last 6 days, or from before a friend was wiped
// (friends.ts wipeFriend), as nothing left can work those out again. With the last save up to it.
async function fixedBefore(db: Db, userId: string, oldest: string): Promise<FlameBefore> {
  const rows = await db.query<StreakRow & { last_save: string | null }>(
    `select day::text as day, change, count, friend_id, why, saved,
       (select max(s.day)::text from streak_days s where s.user_id = $1 and s.saved and s.change = 'paused' and s.day <= d.day) as last_save
     from streak_days d
     where user_id = $1 and (day < $2 or fixed) order by day desc limit 1`,
    [userId, oldest],
  );
  const row = rows.rows[0];
  return row === undefined ? { day: null, lastSave: null } : { day: flameDayOf(row), lastSave: row.last_save };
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

const savedOn = (day: FlameDay): boolean => day.change === "paused" && day.save === "used";

async function writeDays(db: Db, userId: string, days: FlameDay[], from: string): Promise<void> {
  const written = JSON.stringify(
    days.map((d) => ({
      day: d.day,
      change: d.change,
      count: d.count,
      friendId: d.cause?.friendId ?? null,
      why: d.cause?.why ?? null,
      saved: savedOn(d),
    })),
  );
  await db.query(
    `delete from streak_days s where s.user_id = $1 and s.day >= $2
       and not exists (select 1 from jsonb_to_recordset($3::jsonb) as r("day" date) where r."day" = s.day)`,
    [userId, from, written],
  );
  await db.query(
    `insert into streak_days (user_id, day, change, count, friend_id, why, saved)
     select $1, r."day", r."change", r."count", nullif(r."friendId", '')::uuid, r."why", r."saved"
     from jsonb_to_recordset($2::jsonb) as r("day" date, "change" text, "count" int, "friendId" text, "why" text, "saved" boolean)
     on conflict (user_id, day) do update
       set change = excluded.change, count = excluded.count, friend_id = excluded.friend_id, why = excluded.why, saved = excluded.saved
       where (streak_days.change, streak_days.count, streak_days.friend_id, streak_days.why, streak_days.saved)
         is distinct from (excluded.change, excluded.count, excluded.friend_id, excluded.why, excluded.saved)`,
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
  const before = await fixedBefore(db, userId, addDays(today, -ANSWER_DAYS));
  // Nothing fixed yet: from the start, the day the first friend was added.
  const firstDay = [today, ...friends.flatMap((f) => [f.addedOn, ...f.catchUps])].sort()[0] ?? today;
  const from = before.day === null ? firstDay : addDays(before.day.day, 1);
  const days = flameDays(friends, from, today, before);
  await writeMisses(db, userId, friends, before.day === null ? firstDay : addDays(today, -ANSWER_DAYS));
  await writeDays(db, userId, days, from);
  const lastSave = days.filter(savedOn).at(-1)?.day ?? before.lastSave;
  return { friends, today: days.at(-1) ?? before.day, lastSave };
}
