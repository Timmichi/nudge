// The streak and stars sheets, and what the app has shown (specs/008-stars-streak "The API": GET /stars, GET /streak,
// POST /streak/seen).
import type pg from "pg";
import { inTransaction } from "../../db.js";
import { todayFor } from "../../rules/day.js";
import { countsAsKinds, starsFor, WEEK_LIMIT, type CountsAs } from "../../rules/stars.js";
import { nextMilestone, wentUp } from "../../rules/streak.js";
import { starsOf, streakNow, type Summary } from "./summary.js";
import { lock, type Person } from "./store.js";
import { countStreak } from "../streak/count.js";

export interface StarsSheet {
  total: number;
  week: number;
  weekLimit: number;
  // What each kind earns for a friend.
  values: Record<CountsAs, number>;
  // Read by app builds from before every promise was for a friend; goes once none is in use.
  yourself: number;
}

export interface StreakSheet {
  days: number;
  best: number;
  daysShowedUp: number;
  nextMilestone: number;
  // The month's settled days, and today once it counts; on a missed day, what was left or broke.
  month: { day: string; result: "showed_up" | "quiet" | "missed"; leftOpen: { title: string; how: "unanswered" | "broken" }[] }[];
}

export interface StreakReads {
  stars(person: Person, now: Date): Promise<StarsSheet>;
  // month: YYYY-MM.
  streak(person: Person, now: Date, month: string): Promise<StreakSheet>;
  // The app has shown `days`, and the lost sheet for the loss on `lostOn` if any: ends wentUp, and clears the loss
  // only when its day matches, so a late acknowledgement never clears a newer one.
  seen(person: Person, days: number, lostOn: string | null): Promise<void>;
  // After an answer: the flame when today counts, else null. A resend (same actionId) answers the same; wentUp ends once
  // the app has shown the number (POST /streak/seen).
  cleared(person: Person, now: Date): Promise<{ days: number; wentUp: Summary["streak"]["wentUp"] } | null>;
}

export function streakReads(pool: pg.Pool): StreakReads {
  return {
    stars: (person, now) =>
      inTransaction(pool, async (db) => {
        await lock(db, person.id);
        const today = todayFor(person, now).date;
        const { total, week } = await starsOf(db, person.id, today);
        const values = Object.fromEntries(countsAsKinds.map((k) => [k, starsFor(k)])) as Record<CountsAs, number>;
        return { total, week, weekLimit: WEEK_LIMIT, values, yourself: 10 };
      }),
    streak: (person, now, month) =>
      inTransaction(pool, async (db) => {
        await lock(db, person.id);
        const { streak, today, todayCounts } = await streakNow(db, person, now);
        const days = await db.query<StreakSheet["month"][number]>(
          `select day::text as day, result, left_open as "leftOpen" from settled_days
           where user_id = $1 and to_char(day, 'YYYY-MM') = $2 order by day`,
          [person.id, month],
        );
        // Today isn't settled, but once it counts the streak and days showed up include it, so the month draws its
        // flame too: the numbers and the flames agree (provisional, as the streak is: an Undo takes both back).
        const counted = todayCounts && today.slice(0, 7) === month ? [{ day: today, result: "showed_up" as const, leftOpen: [] }] : [];
        return {
          days: streak.days,
          best: streak.best,
          daysShowedUp: streak.daysShowedUp,
          nextMilestone: nextMilestone(streak.days),
          month: [...days.rows, ...counted],
        };
      }),
    cleared: (person, now) =>
      inTransaction(pool, async (db) => {
        await lock(db, person.id);
        const { today } = await countStreak(db, person.id, todayFor(person, now).date);
        if (today?.change !== "grew") return null;
        const seen = await db.query<{ streak_seen: number }>("select streak_seen from users where id = $1", [person.id]);
        const row = seen.rows[0];
        if (row === undefined) throw new Error("the account answering has no row");
        return { days: today.count, wentUp: wentUp(row.streak_seen, today.count) };
      }),
    async seen(person, days, lostOn) {
      await pool.query(
        `update users set streak_seen = $2,
           streak_lost = case when streak_lost->>'on' = $3::text then null else streak_lost end
         where id = $1`,
        [person.id, days, lostOn],
      );
    },
  };
}
