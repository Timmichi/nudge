// Nudge's own notifications (specs/012-reminders, spec 9; plan.md "API"), sent by the each-minute job after the pings:
// the evening review and the 6 PM still-open one, each at its time in Settings, once a Nudge day, only while you've
// opened the app in the last 3 days; and the check-in warning, about an hour before a check-in closes, whenever you
// last opened. Each is marked for its day before it's sent (at most once: a phone Apple didn't
// take misses that day's). The real clock, never Next day's pretend days, as for pings.
import type pg from "pg";
import { todayFor } from "../../rules/day.js";
import {
  checkInNote,
  dueDay,
  QUIET_AFTER_HOURS,
  reviewNote,
  stillOpenNote,
  type Named,
  type OwnNote,
} from "../../rules/notifications.js";
import { localAt } from "../../rules/reminders.js";
import { addDays } from "../../rules/today.js";
import { todayRows, waitingRows } from "../checkin/settle.js";
import { readBubbles, type YourBubble } from "../promises/read.js";
import type { Apns } from "./apns.js";
import { toPhones } from "./pings.js";

interface Person {
  id: string;
  timeZone: string;
  reviewOn: boolean;
  reviewAt: string;
  stillOpenOn: boolean;
  stillOpenAt: string;
}

// A bubble as a notification names it: its title and the first friend still open on it.
const namedOf = (bubble: YourBubble): Named => ({
  text: bubble.text,
  friend: bubble.rows.find((r) => r.state === "open" && r.friend !== null)?.friend?.shortName ?? null,
});

// Rows of the same bubble (one per friend) named once.
const perBubble = (rows: { bubble: YourBubble }[]): Named[] =>
  [...new Map(rows.map((r) => [r.bubble.id, r.bubble])).values()].map(namedOf);

const nonEmpty = <T>(list: T[]): [T, ...T[]] | null => {
  const [first, ...rest] = list;
  return first === undefined ? null : [first, ...rest];
};

// Marks `column` (review_sent_for or still_open_sent_for) for `day`; false when it already was (another run, or
// earlier this hour).
async function mark(pool: pg.Pool, person: Person, column: "review_sent_for" | "still_open_sent_for", day: string) {
  const marked = await pool.query(
    `update users set ${column} = $2 where id = $1 and ${column} is distinct from $2::date returning id`,
    [person.id, day],
  );
  return marked.rowCount === 1;
}

// Tomorrow's open promises, soonest first (those with no time last).
async function tomorrowOf(pool: pg.Pool, person: Person, today: string): Promise<Named[]> {
  const found = await readBubbles(pool, person.id, "p.state = 'open' and b.deleted_at is null and b.kind = 'promise' and b.day = $2", [
    addDays(today, 1),
  ]);
  return found.sort((a, b) => (a.time ?? "99").localeCompare(b.time ?? "99")).map(namedOf);
}

// What on Today still needs an answer today, one per bubble, in Today's order of days.
async function openTodayOf(pool: pg.Pool, person: Person, today: string): Promise<Named[]> {
  return perBubble((await todayRows(pool, person, today)).filter((r) => r.required));
}

// One run: each person whose review or still-open time is in the last hour, not yet sent today. Answers how many were
// sent, and why any phone failed.
export async function sendOwnNotes(pool: pg.Pool, apns: Apns, now: Date): Promise<{ sent: number; failed: string[] }> {
  const people = await pool.query<Person>(
    `select u.id, u.time_zone as "timeZone", u.review_on as "reviewOn", to_char(u.review_at, 'HH24:MI') as "reviewAt",
            u.still_open_on as "stillOpenOn", to_char(u.still_open_at, 'HH24:MI') as "stillOpenAt"
     from users u
     where (u.review_on or u.still_open_on) and u.opened_at > $1::timestamptz - make_interval(hours => $2)
       and exists (select 1 from devices d where d.user_id = u.id)`,
    [now, QUIET_AFTER_HOURS],
  );
  let sent = 0;
  const failed: string[] = [];
  const send = async (person: { id: string }, note: OwnNote, id: string) => {
    const result = await toPhones(pool, apns, person.id, note, id);
    if (result.took) sent += 1;
    failed.push(...result.failed);
  };
  for (const person of people.rows) {
    const local = localAt(person.timeZone, now);
    const reviewDay = person.reviewOn ? dueDay(person.reviewAt, local) : null;
    if (reviewDay !== null && (await mark(pool, person, "review_sent_for", reviewDay))) {
      // None with nothing tomorrow (tasks S7).
      const tomorrow = nonEmpty(await tomorrowOf(pool, person, reviewDay));
      if (tomorrow !== null) await send(person, reviewNote(tomorrow), `review:${reviewDay}`);
    }
    const openDay = person.stillOpenOn ? dueDay(person.stillOpenAt, local) : null;
    if (openDay !== null && (await mark(pool, person, "still_open_sent_for", openDay))) {
      const open = nonEmpty(await openTodayOf(pool, person, openDay));
      if (open !== null) await send(person, stillOpenNote(open), `still-open:${openDay}`);
    }
  }
  // "Check-in closes at 8:40 PM" (spec 9): each check-in closing within the hour, not settled, not warned yet. Each is
  // marked just before its own is sent, so it goes once, and an error for one leaves the rest to the next run.
  const closing = await pool.query<{ id: string; userId: string; timeZone: string; day: string; closesAt: Date }>(
    `select d.id, d.user_id as "userId", u.time_zone as "timeZone", d.day::text as day, d.closes_at as "closesAt"
     from check_in_days d join users u on u.id = d.user_id
     where u.check_in_warning_on and d.warned_at is null and d.settled_at is null
       and d.closes_at > $1 and d.closes_at <= $1::timestamptz + interval '1 hour'
       and exists (select 1 from devices v where v.user_id = u.id)`,
    [now],
  );
  for (const day of closing.rows) {
    const marked = await pool.query("update check_in_days set warned_at = $2 where id = $1 and warned_at is null", [day.id, now]);
    if (marked.rowCount !== 1) continue;
    const you = { id: day.userId, timeZone: day.timeZone };
    const rows = (await waitingRows(pool, you, todayFor(you, now).date)).filter((r) => r.day === day.day);
    const left = nonEmpty(perBubble(rows));
    if (left !== null) await send(you, checkInNote(localAt(day.timeZone, day.closesAt).time, day.day, left), day.id);
  }
  return { sent, failed };
}
