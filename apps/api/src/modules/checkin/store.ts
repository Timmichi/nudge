// The check-in (nudge-rebuild-spec F7 "Settling a day"; specs/008-stars-streak "The API"): the days waiting for an
// answer and settling what's due. One transaction per call, holding your 'keep:' lock (the same as every
// answer and the nightly job), so a Submit and the hourly job never settle a day twice. Every query is by your own id.
import type pg from "pg";
import { inTransaction } from "../../db.js";
import { daySql, todayFor } from "../../rules/day.js";
import { answersFor, closedBy, closesAt, clockFor, stepsAt, type Answer, type UnsettledDay } from "../../rules/checkin.js";
import { addDays } from "../../rules/today.js";
import type { Db, FriendOn } from "../promises/read.js";
import { streakOf } from "../../rules/streak.js";
import { closeRows, settleDay, settledDays, waitingRows, type DaySettled, type Waiting } from "./settle.js";

export interface Person {
  id: string;
  timeZone: string;
  daysAhead: number;
}

export interface CheckInRow {
  bubbleId: string;
  friend: FriendOn | null;
  title: string;
  kind: "promise" | "rhythm" | "just_in_time" | "birthday";
  // A promise to yourself, or a nudge Nudge made after the day started: may be left blank.
  required: boolean;
  answers: [Answer, Answer];
}

export interface CheckInDay {
  day: string;
  closesAt: Date;
  // Settling it as missed (after any earlier waiting days settle missed too) would end the streak: never miss twice.
  streakAtRisk: boolean;
  rows: CheckInRow[];
}

// The days waiting, and the streak now, for what's at stake ("Settle by 8:40 PM to keep your 12-day streak").
export interface CheckIn {
  days: CheckInDay[];
  streak: number;
}

export interface CheckInStore {
  // Settles what's due for you now (rules/checkin.ts stepsAt), and closes check-ins whose time is up.
  settleDue(person: Person, now: Date): Promise<DaySettled[]>;
  // The days waiting for you, oldest first. The first read of a day starts its 12 hours.
  read(person: Person, now: Date): Promise<CheckIn>;
}

const lock = (db: Db, userId: string) => db.query("select pg_advisory_xact_lock(hashtext('keep:' || $1))", [userId]);

const kindOf = (row: Waiting): CheckInRow["kind"] => (row.kind === "promise" ? "promise" : (row.nudgeType ?? "just_in_time"));

// Your days from the first one not settled to yesterday, with their open rows and clocks. With none settled yet, from
// the day you joined, but no more than 8 days back: an account from before F7 starts its streak now, and anything
// older still open closes as unvisited (below) without a result. At most a month at a time: someone back after longer
// settles the rest on the next runs.
async function unsettled(db: Db, person: Person, today: string, rows: Waiting[]): Promise<UnsettledDay[]> {
  const from = await db.query<{ start: string }>(
    `select coalesce((select max(day) + 1 from settled_days where user_id = $1),
                     greatest(${daySql("u.created_at", "u.time_zone")}, $2::date - 8))::text as start
     from users u where u.id = $1`,
    [person.id, today],
  );
  const start = from.rows[0]?.start ?? today;
  const clocks = await db.query<{ day: string; first_shown_at: Date | null; closes_at: Date | null }>(
    "select day::text as day, first_shown_at, closes_at from check_in_days where user_id = $1 and day >= $2",
    [person.id, start],
  );
  const days: UnsettledDay[] = [];
  for (let day = start; day < today && days.length < 31; day = addDays(day, 1)) {
    const on = rows.filter((r) => r.day === day);
    const clock = clocks.rows.find((c) => c.day === day);
    days.push({
      day,
      required: on.filter((r) => r.required).length,
      optional: on.filter((r) => !r.required).length,
      firstShownAt: clock?.first_shown_at ?? null,
      closesAt: clock?.closes_at ?? null,
    });
  }
  return days;
}

async function markSettled(db: Db, person: Person, day: string, by: "submit" | "closed" | "unvisited", at: Date): Promise<void> {
  await db.query(
    `insert into check_in_days (user_id, day, settled_at, settled_by) values ($1, $2, $3, $4)
     on conflict (user_id, day) do update set settled_at = excluded.settled_at, settled_by = excluded.settled_by
     where check_in_days.settled_at is null`,
    [person.id, day, at, by],
  );
}

// What's due now, inside the caller's transaction.
async function settleDueIn(db: Db, person: Person, now: Date): Promise<DaySettled[]> {
  const today = todayFor(person, now).date;
  const clock = clockFor(person, now);
  const you = { id: person.id, timeZone: person.timeZone };
  let rows = await waitingRows(db, you, today);
  const settled: DaySettled[] = [];
  for (const step of stepsAt(person.timeZone, await unsettled(db, person, today, rows), clock)) {
    const on = rows.filter((r) => r.day === step.day);
    if (step.close !== null) {
      await closeRows(db, you, on, today);
      await markSettled(db, person, step.day, step.close, clock);
      rows = rows.filter((r) => r.day !== step.day);
    }
    const day = await settleDay(db, you, step.day, today, step.close === null ? [] : on.filter((r) => r.required));
    if (day !== null) settled.push(day);
  }
  // A day's optional rows (promises to yourself, late nudges) wait until its check-in closes, settled or not; a day
  // from before settling started closes as it stands once its 7 days are up.
  const shown = await db.query<{ day: string; first_shown_at: Date | null; closes_at: Date | null }>(
    "select day::text as day, first_shown_at, closes_at from check_in_days where user_id = $1 and settled_at is null",
    [person.id],
  );
  for (const day of new Set(rows.map((r) => r.day))) {
    const c = shown.rows.find((s) => s.day === day);
    const by = closedBy(person.timeZone, { day, firstShownAt: c?.first_shown_at ?? null, closesAt: c?.closes_at ?? null }, clock);
    if (by === null || (by === "closed" && rows.some((r) => r.day === day && r.required))) continue;
    await closeRows(db, you, rows.filter((r) => r.day === day), today);
    await markSettled(db, person, day, by, clock);
  }
  return settled;
}

export function checkInStore(pool: pg.Pool): CheckInStore {
  return {
    settleDue(person, now) {
      return inTransaction(pool, async (db) => {
        await lock(db, person.id);
        return settleDueIn(db, person, now);
      });
    },
    read(person, now) {
      return inTransaction(pool, async (db) => {
        await lock(db, person.id);
        await settleDueIn(db, person, now);
        const today = todayFor(person, now).date;
        const clock = clockFor(person, now);
        const rows = await waitingRows(db, { id: person.id, timeZone: person.timeZone }, today);
        const settled = await settledDays(db, { id: person.id, timeZone: person.timeZone });
        const ifMissed = [...settled];
        const days: CheckInDay[] = [];
        for (const day of new Set(rows.map((r) => r.day))) {
          const shown = await db.query<{ closes_at: Date }>(
            `insert into check_in_days (user_id, day, first_shown_at, closes_at) values ($1, $2, $3, $4)
             on conflict (user_id, day) do update set first_shown_at = coalesce(check_in_days.first_shown_at, excluded.first_shown_at),
               closes_at = coalesce(check_in_days.closes_at, excluded.closes_at)
             returning closes_at`,
            [person.id, day, clock, closesAt(person.timeZone, day, clock)],
          );
          ifMissed.push({ day, result: "missed" });
          days.push({
            day,
            streakAtRisk: streakOf(ifMissed).lastLost?.on === day,
            closesAt: shown.rows[0]?.closes_at ?? closesAt(person.timeZone, day, clock),
            rows: rows
              .filter((r) => r.day === day)
              .map((r) => ({
                bubbleId: r.bubble.id,
                friend: r.bubble.rows.find((x) => x.friend?.id === r.friendId)?.friend ?? null,
                title: r.bubble.text,
                kind: kindOf(r),
                required: r.required,
                answers: answersFor(r),
              })),
          });
        }
        return { days, streak: streakOf(settled).days };
      });
    },
  };
}
