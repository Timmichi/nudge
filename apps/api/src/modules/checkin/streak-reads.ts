// The streak and stars sheets, and what the app has shown (specs/008-stars-streak "The API": GET /stars, GET /streak,
// POST /streak/seen). Each read settles what's due first, as Today does.
import type pg from "pg";
import { inTransaction } from "../../db.js";
import { countsAsKinds, starsFor, STARS_FOR_YOURSELF, WEEK_LIMIT, type CountsAs } from "../../rules/stars.js";
import { nextMilestone } from "../../rules/streak.js";
import { starsOf, streakNow } from "./summary.js";
import { lock, type Person } from "./store.js";

export interface StarsSheet {
  total: number;
  week: number;
  weekLimit: number;
  // What each kind earns for a friend, and a promise to yourself whatever its kind.
  values: Record<CountsAs, number>;
  yourself: number;
}

export interface StreakSheet {
  days: number;
  best: number;
  daysShowedUp: number;
  nextMilestone: number;
  // The month's settled days; on a missed day, what was left or broke ("'Bring Noah some soup' wasn't answered").
  month: { day: string; result: "showed_up" | "quiet" | "missed"; leftOpen: { title: string; how: "unanswered" | "broken" }[] }[];
}

export interface StreakReads {
  stars(person: Person, now: Date): Promise<StarsSheet>;
  // month: YYYY-MM.
  streak(person: Person, now: Date, month: string): Promise<StreakSheet>;
  // The app has shown `days`, and the lost sheet for the loss on `lostOn` if any: ends wentUp, and clears the loss
  // only when its day matches, so a late acknowledgement never clears a newer one.
  seen(person: Person, days: number, lostOn: string | null): Promise<void>;
}

export function streakReads(pool: pg.Pool): StreakReads {
  return {
    stars: (person, now) =>
      inTransaction(pool, async (db) => {
        await lock(db, person.id);
        const { today } = await streakNow(db, person, now);
        const { total, week } = await starsOf(db, person.id, today);
        const values = Object.fromEntries(countsAsKinds.map((k) => [k, starsFor(k)])) as Record<CountsAs, number>;
        return { total, week, weekLimit: WEEK_LIMIT, values, yourself: STARS_FOR_YOURSELF };
      }),
    streak: (person, now, month) =>
      inTransaction(pool, async (db) => {
        await lock(db, person.id);
        const { streak } = await streakNow(db, person, now);
        const days = await db.query<StreakSheet["month"][number]>(
          `select day::text as day, result, left_open as "leftOpen" from settled_days
           where user_id = $1 and to_char(day, 'YYYY-MM') = $2 order by day`,
          [person.id, month],
        );
        return { days: streak.days, best: streak.best, daysShowedUp: streak.daysShowedUp, nextMilestone: nextMilestone(streak.days), month: days.rows };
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
