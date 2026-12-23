// The streak and stars sheets, and what the app has shown (specs/008-stars-streak "The API": GET /stars, GET /streak,
// POST /streak/seen). Each read settles what's due first, as Today does.
import type pg from "pg";
import { inTransaction } from "../../db.js";
import { todayFor } from "../../rules/day.js";
import type { Db } from "../promises/read.js";
import { countsAsKinds, starsFor, WEEK_LIMIT, type CountsAs } from "../../rules/stars.js";
import { nextMilestone, wentUp } from "../../rules/streak.js";
import { finishedSeen } from "./finished.js";
import { starsOf, streakNow, type Summary } from "./summary.js";
import { firstUnsettled, lock, type Person } from "./store.js";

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
  // After an answer (spec "Before 3 AM"): the streak counting today when today counts after the answer, else null.
  // Not only on the answer that cleared it: a resend (same actionId) must answer the same, and wentUp ends once the
  // app has shown it (POST /streak/seen), so a later answer that day carries the number without the moment. Never
  // settles: answering a bubble only answers it.
  cleared(person: Person, now: Date): Promise<{ days: number; wentUp: Summary["streak"]["wentUp"] } | null>;
  // The app showed the finishing moment for `day` (GET /today's finished).
  finishedSeen(person: Person, day: string, now: Date): Promise<void>;
}

// The streak with today, if today counts: null while an earlier day isn't settled (waiting, or nothing has settled it
// since 3 AM), as the streak isn't known here; GET /today settles and has it. Null too once today itself has settled
// (an answer at 2:59 AM read after 3 AM), so it's never counted twice.
async function countingToday(db: Db, person: Person, now: Date) {
  const today = todayFor(person, now).date;
  if ((await firstUnsettled(db, person, today)) !== today) return null;
  const { todayCounts, streak } = await streakNow(db, person, now, false);
  return todayCounts ? streak : null;
}

export function streakReads(pool: pg.Pool): StreakReads {
  return {
    stars: (person, now) =>
      inTransaction(pool, async (db) => {
        await lock(db, person.id);
        const { today } = await streakNow(db, person, now);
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
        const streak = await countingToday(db, person, now);
        if (streak === null) return null;
        const seen = await db.query<{ streak_seen: number }>("select streak_seen from users where id = $1", [person.id]);
        const row = seen.rows[0];
        if (row === undefined) throw new Error("the account answering has no row");
        return { days: streak.days, wentUp: wentUp(row.streak_seen, streak.days) };
      }),
    async finishedSeen(person, day, now) {
      await finishedSeen(pool, person.id, day, now);
    },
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
