// Finishing the check-in (specs/008-stars-streak "Finishing the check-in"; Tim OK'd 2026-12-20): what the days settled
// since the app last showed the moment did, read on Today. Back after several days away, one moment for the newest day,
// with the streak and each friend's pips summed over all of them.
import { daySql } from "../../rules/day.js";
import { streakOf, type Settled } from "../../rules/streak.js";
import type { Db } from "../promises/read.js";

export interface Finished {
  day: string;
  // Showed up or quiet; false when it counts as missed.
  cleared: boolean;
  streak: { from: number; to: number };
  // Each friend whose pips changed on those days, net: up first, none when it comes to nothing.
  pips: { friendId: string; from: number; to: number }[];
}

export async function finishedOf(db: Db, you: { id: string; timeZone: string }, settled: Settled[]): Promise<Finished | null> {
  const unseen = await db.query<{ day: string; result: Settled["result"] }>(
    `select c.day::text as day, s.result from check_in_days c
       join settled_days s on s.user_id = c.user_id and s.day = c.day
     where c.user_id = $1 and c.finish_seen_at is null order by c.day`,
    [you.id],
  );
  const newest = unseen.rows.at(-1);
  if (newest === undefined) return null;
  const days = unseen.rows.map((r) => r.day);
  const before = settled.filter((s) => !days.includes(s.day));
  // In the order they happened, so a friend's first change gives where they started and the last where they ended.
  const changes = await db.query<{ friend_id: string; from_pips: number | null; to_pips: number }>(
    `select friend_id, from_pips, to_pips from pip_changes
     where user_id = $1 and ${daySql("at", "$2")} = any($3::date[]) order by at, created_at`,
    [you.id, you.timeZone, days],
  );
  const net = new Map<string, { friendId: string; from: number; to: number }>();
  for (const c of changes.rows) {
    // A new friend's first pips are where they start, not a change.
    if (c.from_pips === null) continue;
    const seen = net.get(c.friend_id);
    net.set(c.friend_id, { friendId: c.friend_id, from: seen?.from ?? c.from_pips, to: c.to_pips });
  }
  const moved = [...net.values()].filter((p) => p.to !== p.from);
  return {
    day: newest.day,
    cleared: newest.result !== "missed",
    streak: { from: streakOf(before).days, to: streakOf(settled).days },
    pips: [...moved.filter((p) => p.to > p.from), ...moved.filter((p) => p.to < p.from)],
  };
}

// The app showed the moment for `day`: it and every earlier settled day's are shown, so a late call never hides a newer
// one.
export async function finishedSeen(db: Db, userId: string, day: string, at: Date): Promise<void> {
  await db.query(
    `update check_in_days c set finish_seen_at = $3
     where c.user_id = $1 and c.day <= $2::date and c.finish_seen_at is null
       and exists (select 1 from settled_days s where s.user_id = c.user_id and s.day = c.day)`,
    [userId, day, at],
  );
}
