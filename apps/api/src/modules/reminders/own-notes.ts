// Nudge's own notifications (specs/012-reminders, spec 9; plan.md "API"), sent by the each-minute job after the pings:
// the evening review and the 6 PM still-open one, each at its time in Settings, once a Nudge day, only while you've
// opened the app in the last 3 days. Each is marked for its day before it's sent (at most once: a phone Apple didn't
// take misses that day's). The real clock, never Next day's pretend days, as for pings.
import type pg from "pg";
import { todayFor } from "../../rules/day.js";
import { inTheHourAfter, QUIET_AFTER_HOURS, reviewNote, stillOpenNote, type Named } from "../../rules/notifications.js";
import { localAt } from "../../rules/reminders.js";
import { addDays } from "../../rules/today.js";
import { todayRows } from "../checkin/settle.js";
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
  const rows = (await todayRows(pool, person, today)).filter((r) => r.required);
  const bubbles = [...new Map(rows.map((r) => [r.bubble.id, r.bubble])).values()];
  return bubbles.map(namedOf);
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
  const send = async (person: Person, note: { title: string; body: string; open: "today" | "tomorrow" }, id: string) => {
    const result = await toPhones(pool, apns, person.id, note, id);
    if (result.took) sent += 1;
    failed.push(...result.failed);
  };
  for (const person of people.rows) {
    const today = todayFor(person, now).date;
    const { time } = localAt(person.timeZone, now);
    if (person.reviewOn && inTheHourAfter(person.reviewAt, time) && (await mark(pool, person, "review_sent_for", today))) {
      // None with nothing tomorrow (tasks S7).
      const tomorrow = nonEmpty(await tomorrowOf(pool, person, today));
      if (tomorrow !== null) await send(person, reviewNote(tomorrow), `review:${today}`);
    }
    if (person.stillOpenOn && inTheHourAfter(person.stillOpenAt, time) && (await mark(pool, person, "still_open_sent_for", today))) {
      const open = nonEmpty(await openTodayOf(pool, person, today));
      if (open !== null) await send(person, stillOpenNote(open), `still-open:${today}`);
    }
  }
  return { sent, failed };
}
