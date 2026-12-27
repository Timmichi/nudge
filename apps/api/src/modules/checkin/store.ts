// The check-in, the streak and the stars: settling the days that have passed for you, now or for everyone in the hourly
// job, and what each screen reads. One transaction per call, holding your 'keep:' lock (the same as every answer and the
// nightly job), so an answer and the hourly job never count a day twice. Every query is by your own id.
import type pg from "pg";
import { inTransaction } from "../../db.js";
import { todayFor } from "../../rules/day.js";
import type { Db } from "../promises/read.js";
import { flameNow } from "../streak/flame-now.js";
import { historyReads, type HistoryReads } from "../streak/friend-history.js";
import { standingReads, type StandingReads } from "../streak/standings.js";
import { questionAnswers, type QuestionAnswers } from "./answer-question.js";
import { settlePassedDays } from "./passed-days.js";
import { questionsFor, type Question } from "./questions.js";
import { streakReads, type StreakReads } from "./streak-reads.js";
import { summaryOf, type Summary } from "./summary.js";

export interface Person {
  id: string;
  timeZone: string;
  daysAhead: number;
}

// What it asks, and the flame's days now.
export interface CheckIn {
  questions: Question[];
  streak: number;
}

interface CheckIns {
  // Settles the days that have passed for you, and counts your flame.
  settleDue(person: Person, now: Date): Promise<void>;
  // The hourly job: settleDue for everyone, each in their own transaction. One person's error goes to onError with
  // their account id and the rest go on; the next hour tries them again.
  settleEveryone(now: Date, onError: (error: unknown, userId: string) => void): Promise<void>;
  // What the check-in asks you now. Nothing closes it.
  read(person: Person, now: Date): Promise<CheckIn>;
  // What Today shows of the streak, stars and check-in (summary.ts). Settles the days that have passed.
  summary(person: Person, now: Date): Promise<Summary>;
}

// The check-in, plus the streak and stars sheets' reads (streak-reads.ts), which settle the same way, and answering a
// question (answer-question.ts).
export type CheckInStore = CheckIns & StreakReads & StandingReads & HistoryReads & QuestionAnswers;

export const lock = (db: Db, userId: string) => db.query("select pg_advisory_xact_lock(hashtext('keep:' || $1))", [userId]);

// pretendDays: staging and the Mac read days_ahead (Next day); production never does.
export function checkInStore(pool: pg.Pool, { pretendDays = false } = {}): CheckInStore {
  // Under the lock, your pretend days as they are now: the hourly job read them earlier, and a Start over or Next day
  // since then (which take the same lock) wins.
  const settleDue = (person: Person, now: Date) =>
    inTransaction(pool, async (db) => {
      await lock(db, person.id);
      if (!pretendDays) return settlePassedDays(db, person, now);
      const found = await db.query<{ days_ahead: number }>("select days_ahead from users where id = $1", [person.id]);
      const daysAhead = found.rows[0]?.days_ahead;
      if (daysAhead === undefined) return;
      return settlePassedDays(db, { ...person, daysAhead }, now);
    });
  return {
    settleDue,
    summary: summaryOf(pool),
    ...streakReads(pool),
    ...standingReads(pool),
    ...historyReads(pool),
    ...questionAnswers(pool),
    async settleEveryone(now, onError) {
      const people = await pool.query<Person>(
        `select id, time_zone as "timeZone", ${pretendDays ? "days_ahead" : "0"} as "daysAhead" from users order by id`,
      );
      for (const person of people.rows) {
        await settleDue(person, now).catch((error: unknown) => {
          onError(error, person.id);
        });
      }
    },
    read(person, now) {
      return inTransaction(pool, async (db) => {
        await lock(db, person.id);
        await settlePassedDays(db, person, now);
        const today = todayFor(person, now).date;
        return { questions: await questionsFor(db, person.id, today), streak: (await flameNow(db, person.id, today)).days };
      });
    },
  };
}
