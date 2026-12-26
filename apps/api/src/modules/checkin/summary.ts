// What Today shows of the streak, the stars and the check-in (specs/008-stars-streak "The API", GET /today): settles
// the days that have passed first, as the check-in does.
import type pg from "pg";
import { inTransaction } from "../../db.js";
import { todayFor } from "../../rules/day.js";
import { WEEK_LIMIT, weekOf } from "../../rules/stars.js";
import { wentUp, type StreakState } from "../../rules/streak.js";
import { addDays } from "../../rules/today.js";
import type { Db } from "../promises/read.js";
import { flameNow, type FlameNow } from "../streak/flame-now.js";
import { settlePassedDays } from "./passed-days.js";
import { questionsFor, type Question } from "./questions.js";
import { lock, type Person } from "./store.js";

// All your stars, and this week's (Monday to Sunday).
export interface StarTotals {
  total: number;
  week: number;
}

export interface Summary {
  streak: FlameNow & {
    // Going: the flame in the TestFlight app's words, and a ring and a lost sheet it no longer gets.
    state: Exclude<StreakState, "on_hold">;
    monthRing: false;
    lost: null;
    // Since the app last showed the number (POST /streak/seen). Nothing while it's paused or out: a smaller number then
    // is an Undo, never a new start.
    wentUp: { from: number; to: number; milestone: number | null } | null;
  };
  stars: StarTotals & { weekLimit: number };
  // How many questions the check-in still asks, for the "2 to answer" pill.
  toAnswer: { count: number };
}

export async function starsOf(db: Db, userId: string, today: string): Promise<StarTotals> {
  const found = await db.query<StarTotals>(
    `select (select coalesce(sum(amount), 0)::int from star_events where user_id = $1) as total,
       (select coalesce(sum(amount), 0)::int from star_events where user_id = $1 and day between $2::date and $3::date) as week`,
    [userId, weekOf(today), addDays(weekOf(today), 6)],
  );
  return found.rows[0] ?? { total: 0, week: 0 };
}

const OLD_STATE = { going: "going", paused: "at_risk", out: "none", none: "none" } as const;

// A promise with two friends is one question, and so are the missed dates of one repeating promise.
const asked = (questions: Question[]): number =>
  new Set(questions.filter((q) => q.answered === null).map((q) => q.bubble.regular?.id ?? q.bubble.id)).size;

export function summaryOf(pool: pg.Pool) {
  return (person: Person, now: Date): Promise<Summary> =>
    inTransaction(pool, async (db) => {
      await lock(db, person.id);
      await settlePassedDays(db, person, now);
      const today = todayFor(person, now).date;
      const streak = await flameNow(db, person.id, today);
      const user = await db.query<{ streak_seen: number }>("select streak_seen from users where id = $1", [person.id]);
      const row = user.rows[0];
      if (row === undefined) throw new Error("the account being read has no row");
      return {
        streak: {
          ...streak,
          state: OLD_STATE[streak.flame],
          monthRing: false,
          wentUp: streak.flame === "going" ? wentUp(row.streak_seen, streak.days) : null,
          lost: null,
        },
        stars: { ...(await starsOf(db, person.id, today)), weekLimit: WEEK_LIMIT },
        toAnswer: { count: asked(await questionsFor(db, person.id, today)) },
      };
    });
}
