// What Today shows of the streak, the stars and the check-in (specs/008-stars-streak "The API", GET /today): settles
// what's due first, as the check-in does, but never starts a day's 12 hours (only the check-in sheet does).
import type pg from "pg";
import { inTransaction } from "../../db.js";
import { ANSWERED_WAIT_ON_TODAY_MS } from "../../rules/checkin.js";
import { todayFor } from "../../rules/day.js";
import { WEEK_LIMIT, weekOf } from "../../rules/stars.js";
import { wentUp, type StreakState } from "../../rules/streak.js";
import { addDays } from "../../rules/today.js";
import type { Db } from "../promises/read.js";
import { flameNow, type FlameNow } from "../streak/flame-now.js";
import { waitingRows } from "./settle.js";
import { lock, settleDueIn, type Person } from "./store.js";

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
    // Since the app last showed the number (POST /streak/seen).
    wentUp: { from: number; to: number; milestone: number | null } | null;
  };
  stars: StarTotals & { weekLimit: number };
  // What waits in the check-in: how many rows, and when the soonest closes once the check-in has shown it.
  toSettle: { count: number; closesAt: Date | null } | null;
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

export function summaryOf(pool: pg.Pool) {
  return (person: Person, now: Date): Promise<Summary> =>
    inTransaction(pool, async (db) => {
      await lock(db, person.id);
      // Today is what the app reads when you leave the check-in, so a day all answered settles here after 10 s.
      await settleDueIn(db, person, now, { waitFor: ANSWERED_WAIT_ON_TODAY_MS });
      const today = todayFor(person, now).date;
      const waiting = await waitingRows(db, person, today);
      const streak = await flameNow(db, person.id, today);
      let toSettle: Summary["toSettle"] = null;
      if (waiting.length > 0) {
        const days = [...new Set(waiting.map((r) => r.day))];
        const clocks = await db.query<{ closes_at: Date | null }>(
          "select min(closes_at) as closes_at from check_in_days where user_id = $1 and day = any($2::date[]) and settled_at is null",
          [person.id, days],
        );
        toSettle = { count: waiting.length, closesAt: clocks.rows[0]?.closes_at ?? null };
      }
      const user = await db.query<{ streak_seen: number }>("select streak_seen from users where id = $1", [person.id]);
      const row = user.rows[0];
      if (row === undefined) throw new Error("the account being read has no row");
      return {
        streak: {
          ...streak,
          state: OLD_STATE[streak.flame],
          monthRing: false,
          wentUp: wentUp(row.streak_seen, streak.days),
          lost: null,
        },
        stars: { ...(await starsOf(db, person.id, today)), weekLimit: WEEK_LIMIT },
        toSettle,
      };
    });
}
