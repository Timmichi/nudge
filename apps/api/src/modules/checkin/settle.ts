// Settling a day (nudge-rebuild-spec F7 "Settling a day"; specs/008-stars-streak "Settling"): its result for the
// streak, each friend's pips, and a lost streak to show once. The hourly job, Next day, the check-in's reads and its
// Submit all settle through here, inside one transaction per person that holds their 'keep:' lock. Every query is by
// your own account id.
import { dayAt, daySql } from "../../rules/day.js";
import { dayEndsAt, needsAnswer, type WaitingRow } from "../../rules/checkin.js";
import type { PipChange } from "../../rules/pips.js";
import { dayResult, streakOf, type DayResult, type Settled } from "../../rules/streak.js";
import { addDays } from "../../rules/today.js";
import { nudgeHidden } from "../../rules/nudges.js";
import { readBubbles, type Db, type YourBubble } from "../promises/read.js";

export interface You {
  id: string;
  timeZone: string;
}

// One open thing waiting for a day's check-in, for one friend (null: a promise to yourself).
export interface Waiting extends WaitingRow {
  day: string;
  bubble: YourBubble;
  required: boolean;
}

// Your open rows from days before `today`, by day, oldest first: promises from their day; nudges from their day (a
// just-in-time nudge with no day from the day it was made). A nudge hidden on its day (a break, birthday nudges off)
// is on no board, so it waits for nothing.
export async function waitingRows(db: Db, you: You, today: string): Promise<Waiting[]> {
  const day = `coalesce(b.day, ${daySql("b.created_at", "$3")})`;
  const bubbles = await readBubbles(
    db,
    you.id,
    `p.state = 'open' and b.deleted_at is null and b.kind in ('promise', 'nudge') and ${day} < $2`,
    [today, you.timeZone],
  );
  const rows: Waiting[] = [];
  for (const bubble of bubbles) {
    const on = bubble.day ?? dayAt(you.timeZone, bubble.createdAt).date;
    const started = dayEndsAt(you.timeZone, addDays(on, -1));
    for (const row of bubble.rows) {
      if (row.state !== "open") continue;
      if (bubble.kind === "nudge" && row.friend !== null && nudgeHidden(row.friend, bubble.nudgeType, on)) continue;
      const waiting = { kind: bubble.kind as "promise" | "nudge", nudgeType: bubble.nudgeType, friendId: row.friend?.id ?? null, createdAt: bubble.createdAt };
      rows.push({ ...waiting, day: on, bubble, required: needsAnswer(waiting, started) });
    }
  }
  return rows.sort((a, b) => a.day.localeCompare(b.day));
}

// Open rows settle as they stand when their check-in closes or is submitted: a promise is broken (missed), a
// just-in-time or birthday nudge is gone (expired), a rhythm nudge stays on Today, overdue (its board is today's).
export async function closeRows(db: Db, you: You, rows: Waiting[], today: string): Promise<void> {
  for (const row of rows) {
    if (row.kind === "nudge" && row.nudgeType === "rhythm") {
      await db.query("update bubbles set day = $2 where id = $1", [row.bubble.id, today]);
      continue;
    }
    await db.query(
      `update bubble_members set state = $4 where bubble_id = $1 and user_id = $2 and friend_id is not distinct from $3::uuid
         and state = 'open'`,
      [row.bubble.id, you.id, row.friendId, row.kind === "promise" ? "missed" : "expired"],
    );
  }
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
  const broken = await db.query<{ bubble_id: string; friend_id: string; text: string }>(
    `select p.bubble_id, p.friend_id, b.text from bubble_members p join bubbles b on b.id = p.bubble_id
     where p.user_id = $1 and b.kind = 'promise' and b.day = $2 and p.state = 'missed' and p.friend_id is not null
       and b.deleted_at is null`,
    [you.id, day],
  );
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
  await db.query("insert into settled_days (user_id, day, result, left_open) values ($1, $2, $3, $4)", [
    you.id,
    day,
    result,
    JSON.stringify(leftOpen),
  ]);
  const pips: DaySettled["pips"] = [];
  await recordLoss(db, you, day);
  return { day, result, pips };
}

// Your friends something was done for on `from` to `to` (a done, "We caught up", "I went anyway"), with the days.
async function doneFor(db: Db, you: You, from: string, to: string): Promise<Map<string, Set<string>>> {
  const rows = await db.query<{ friend_id: string; done_on: string }>(
    `select distinct p.friend_id, p.done_on::text as done_on from bubble_members p join bubbles b on b.id = p.bubble_id
     where p.user_id = $1 and p.friend_id is not null and p.done_on between $2 and $3
       and p.state in ('done', 'friend_cancelled') and b.deleted_at is null`,
    [you.id, from, to],
  );
  const days = new Map<string, Set<string>>();
  for (const r of rows.rows) days.set(r.friend_id, (days.get(r.friend_id) ?? new Set()).add(r.done_on));
  return days;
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
