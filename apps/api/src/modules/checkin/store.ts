// The check-in (nudge-rebuild-spec F7 "Settling a day"; specs/008-stars-streak "The API"): the days waiting for an
// answer, Submit, and settling what's due. One transaction per call, holding your 'keep:' lock (the same as every
// answer and the nightly job), so a Submit and the hourly job never settle a day twice. Every query is by your own id.
import type pg from "pg";
import { inTransaction } from "../../db.js";
import { daySql, todayFor } from "../../rules/day.js";
import { answersFor, closedBy, closesAt, clockFor, stepsAt, type Answer, type UnsettledDay } from "../../rules/checkin.js";
import { sentenceOf, stillWantOf } from "../../rules/sentences.js";
import { addDays } from "../../rules/today.js";
import { keepRows } from "../promises/done.js";
import { readBubble } from "../promises/read.js";
import { questionAnswers, type QuestionAnswers } from "./answer-question.js";
import { checkInAnswers, makeUp, standingAnswers, type CheckInAnswers, type Standing } from "./answers.js";
import { paidInAll, type Paid } from "../promises/star-events.js";
import { doneWithPromise } from "../reminders/promise-reminder.js";
import { renewRhythms } from "../nudges/renew.js";
import { countStreak } from "../streak/count.js";
import { standingReads, type StandingReads } from "../streak/standings.js";
import type { Award } from "../../rules/stars.js";
import { atStake, streakOf, type DayResult, type Settled, type Streak } from "../../rules/streak.js";
import type { Db, FriendOn } from "../promises/read.js";
import {
  closeRows,
  resultAsItStands,
  settleDay,
  settledDays,
  standingOf,
  toToday,
  waitingRows,
  type DaySettled,
  type Waiting,
  type You,
} from "./settle.js";
import { questionsFor, type Question } from "./questions.js";
import { summaryOf, type Summary } from "./summary.js";
import { streakReads, type StreakReads } from "./streak-reads.js";

export interface Person {
  id: string;
  timeZone: string;
  daysAhead: number;
}

export interface CheckInRow {
  bubbleId: string;
  friend: FriendOn | null;
  title: string;
  // The row's line, with its one friend ("Hotpot with Ingrid"), and the question under a No ("Still want hotpot with
  // Ingrid?"; docs/copy.md, "Names in sentences").
  sentence: string;
  shortSentence: string;
  stillWant: string;
  kind: "promise" | "rhythm" | "just_in_time" | "birthday";
  // A nudge Nudge made after the day started: may be left blank.
  required: boolean;
  answers: [Answer, Answer];
}

export interface CheckInDay {
  day: string;
  closesAt: Date;
  // Settling it as missed (after any earlier waiting days settle missed too) would end the streak: never miss twice.
  streakAtRisk: boolean;
  // What it comes to as it stands (settle.ts standingOf), for the sheet's header.
  standing: DayResult | "open";
  rows: CheckInRow[];
  // Its rows answered by tap, so a sheet opened again shows them answered.
  answered: Standing[];
}

// The days waiting, and the streak now, for what's at stake ("Settle by 8:40 PM to keep your 12-day streak").
export interface CheckIn {
  days: CheckInDay[];
  streak: number;
  questions: Question[];
}

export interface Given {
  bubbleId: string;
  friendId: string | null;
  answer: Answer;
  // After a No on a promise with a friend (main spec F4 "What happens to the promised thing afterwards"): "Did it
  // another day" on doneOn, one of the last 7 days, or "Priya cancelled", which takes the No back as not counting.
  after?: "another_day" | "friend_cancelled" | undefined;
  doneOn?: string | undefined;
}

// A day this Submit paid stars on that had settled before it: no new result or pips.
interface Earlier {
  day: string;
  result: null;
  pips: [];
}

// Per day settled (or paid on): its result, the pips that moved and the stars this Submit paid on it; and the
// streak after. not_waiting: nothing it answers waits any more.
export type Submitted =
  | { status: "settled"; days: ((DaySettled | Earlier) & { stars: Paid })[]; streak: Streak }
  | { status: "not_waiting" }
  | { status: "bad_request"; reason: string };

interface CheckIns {
  // Settles what's due for you now (rules/checkin.ts stepsAt), and closes check-ins whose time is up.
  settleDue(person: Person, now: Date): Promise<DaySettled[]>;
  // The hourly job: settleDue for everyone, each in their own transaction. One person's error goes to onError with
  // their account id and the rest go on; the next hour tries them again.
  settleEveryone(now: Date, onError: (error: unknown, userId: string) => void): Promise<void>;
  // The days waiting for you, oldest first. The first read of a day starts its 12 hours.
  read(person: Person, now: Date): Promise<CheckIn>;
  // Answers every waiting day's rows (optional ones may be left blank and settle as they stand), then settles them.
  submit(person: Person, now: Date, given: Given[]): Promise<Submitted>;
  // What Today shows of the streak, stars and check-in (summary.ts). Settles what's due; never starts a day's 12 hours.
  summary(person: Person, now: Date): Promise<Summary>;
}

// The check-in, plus the streak and stars sheets' reads (streak-reads.ts), which settle the same way, and an answer
// per tap (answers.ts).
export type CheckInStore = CheckIns & StreakReads & StandingReads & CheckInAnswers & QuestionAnswers;

// "Did it another day" (a day from the last 7, today included) and "Priya cancelled" follow only a No on a promise
// with a friend.
const afterFits = (g: Given, row: Waiting, today: string): boolean =>
  g.after === undefined
    ? g.doneOn === undefined
    : g.answer === "no" &&
      row.friendId !== null &&
      (g.after === "friend_cancelled"
        ? g.doneOn === undefined
        : g.doneOn !== undefined && g.doneOn >= addDays(today, -6) && g.doneOn <= today);

export const lock = (db: Db, userId: string) => db.query("select pg_advisory_xact_lock(hashtext('keep:' || $1))", [userId]);

const kindOf = (row: Pick<Waiting, "kind" | "nudgeType">): CheckInRow["kind"] =>
  row.kind === "promise" ? "promise" : (row.nudgeType ?? "just_in_time");

// A waiting row, or one answered by tap, as the check-in shows it.
export function checkInRowOf(r: Pick<Waiting, "bubble" | "friendId" | "required">): CheckInRow {
  const kind = r.bubble.kind === "promise" ? "promise" : "nudge";
  const friend = r.bubble.rows.find((x) => x.friend?.id === r.friendId)?.friend ?? null;
  const names = friend === null ? [] : [friend.shortName];
  const line = sentenceOf(r.bubble.text, names, r.bubble.countsAs);
  return {
    bubbleId: r.bubble.id,
    friend,
    title: r.bubble.text,
    ...line,
    stillWant: stillWantOf(line.sentence, names),
    kind: kindOf({ kind, nudgeType: r.bubble.nudgeType }),
    required: r.required,
    answers: answersFor({ kind, nudgeType: r.bubble.nudgeType }),
  };
}

// Your days from the first one not settled to yesterday, with their open rows and clocks. With none settled yet, from
// the day you joined, but no more than 8 days back: an account from before F7 starts its streak now, and anything
// older still open closes as unvisited (below) without a result. At most a month at a time: someone back after longer
// settles the rest on the next runs.
// The first day not settled yet: today once every earlier day is.
export async function firstUnsettled(db: Db, person: Person, today: string): Promise<string> {
  const from = await db.query<{ start: string }>(
    `select coalesce((select max(day) + 1 from settled_days where user_id = $1),
                     greatest(${daySql("u.created_at", "u.time_zone")}, $2::date - 8))::text as start
     from users u where u.id = $1`,
    [person.id, today],
  );
  return from.rows[0]?.start ?? today;
}

async function unsettled(db: Db, person: Person, today: string, rows: Waiting[]): Promise<{ start: string; days: UnsettledDay[] }> {
  const start = await firstUnsettled(db, person, today);
  const clocks = await db.query<{ day: string; first_shown_at: Date | null; closes_at: Date | null; last_answer_at: Date | null }>(
    "select day::text as day, first_shown_at, closes_at, last_answer_at from check_in_days where user_id = $1 and day >= $2",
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
      lastAnswerAt: clock?.last_answer_at ?? null,
    });
  }
  return { start, days };
}

async function markSettled(db: Db, person: Person, day: string, by: "answered" | "submit" | "closed" | "unvisited", at: Date): Promise<void> {
  await db.query(
    `insert into check_in_days (user_id, day, settled_at, settled_by) values ($1, $2, $3, $4)
     on conflict (user_id, day) do update set settled_at = excluded.settled_at, settled_by = excluded.settled_by
     where check_in_days.settled_at is null`,
    [person.id, day, at, by],
  );
}

// The days after the last settled one and before today that wait for nothing, as they'll settle: for what's at stake on
// a later waiting day (a showed-up Saturday between two waiting days counts).
async function settlingBetween(
  db: Db,
  you: You,
  settled: Settled[],
  waiting: string[],
  today: string,
  first: string | undefined,
): Promise<Settled[]> {
  const last = settled.at(-1)?.day;
  if (first === undefined) return [];
  const between: Settled[] = [];
  for (let day = last === undefined ? first : addDays(last, 1); day < today; day = addDays(day, 1)) {
    if (waiting.includes(day)) continue;
    between.push({ day, result: await resultAsItStands(db, you, day) });
  }
  return between;
}

// What's due now, inside the caller's transaction.
// upTo: settle no day after it (Submit settles each day before answering the next). waitFor: how old the last tap on a
// day all answered must be (rules/checkin.ts stepsAt).
export async function settleDueIn(
  db: Db,
  person: Person,
  now: Date,
  { upTo, waitFor }: { upTo?: string; waitFor?: number } = {},
): Promise<DaySettled[]> {
  const today = todayFor(person, now).date;
  const clock = clockFor(person, now);
  const you = { id: person.id, timeZone: person.timeZone };
  let rows = await waitingRows(db, you, today);
  const settled: DaySettled[] = [];
  const { start, days } = await unsettled(db, person, today, rows);
  for (const step of stepsAt(person.timeZone, days.filter((d) => upTo === undefined || d.day <= upTo), clock, waitFor)) {
    const on = rows.filter((r) => r.day === step.day);
    if (step.close !== null) {
      await closeRows(db, you, on, today, clock);
      await markSettled(db, person, step.day, step.close, clock);
      rows = rows.filter((r) => r.day !== step.day);
    } else if (on.length === 0 && days.find((d) => d.day === step.day)?.lastAnswerAt != null) {
      // All answered by tap, with nothing left open on it: its check-in is done. (A late nudge left blank
      // keeps it open until it closes, below.)
      await markSettled(db, person, step.day, "answered", clock);
    }
    const day = await settleDay(db, you, step.day, today, step.close === null ? [] : on.filter((r) => r.required));
    if (day !== null) settled.push(day);
  }
  // A day's optional rows (late nudges) wait until its check-in closes, settled or not; so do
  // rows that came back to a day already settled (a nudge un-hidden after a break). A day from before settling started
  // closes as it stands once its 7 days are up. A closed day not yet settled is the steps' to close, in order.
  const shown = await db.query<{ day: string; first_shown_at: Date | null; closes_at: Date | null }>(
    "select day::text as day, first_shown_at, closes_at from check_in_days where user_id = $1 and settled_at is null",
    [person.id],
  );
  for (const day of new Set(rows.map((r) => r.day))) {
    const c = shown.rows.find((s) => s.day === day);
    const by = closedBy(person.timeZone, { day, firstShownAt: c?.first_shown_at ?? null, closesAt: c?.closes_at ?? null }, clock);
    if (by === null || (by === "closed" && day >= start && rows.some((r) => r.day === day && r.required))) continue;
    await closeRows(db, you, rows.filter((r) => r.day === day), today, clock);
    await markSettled(db, person, day, by, clock);
  }
  return settled;
}

// The old streak and pips settle as before until the app stops reading them, and then the flame counts.
async function settleAndCount(db: Db, person: Person, now: Date): Promise<DaySettled[]> {
  const settled = await settleDueIn(db, person, now);
  await countStreak(db, person.id, todayFor(person, now).date);
  return settled;
}

// pretendDays: staging and the Mac read days_ahead (Next day); production never does.
export function checkInStore(pool: pg.Pool, { pretendDays = false } = {}): CheckInStore {
  // Under the lock, your pretend days as they are now: the hourly job read them earlier, and a Start over or Next day
  // since then (which take the same lock) wins.
  const settleDue = (person: Person, now: Date) =>
    inTransaction(pool, async (db) => {
      await lock(db, person.id);
      if (!pretendDays) return settleAndCount(db, person, now);
      const found = await db.query<{ days_ahead: number }>("select days_ahead from users where id = $1", [person.id]);
      const daysAhead = found.rows[0]?.days_ahead;
      if (daysAhead === undefined) return [];
      return settleAndCount(db, { ...person, daysAhead }, now);
    });
  return {
    settleDue,
    summary: summaryOf(pool),
    ...streakReads(pool),
    ...standingReads(pool),
    ...checkInAnswers(pool),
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
        await settleDueIn(db, person, now);
        const today = todayFor(person, now).date;
        const clock = clockFor(person, now);
        const rows = await waitingRows(db, { id: person.id, timeZone: person.timeZone }, today);
        const you = { id: person.id, timeZone: person.timeZone };
        const settled = await settledDays(db, you);
        const waiting = [...new Set(rows.map((r) => r.day))];
        // Only a day with a row that must be answered can settle as missed; one with optional rows only (a late
        // nudge) settles as it stands, like a day between (CodeRabbit on #373).
        const required = [...new Set(rows.filter((r) => r.required).map((r) => r.day))];
        const answered = await standingAnswers(db, you, await firstUnsettled(db, person, today));
        // A day all answered by tap waits to settle with nothing open on it, and is listed with its answers.
        const listed = [...new Set([...waiting, ...answered.map((r) => r.day)])].sort();
        const between = await settlingBetween(db, you, settled, required, today, listed[0]);
        const days: CheckInDay[] = [];
        for (const day of listed) {
          const shown = await db.query<{ closes_at: Date }>(
            `insert into check_in_days (user_id, day, first_shown_at, closes_at) values ($1, $2, $3, $4)
             on conflict (user_id, day) do update set first_shown_at = coalesce(check_in_days.first_shown_at, excluded.first_shown_at),
               closes_at = coalesce(check_in_days.closes_at, excluded.closes_at)
             returning closes_at`,
            [person.id, day, clock, closesAt(person.timeZone, day, clock)],
          );
          days.push({
            day,
            streakAtRisk: atStake(settled, between, required, day),
            standing: await standingOf(db, you, day, rows),
            closesAt: shown.rows[0]?.closes_at ?? closesAt(person.timeZone, day, clock),
            rows: rows.filter((r) => r.day === day).map(checkInRowOf),
            answered: answered.filter((r) => r.day === day),
          });
        }
        return { days, streak: streakOf(settled).days, questions: await questionsFor(db, person.id, today) };
      });
    },
    submit(person, now, given) {
      return inTransaction(pool, async (db) => {
        await lock(db, person.id);
        await settleDueIn(db, person, now);
        const today = todayFor(person, now).date;
        const clock = clockFor(person, now);
        const you = { id: person.id, timeZone: person.timeZone };
        const streak = async () => streakOf(await settledDays(db, you));
        const rows = await waitingRows(db, you, today);
        // Matched by bubble and friend through maps, so thousands of answers stay quick (CodeRabbit on #372).
        const key = (bubbleId: string, friendId: string | null | undefined) => `${bubbleId.toLowerCase()} ${friendId?.toLowerCase() ?? ""}`;
        const rowOf = new Map(rows.map((r) => [key(r.bubble.id, r.friendId), r]));
        const answers = new Map(given.map((g) => [key(g.bubbleId, g.friendId), g]));
        const answerOf = (r: Waiting) => answers.get(key(r.bubble.id, r.friendId));
        // Sent again after it settled, or after its check-in closed by itself: none of its rows wait any more. Nothing
        // changes, and the app reads the check-in again.
        if (given.length > 0 && !given.some((g) => rowOf.has(key(g.bubbleId, g.friendId)))) return { status: "not_waiting" };
        for (const g of given) {
          const row = rowOf.get(key(g.bubbleId, g.friendId));
          if (row === undefined) return { status: "bad_request", reason: "not_waiting" };
          if (!answersFor(row).includes(g.answer) || !afterFits(g, row, today)) return { status: "bad_request", reason: "wrong_answer" };
        }
        if (rows.some((r) => r.required && answerOf(r) === undefined)) return { status: "bad_request", reason: "unanswered" };
        // Day by day, oldest first: each day's answers, then that day settles, before the next day's answers, so
        // stars, rhythms and pips count on each day in turn (specs/008-stars-streak "Settling").
        const paid = new Map<string, Award[]>();
        const days: (DaySettled | Earlier)[] = [];
        // The promises a Yes kept, whose reminders are done once all answers are in (below).
        const kept = new Set<string>();
        const apply = async (row: Waiting) => {
          const g = answerOf(row);
          // Read again: an earlier answer may have closed it (a kept promise floats off that friend's rhythm nudge).
          const bubble = await readBubble(db, person.id, row.bubble.id);
          const mine = bubble?.rows.filter((r) => r.state === "open" && (r.friend?.id ?? null) === row.friendId) ?? [];
          if (bubble === null || mine.length === 0) return;
          const keep = async (on: string) => {
            const { awards } = await keepRows(db, person.id, bubble, mine, on, today);
            paid.set(on, [...(paid.get(on) ?? []), ...awards]);
            kept.add(bubble.id);
          };
          const answer = (state: string) =>
            db.query(
              `update bubble_members set state = $4 where bubble_id = $1 and user_id = $2
                 and friend_id is not distinct from $3::uuid and state = 'open'`,
              [row.bubble.id, person.id, row.friendId, state],
            );
          if (g?.answer === "yes") await keep(row.day);
          else if (g?.answer === "skip") await answer("skipped");
          else if (g?.answer === "move_to_today") await toToday(db, person.id, row.bubble.id, today, clock);
          else if (g?.after === "friend_cancelled") {
            await renewRhythms(db, person.id, [row.friendId ?? ""], row.day, "cancelled", today);
            await answer("friend_cancelled");
          } else if (g?.after === "another_day" && g.doneOn !== undefined && g.doneOn <= row.day) {
            await keep(g.doneOn); // Done on or before its day: kept, counted that day.
          } else if (g?.after === "another_day" && g.doneOn !== undefined && row.friendId !== null) {
            // Later: broken (its day isn't cleared) and made up by a promise kept that day, as Pick a new day makes;
            // made up before its day settles, it takes no pip (main spec F4 "Making it up").
            await answer("missed");
            const made = await makeUp(db, person.id, row.bubble, row.friendId, g.doneOn, today, clock, clock, true);
            paid.set(g.doneOn, [...(paid.get(g.doneOn) ?? []), ...made.awards]);
          } else if (g?.answer === "no") await answer("missed");
        };
        // Each answer counts on its day: its row's, or the earlier day it was done on ("Did it another day"). So a day's
        // answers, a later row's done on it included, all land before it settles (CodeRabbit on #373 and #374).
        const countsOn = (row: Waiting) => {
          const g = answerOf(row);
          return g?.after === "another_day" && g.doneOn !== undefined && g.doneOn < row.day ? g.doneOn : row.day;
        };
        for (const day of [...new Set(rows.map(countsOn))].sort()) {
          for (const row of rows.filter((r) => countsOn(r) === day)) await apply(row);
          const onDay = rows.filter((r) => r.day === day);
          if (onDay.length > 0) {
            // What was left blank settles as it stands.
            await closeRows(db, you, onDay.filter((r) => answerOf(r) === undefined), today, clock);
            await markSettled(db, person, day, "submit", clock);
          }
          days.push(...(await settleDueIn(db, person, now, { upTo: day, waitFor: 0 })));
        }
        days.push(...(await settleDueIn(db, person, now, { waitFor: 0 })));
        // A kept promise's reminder is done too once nothing of it is open and nothing is left to ping
        // (specs/012-reminders), after every answer, so a No for someone else on it counts whichever came first.
        for (const id of kept) await doneWithPromise(db, person.id, now, id);
        // A Yes on a day that had already settled (an optional row) pays on that day, whose result stands, as a
        // backdated catch-up's does (main spec F7).
        for (const [day, awards] of paid) {
          if (awards.length > 0 && !days.some((d) => d.day === day)) days.push({ day, result: null, pips: [] });
        }
        days.sort((a, b) => a.day.localeCompare(b.day));
        return {
          status: "settled",
          days: days.map((d) => ({ ...d, stars: paidInAll(paid.get(d.day) ?? []) })),
          streak: await streak(),
        };
      });
    },
  };
}
