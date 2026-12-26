// What Today shows of the streak, the stars and the check-in (specs/008-stars-streak "The API", GET /today): settles
// what's due first, as the check-in does, but never starts a day's 12 hours (only the check-in sheet does).
import type pg from "pg";
import { inTransaction } from "../../db.js";
import { ANSWERED_WAIT_ON_TODAY_MS } from "../../rules/checkin.js";
import { todayFor } from "../../rules/day.js";
import { WEEK_LIMIT, weekOf } from "../../rules/stars.js";
import { monthRing, stateOf, streakOf, wentUp, type Settled, type StreakState } from "../../rules/streak.js";
import { addDays } from "../../rules/today.js";
import type { Db } from "../promises/read.js";
import { brokenOn, settledDays, todayRows, waitingRows } from "./settle.js";
import { finishedOf, type Finished } from "./finished.js";
import { doneFor } from "./settle-pips.js";
import { lock, settleDueIn, type Person } from "./store.js";

// All your stars, and this week's (Monday to Sunday).
export interface StarTotals {
  total: number;
  week: number;
}

export interface Summary {
  streak: {
    days: number;
    state: StreakState;
    monthRing: boolean;
    // Since the app last showed the number (POST /streak/seen): the full-screen moment, and the lost sheet.
    wentUp: { from: number; to: number; milestone: number | null } | null;
    lost: { on: string; from: number; best: number } | null;
  };
  stars: StarTotals & { weekLimit: number };
  // What waits in the check-in: how many rows, and when the soonest closes once the check-in has shown it.
  toSettle: { count: number; closesAt: Date | null } | null;
  // The days settled since the app last showed the moment (POST /check-in/finished/seen): "Monday cleared · 42".
  finished: Finished | null;
}

// Today as settling will judge it, if nothing changes before 3 AM (spec "Before 3 AM"): every row on it that needs an
// answer is answered, nothing broke, and something was done for someone. Provisional: an Undo takes it back down.
async function clearedToday(db: Db, you: { id: string; timeZone: string }, today: string): Promise<boolean> {
  const open = (await todayRows(db, you, today)).filter((r) => r.required);
  if (open.length > 0) return false;
  if (((await brokenOn(db, you, today)).rowCount ?? 0) > 0) return false;
  return (await doneFor(db, you, today, today)).size > 0;
}

// The streak now, after settling what's due (inside the caller's transaction, under the lock): settled days, plus today
// once it's cleared, and whether a row that must be answered still waits (the streak "on hold"). An answer reads it
// without settling (settle false): answering a bubble never settles another day; Today and the sheets do that.
export async function streakNow(db: Db, person: Person, now: Date, settle = true) {
  if (settle) await settleDueIn(db, person, now);
  const today = todayFor(person, now).date;
  const you = { id: person.id, timeZone: person.timeZone };
  const waiting = await waitingRows(db, you, today);
  // Only a row that must be answered holds the streak; a day with optional rows only settles as it stands.
  const onHold = waiting.some((r) => r.required);
  const settled = await settledDays(db, you);
  const todayCounts = !onHold && (await clearedToday(db, you, today));
  const counted: Settled[] = todayCounts ? [...settled, { day: today, result: "showed_up" }] : settled;
  return { today, waiting, onHold, settled, todayCounts, streak: streakOf(counted) };
}

export async function starsOf(db: Db, userId: string, today: string): Promise<StarTotals> {
  const found = await db.query<StarTotals>(
    `select (select coalesce(sum(amount), 0)::int from star_events where user_id = $1) as total,
       (select coalesce(sum(amount), 0)::int from star_events where user_id = $1 and day between $2::date and $3::date) as week`,
    [userId, weekOf(today), addDays(weekOf(today), 6)],
  );
  return found.rows[0] ?? { total: 0, week: 0 };
}

export function summaryOf(pool: pg.Pool) {
  return (person: Person, now: Date): Promise<Summary> =>
    inTransaction(pool, async (db) => {
      await lock(db, person.id);
      // Today is what the app reads when you leave the check-in, so a day all answered settles here after 10 s.
      await settleDueIn(db, person, now, { waitFor: ANSWERED_WAIT_ON_TODAY_MS });
      const { today, waiting, onHold, settled, streak } = await streakNow(db, person, now, false);
      let toSettle: Summary["toSettle"] = null;
      if (waiting.length > 0) {
        const days = [...new Set(waiting.map((r) => r.day))];
        const clocks = await db.query<{ closes_at: Date | null }>(
          "select min(closes_at) as closes_at from check_in_days where user_id = $1 and day = any($2::date[]) and settled_at is null",
          [person.id, days],
        );
        toSettle = { count: waiting.length, closesAt: clocks.rows[0]?.closes_at ?? null };
      }
      const user = await db.query<{ streak_seen: number; streak_lost: Summary["streak"]["lost"] }>(
        "select streak_seen, streak_lost from users where id = $1",
        [person.id],
      );
      const row = user.rows[0];
      if (row === undefined) throw new Error("the account being read has no row");
      return {
        streak: {
          days: streak.days,
          state: stateOf(streak, onHold),
          monthRing: monthRing(settled, today),
          wentUp: wentUp(row.streak_seen, streak.days),
          lost: row.streak_lost,
        },
        stars: { ...(await starsOf(db, person.id, today)), weekLimit: WEEK_LIMIT },
        toSettle,
        finished: await finishedOf(db, person, settled, streak.days),
      };
    });
}
