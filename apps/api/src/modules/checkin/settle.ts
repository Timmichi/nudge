// Settling a day (nudge-rebuild-spec F7 "Settling a day"; specs/008-stars-streak "Settling"): its result for the
// streak, each friend's pips, and a lost streak to show once. The hourly job, Next day, the check-in's reads and its
// Submit all settle through here, inside one transaction per person that holds their 'keep:' lock. Every query is by
// your own account id.
import { dayEndsAt, needsAnswer, type WaitingRow } from "../../rules/checkin.js";
import { daySql } from "../../rules/day.js";
import type { PipChange } from "../../rules/pips.js";
import { dayResult, streakOf, type DayResult, type Settled } from "../../rules/streak.js";
import { addDays, stillOverdue } from "../../rules/today.js";
import { nudgeHidden } from "../../rules/nudges.js";
import { redateAfterBreaks } from "../nudges/renew.js";
import { readBubbles, type Db, type YourBubble } from "../promises/read.js";
import { doneFor, settlePips } from "./settle-pips.js";

export interface You {
  id: string;
  timeZone: string;
}

// One open thing waiting for a day's check-in, for one friend.
export interface Waiting extends WaitingRow {
  day: string;
  bubble: YourBubble;
  required: boolean;
}

// Your open rows from days before `today`, by day, oldest first: promises and nudges from their day. A nudge with no
// day and an overdue rhythm nudge stay on Today (rules/today.ts isOnBoard, stillOverdue), and a nudge hidden on its day
// (a break, birthday nudges off) is on no board: they wait for nothing.
export const waitingRows = (db: Db, you: You, today: string): Promise<Waiting[]> => openRows(db, you, today, "b.day < $2");

// Today's open rows, each with whether it needs an answer for today to clear (GET /today's provisional streak).
export const todayRows = (db: Db, you: You, today: string): Promise<Waiting[]> => openRows(db, you, today, "b.day = $2");

async function openRows(db: Db, you: You, today: string, days: "b.day < $2" | "b.day = $2"): Promise<Waiting[]> {
  const bubbles = await readBubbles(
    db,
    you.id,
    `p.state = 'open' and b.deleted_at is null and b.kind in ('promise', 'nudge') and ${days}`,
    [today],
  );
  const rows: Waiting[] = [];
  for (const bubble of bubbles) {
    const on = bubble.day;
    if (on === null || stillOverdue(bubble, today)) continue;
    const started = dayEndsAt(you.timeZone, addDays(on, -1));
    for (const row of bubble.rows) {
      if (row.state !== "open") continue;
      if (bubble.kind === "nudge" && row.friend !== null && nudgeHidden(asOn(row.friend, on), bubble.nudgeType, on)) continue;
      const waiting = { kind: bubble.kind as "promise" | "nudge", nudgeType: bubble.nudgeType, friendId: row.friend?.id ?? null, createdAt: bubble.createdAt, movedAt: bubble.movedAt };
      rows.push({ ...waiting, day: on, bubble, required: needsAnswer(waiting, started) });
    }
  }
  return rows.sort((a, b) => a.day.localeCompare(b.day));
}

// A friend's break as it stood on `day`: one that started after it didn't hide anything that day.
export const asOn = <T extends { breakStartedOn: string | null; breakUntil: string | null }>(friend: T, day: string): T =>
  friend.breakStartedOn !== null && friend.breakStartedOn > day ? { ...friend, breakStartedOn: null, breakUntil: null } : friend;

// Open rows settle as they stand when their check-in closes or is submitted: a promise is broken (missed), a
// just-in-time or birthday nudge is gone (expired), a rhythm nudge stays on Today, overdue (its board is today's), or,
// from before a break that has ended meanwhile, waits for the new stretch.
// `at` is the check-in's clock (Next day's pretend one included).
export async function closeRows(db: Db, you: You, rows: Waiting[], today: string, at: Date): Promise<void> {
  const rhythm = rows.filter((row) => row.kind === "nudge" && row.nudgeType === "rhythm");
  if (rhythm.length > 0) {
    const ids = rhythm.map((row) => row.bubble.id);
    await redateAfterBreaks(db, you.id, today, ids);
    await db.query("update bubbles set day = greatest(day, $2::date), moved_at = $3 where id = any($1::uuid[])", [ids, today, at]);
  }
  for (const row of rows) {
    if (rhythm.includes(row)) continue;
    await db.query(
      `update bubble_members set state = $4 where bubble_id = $1 and user_id = $2 and friend_id is not distinct from $3::uuid
         and state = 'open'`,
      [row.bubble.id, you.id, row.friendId, row.kind === "promise" ? "missed" : "expired"],
    );
  }
}

// "Move to today": a rhythm nudge on today's board, re-dated now, after today started, so today never needs it answered
// (main spec F7). moved_at says when; a nudge's never touches its stars (Kept your word is for promises). One from
// before a break that has ended meanwhile gets the new stretch's due day with it.
export async function toToday(db: Db, userId: string, bubbleId: string, today: string, at: Date): Promise<void> {
  await redateAfterBreaks(db, userId, today, [bubbleId]);
  await db.query("update bubbles set day = $2, moved_at = $3 where id = $1", [bubbleId, today, at]);
}

// What a settled day did, for the check-in's answer.
export interface DaySettled {
  day: string;
  result: DayResult;
  pips: (PipChange & { friendId: string })[];
}

// Settles `day` (it has ended, every earlier day is settled, and nothing on it needs an answer any more, or what does
// is passed as `unanswered`, to settle as it stands). Writes its result, each friend's pips, and a lost streak. Again
// for a day already settled: nothing.
export async function settleDay(db: Db, you: You, day: string, today: string, unanswered: Waiting[]): Promise<DaySettled | null> {
  const already = await db.query("select 1 from settled_days where user_id = $1 and day = $2", [you.id, day]);
  if (already.rowCount !== 0) return null;
  const broken = await brokenOn(db, you, day);
  const did = await doneFor(db, you, day, day);
  const result = dayResult({ unanswered: unanswered.length, broken: broken.rowCount ?? 0, didSomething: did.size > 0 });
  const leftOpen =
    result === "missed"
      ? [
          ...unanswered.map((r) => ({ title: r.bubble.text, how: "unanswered" })),
          // A promise closed unanswered is broken too: it's listed once, as unanswered.
          ...[...new Set(broken.rows.filter((r) => !unanswered.some((u) => u.bubble.id === r.bubble_id)).map((r) => r.text))].map(
            (title) => ({ title, how: "broken" }),
          ),
        ]
      : [];
  // A day that never went through the check-in (no check_in_days row) has no finishing moment: it counts as shown.
  await db.query(
    `insert into settled_days (user_id, day, result, left_open, finish_seen_at)
     values ($1, $2, $3, $4, case when exists (select 1 from check_in_days where user_id = $1 and day = $2) then null else now() end)`,
    [you.id, day, result, JSON.stringify(leftOpen)],
  );
  // A break already made up when its day settles takes no pip (main spec F4 "Making it up").
  const pips = await settlePips(db, you, day, broken.rows.filter((r) => !r.made_up));
  await recordLoss(db, you, day);
  return { day, result, pips };
}

// What `day` comes to as it stands, if nothing more is answered (GET /check-in's standing; specs/008-stars-streak
// "Finishing the check-in"): once settled, the result it settled with; open while a row on it that needs an answer
// waits (`waiting`); else the result settling it would write now, by the same rule, so the sheet never says cleared for
// a day that settles missed.
export async function standingOf(db: Db, you: You, day: string, waiting: Waiting[]): Promise<DayResult | "open"> {
  const settled = await db.query<{ result: DayResult }>("select result from settled_days where user_id = $1 and day = $2", [you.id, day]);
  const result = settled.rows[0]?.result;
  if (result !== undefined) return result;
  if (waiting.some((r) => r.day === day && r.required)) return "open";
  return resultAsItStands(db, you, day);
}

// The result of `day` with nothing on it left unanswered: missed if a promise with a friend broke on it, else showed up
// if something was done for someone, else quiet.
export async function resultAsItStands(db: Db, you: You, day: string): Promise<DayResult> {
  const broken = (await brokenOn(db, you, day)).rowCount ?? 0;
  const did = (await doneFor(db, you, day, day)).size > 0;
  return dayResult({ unanswered: 0, broken, didSomething: did });
}

// Promises with a friend that broke on `day`. made_up: a make-up with them already kept ("Did it another day" for a
// later day, or Pick a new day kept first) on a day picked within 7 days of being made (main spec F4 "Making it up": a
// day from Another date… beyond them is a new promise with no pip back).
export function brokenOn(db: Db, you: You, day: string) {
  return db.query<{ bubble_id: string; friend_id: string; text: string; made_up: boolean }>(
    `select p.bubble_id, p.friend_id, b.text,
       exists (select 1 from bubbles m join bubble_members mp on mp.bubble_id = m.id
               where m.makes_up_for_bubble_id = b.id and m.deleted_at is null and mp.user_id = p.user_id
                 and mp.friend_id = p.friend_id and mp.state = 'done' and m.day <= ${daySql("m.created_at", "$3")} + 7) as made_up
     from bubble_members p join bubbles b on b.id = p.bubble_id
     where p.user_id = $1 and b.kind = 'promise' and b.day = $2 and p.state = 'missed' and p.friend_id is not null
       and b.deleted_at is null`,
    [you.id, day, you.timeZone],
  );
}

// When settling `day` ended a streak, it's kept for the lost sheet to show once (POST /streak/seen clears it).
async function recordLoss(db: Db, you: You, day: string): Promise<void> {
  const settled = await settledDays(db, you);
  const streak = streakOf(settled);
  if (streak.lastLost?.on !== day) return;
  await db.query("update users set streak_lost = $2 where id = $1", [
    you.id,
    JSON.stringify({ on: day, from: streak.lastLost.from, best: streak.best }),
  ]);
}

export async function settledDays(db: Db, you: You): Promise<Settled[]> {
  const found = await db.query<Settled>(
    "select day::text as day, result from settled_days where user_id = $1 order by day",
    [you.id],
  );
  return found.rows;
}
