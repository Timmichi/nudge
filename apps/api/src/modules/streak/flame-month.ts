// The streak sheet: the flame's numbers and a month of its days (specs/008-stars-streak "The API", GET /streak).
import type { FlameDay, OutCause } from "../../rules/flame.js";
import { nextMilestone } from "../../rules/streak.js";
import type { Db } from "../promises/read.js";
import { countStreak } from "./count.js";
import { lateOn, type LateFriend } from "./flame-now.js";

// Going: the days in the TestFlight app's words.
const OLD_RESULT = { grew: "showed_up", paused: "quiet", out: "missed" } as const;

export interface StreakSheet {
  days: number;
  best: number;
  daysShowedUp: number;
  nextMilestone: number;
  month: {
    day: string;
    change: FlameDay["change"];
    late: LateFriend[];
    // Whose lateness put it out, and why; the friend is null once they're gone for good.
    outBy: { friendId: string | null; why: OutCause["why"] } | null;
    result: (typeof OLD_RESULT)[FlameDay["change"]];
    leftOpen: never[];
  }[];
}

// month: YYYY-MM. The caller's transaction holds your 'keep:' lock.
export async function flameMonth(db: Db, userId: string, today: string, month: string): Promise<StreakSheet> {
  const counted = await countStreak(db, userId, today);
  const totals = await db.query<{ best: number; grew: number }>(
    `select coalesce(max(count), 0)::int as best, (count(*) filter (where change = 'grew'))::int as grew
     from streak_days where user_id = $1`,
    [userId],
  );
  const days = await db.query<{ day: string; change: FlameDay["change"]; friendId: string | null; why: OutCause["why"] | null }>(
    `select day::text as day, change, friend_id as "friendId", why from streak_days
     where user_id = $1 and to_char(day, 'YYYY-MM') = $2 order by day`,
    [userId, month],
  );
  const count = counted.today?.count ?? 0;
  return {
    days: count,
    best: totals.rows[0]?.best ?? 0,
    daysShowedUp: totals.rows[0]?.grew ?? 0,
    nextMilestone: nextMilestone(count),
    month: days.rows.map(({ day, change, friendId, why }) => ({
      day,
      change,
      // Nobody was late on a day that grew, whatever a friend restored since says now.
      late: change === "grew" ? [] : lateOn(counted.friends, day),
      outBy: why === null ? null : { friendId, why },
      result: OLD_RESULT[change],
      leftOpen: [],
    })),
  };
}
