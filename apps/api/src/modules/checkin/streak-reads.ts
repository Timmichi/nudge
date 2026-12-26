// The streak and stars sheets, and what the app has shown (specs/008-stars-streak "The API": GET /stars, GET /streak,
// POST /streak/seen).
import type pg from "pg";
import { inTransaction } from "../../db.js";
import { todayFor } from "../../rules/day.js";
import { countsAsKinds, starsFor, WEEK_LIMIT, type CountsAs } from "../../rules/stars.js";
import { wentUp } from "../../rules/streak.js";
import { starsOf, type Summary } from "./summary.js";
import { lock, type Person } from "./store.js";
import { countStreak } from "../streak/count.js";
import { flameMonth, type StreakSheet } from "../streak/flame-month.js";

export interface StarsSheet {
  total: number;
  week: number;
  weekLimit: number;
  // What each kind earns for a friend.
  values: Record<CountsAs, number>;
  // Read by app builds from before every promise was for a friend; goes once none is in use.
  yourself: number;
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
  // After an Undo: a flame that fell by days with it (it went out and started again before the catch-up undone) counts as
  // shown at its number now, or the app would celebrate a new start.
  fellWithUndo(person: Person, now: Date): Promise<void>;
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
        return flameMonth(db, person.id, todayFor(person, now).date, month);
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
    fellWithUndo: (person, now) =>
      inTransaction(pool, async (db) => {
        await lock(db, person.id);
        const { today } = await countStreak(db, person.id, todayFor(person, now).date);
        if (today?.change !== "grew") return;
        await db.query("update users set streak_seen = $2 where id = $1 and streak_seen > $2 + 1", [person.id, today.count]);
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
