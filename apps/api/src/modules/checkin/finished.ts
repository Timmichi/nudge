// Finishing the check-in (specs/008-stars-streak "Finishing the check-in"; Tim OK'd 2026-12-20): what the days settled
// since the app last showed the moment did, read on Today. Back after several days away, one moment for the newest day,
// with the streak and each friend's pips summed over all of them.
import { dayEndsAt } from "../../rules/checkin.js";
import { streakOf, type Settled } from "../../rules/streak.js";
import { addDays } from "../../rules/today.js";
import type { Db } from "../promises/read.js";

export interface Finished {
  day: string;
  // Showed up or quiet; false when it counts as missed.
  cleared: boolean;
  streak: { from: number; to: number };
  // Each friend whose pips changed on those days, net: up first, none when it comes to nothing.
  pips: { friendId: string; from: number; to: number }[];
}

// streakNow: the streak as the header shows it (today included once it counts), so the chip and the flame agree.
export async function finishedOf(
  db: Db,
  you: { id: string; timeZone: string },
  settled: Settled[],
  streakNow: number,
): Promise<Finished | null> {
  const unseen = await db.query<{ day: string; result: Settled["result"] }>(
    "select day::text as day, result from settled_days where user_id = $1 and finish_seen_at is null order by day",
    [you.id],
  );
  const first = unseen.rows[0];
  const newest = unseen.rows.at(-1);
  if (first === undefined || newest === undefined) return null;
  // Every change since the first of them: a day between them with nothing to finish still moved the streak and pips.
  const since = dayEndsAt(you.timeZone, addDays(first.day, -1));
  // Summed, not first and last, so changes at the same moment (a loss and its make-up) can come in any order.
  const changes = await db.query<{ friend_id: string; pips: number; moved: number; after: number }>(
    `select c.friend_id, f.pips,
       coalesce(sum(c.to_pips - c.from_pips) filter (where c.at < $3), 0)::int as moved,
       coalesce(sum(c.to_pips - c.from_pips) filter (where c.at >= $3), 0)::int as after
     from pip_changes c join friends f on f.id = c.friend_id and f.deleted_at is null
     where c.user_id = $1 and c.from_pips is not null and c.at >= $2
     group by c.friend_id, f.pips order by min(c.at), c.friend_id`,
    [you.id, since, dayEndsAt(you.timeZone, newest.day)],
  );
  const moved = changes.rows
    .filter((c) => c.moved !== 0)
    .map((c) => ({ friendId: c.friend_id, from: c.pips - c.after - c.moved, to: c.pips - c.after }));
  return {
    day: newest.day,
    cleared: newest.result !== "missed",
    streak: { from: streakOf(settled.filter((s) => s.day < first.day)).days, to: streakNow },
    pips: [...moved.filter((p) => p.to > p.from), ...moved.filter((p) => p.to < p.from)],
  };
}

// The app showed the moment for `day`: it and every earlier day's are shown, so a late call never hides a newer one.
export async function finishedSeen(db: Db, userId: string, day: string, at: Date): Promise<void> {
  await db.query("update settled_days set finish_seen_at = $3 where user_id = $1 and day <= $2::date and finish_seen_at is null", [
    userId,
    day,
    at,
  ]);
}
