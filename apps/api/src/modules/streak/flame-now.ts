// The flame as it stands today, for the header of Today (specs/008-stars-streak "The API", GET /today).
import { saveUsed } from "../../rules/flame.js";
import { daysLateFrom, lateFrom, type Miss } from "../../rules/late.js";
import { nextMonth } from "../../rules/today.js";
import type { Db } from "../promises/read.js";
import { countStreak, type CountedFriend } from "./count.js";

export interface LateFriend {
  friendId: string;
  daysLate: number;
  // What was missed on the day they're late from, and still has to be put right.
  reason: Miss["reason"];
}

export interface FlameNow {
  days: number;
  // none before your first catch-up.
  flame: "going" | "paused" | "out" | "none";
  // The day it went out, while it's out.
  outOn: string | null;
  // The number it got to before it went out, while it's out.
  gotTo: number | null;
  save: {
    // Today's the third day late: catching up with everyone in `late` who is 3 days late keeps the flame.
    open: boolean;
    savedToday: boolean;
    // This month's save is used: the first of next month.
    nextOn: string | null;
  };
  // Who is late, longest first.
  late: LateFriend[];
}

const FLAME = { grew: "going", paused: "paused", out: "out" } as const;

// Who was late on `day`, longest first.
export const lateOn = (friends: CountedFriend[], day: string): LateFriend[] =>
  friends
    .flatMap(({ friendId, misses }) => {
      const from = lateFrom(misses, day);
      const miss = misses.find((m) => m.day === from);
      return miss === undefined ? [] : [{ friendId, daysLate: daysLateFrom(miss.day, day), reason: miss.dueDayOnly === true ? "due_day" : miss.reason }];
    })
    .sort((a, b) => b.daysLate - a.daysLate);

// The first day out after the last one that wasn't, and that one's number.
async function outSince(db: Db, userId: string): Promise<{ outOn: string | null; gotTo: number | null }> {
  const rows = await db.query<{ outOn: string | null; gotTo: number | null }>(
    `with lit as (select day, count from streak_days where user_id = $1 and change <> 'out' order by day desc limit 1)
     select min(day)::text as "outOn", (select count from lit) as "gotTo" from streak_days
     where user_id = $1 and day > coalesce((select day from lit), '-infinity')`,
    [userId],
  );
  return rows.rows[0] ?? { outOn: null, gotTo: null };
}

// Counts first, so it's true whether or not the hourly job has run. The caller's transaction holds your 'keep:' lock.
export async function flameNow(db: Db, userId: string, today: string): Promise<FlameNow> {
  const counted = await countStreak(db, userId, today);
  const late = lateOn(counted.friends, today);
  const { today: flame, lastSave } = counted;
  const saveNow = flame?.change === "paused" ? flame.save : undefined;
  const save = { open: saveNow === "open", savedToday: saveNow === "used", nextOn: saveUsed(lastSave, today) ? nextMonth(today) : null };
  if (flame === null) return { days: 0, flame: "none", outOn: null, gotTo: null, save, late };
  const out = flame.change === "out" ? await outSince(db, userId) : { outOn: null, gotTo: null };
  return { days: flame.count, flame: FLAME[flame.change], ...out, save, late };
}
