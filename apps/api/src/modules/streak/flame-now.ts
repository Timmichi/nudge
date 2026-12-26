// The flame as it stands today, for the header of Today (specs/008-stars-streak "The API", GET /today).
import { daysLateFrom, lateFrom } from "../../rules/late.js";
import type { Db } from "../promises/read.js";
import { countStreak, type CountedFriend } from "./count.js";

export interface LateFriend {
  friendId: string;
  daysLate: number;
}

export interface FlameNow {
  days: number;
  // none before your first catch-up.
  flame: "going" | "paused" | "out" | "none";
  // The day it went out, while it's out.
  outOn: string | null;
  // Who is late, longest first.
  late: LateFriend[];
}

const FLAME = { grew: "going", paused: "paused", out: "out" } as const;

// Who was late on `day`, longest first.
export const lateOn = (friends: CountedFriend[], day: string): LateFriend[] =>
  friends
    .flatMap(({ friendId, misses }) => {
      const from = lateFrom(misses, day);
      return from === null ? [] : [{ friendId, daysLate: daysLateFrom(from, day) }];
    })
    .sort((a, b) => b.daysLate - a.daysLate);

// The first day out after the last one that wasn't.
async function outSince(db: Db, userId: string): Promise<string | null> {
  const rows = await db.query<{ day: string | null }>(
    `select min(day)::text as day from streak_days
     where user_id = $1 and day > coalesce((select max(day) from streak_days where user_id = $1 and change <> 'out'), '-infinity')`,
    [userId],
  );
  return rows.rows[0]?.day ?? null;
}

// Counts first, so it's true whether or not the hourly job has run. The caller's transaction holds your 'keep:' lock.
export async function flameNow(db: Db, userId: string, today: string): Promise<FlameNow> {
  const counted = await countStreak(db, userId, today);
  const late = lateOn(counted.friends, today);
  if (counted.today === null) return { days: 0, flame: "none", outOn: null, late };
  const flame = FLAME[counted.today.change];
  return { days: counted.today.count, flame, outOn: flame === "out" ? await outSince(db, userId) : null, late };
}
