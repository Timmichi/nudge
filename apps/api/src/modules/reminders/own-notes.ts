// Nudge's own notifications (specs/012-reminders, spec 9; plan.md "API"), sent by the each-minute job after the pings,
// each once a Nudge day at its time in Settings, only while you've opened the app in the last 3 days: the evening review
// and the due-today one. Each is marked for its day before it's sent (at most once: a phone Apple didn't take misses
// that day's), in one transaction with reading what it says, so an error reading leaves it for the next minute's run.
// One person's error is reported and the others go on. The real clock, as for pings.
import type pg from "pg";
import { dueDay, dueTodayNote, QUIET_AFTER_HOURS, reviewNote, type Lines, type OwnNote } from "../../rules/notifications.js";
import { plainName } from "../../rules/friend-names.js";
import { localAt } from "../../rules/reminders.js";
import { standsIn, stretchOf } from "../../rules/rhythm.js";
import { addDays } from "../../rules/today.js";
import { inTransaction } from "../../db.js";
import { firstNameShared, shortNameOf } from "../friends/friends.js";
import { openToday } from "../nudges/due-bubble.js";
import { rhythmFriends } from "../nudges/renew.js";
import { readBubbles, type Db, type YourBubble } from "../promises/read.js";
import { bubbleSentences } from "../promises/shape.js";
import { countFriends } from "../streak/count.js";
import { lateOn } from "../streak/flame-now.js";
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

// One of the notifications for a person: when it's due, where its day is marked, and what it says, or null to send
// nothing.
interface Own {
  on: boolean;
  at: string;
  column: "review_sent_for" | "still_open_sent_for";
  id: string;
  note: (db: Db, person: Person, day: string) => Promise<OwnNote | null>;
}

const nonEmpty = (list: string[]): Lines | null => {
  const [first, ...rest] = list;
  return first === undefined ? null : [first, ...rest];
};

const friendsOf = (bubble: YourBubble) => bubble.rows.flatMap((r) => (r.state === "open" && r.friend !== null ? [r.friend] : []));

// The names of `friendIds` as a sentence says them, in that order.
async function namesOf(db: Db, userId: string, friendIds: string[]): Promise<string[]> {
  const rows = await db.query<{ first_name: string; last_name: string | null; shared: boolean }>(
    `select f.first_name, f.last_name, ${firstNameShared("f")} as shared from friends f
     where f.user_id = $1 and f.id = any($2::uuid[]) order by array_position($2::uuid[], f.id)`,
    [userId, friendIds],
  );
  return rows.rows.map((f) => plainName(shortNameOf({ firstName: f.first_name, lastName: f.last_name }, f.shared)));
}

// Who is due `tomorrow`, by name. Not a friend with one of `promises` (open, today's and tomorrow's), which stands in.
async function dueOn(db: Db, userId: string, today: string, tomorrow: string, promises: YourBubble[]): Promise<string[]> {
  const rows = await db.query<{ id: string }>(
    "select id from friends where user_id = $1 and deleted_at is null and rhythm_days is not null order by first_name, id",
    [userId],
  );
  const friends = await rhythmFriends(db, userId, rows.rows.map((r) => r.id));
  const promised = (id: string) =>
    promises.some((p) => p.day !== null && standsIn(tomorrow, p.day, today) && friendsOf(p).some((f) => f.id === id));
  const due = rows.rows.filter(({ id }) => {
    const friend = friends.get(id);
    return friend !== undefined && stretchOf(friend, today)?.dueOn === tomorrow && !promised(id);
  });
  return namesOf(db, userId, due.map((r) => r.id));
}

// Tomorrow's open promises, soonest first (those with no time last), and who is due.
async function review(db: Db, person: Person, today: string): Promise<OwnNote | null> {
  const tomorrow = addDays(today, 1);
  const promises = await readBubbles(db, person.id, "p.state = 'open' and b.deleted_at is null and b.kind = 'promise' and b.day in ($2, $3)", [
    today,
    tomorrow,
  ]);
  const listed = promises.filter((b) => b.day === tomorrow).sort((a, b) => (a.time ?? "99").localeCompare(b.time ?? "99"));
  const due = await dueOn(db, person.id, today, tomorrow, promises);
  return reviewNote(nonEmpty(listed.map((b) => bubbleSentences(b).shortSentence)), nonEmpty(due));
}

// Whose "Catch up with Leo" is on Today on its due day. Not a friend who is already late, from a missed promise: a call
// isn't enough for them.
async function dueToday(db: Db, person: Person, today: string): Promise<OwnNote | null> {
  const open = await readBubbles(db, person.id, "p.state = 'open' and b.deleted_at is null and b.kind in ('promise', 'nudge') and b.day <= $2", [
    today,
  ]);
  const due = openToday(open, today).filter((b) => b.kind === "nudge" && b.nudgeType === "rhythm" && b.dueOn === today);
  const late = new Set(lateOn(await countFriends(db, person.id, today), today).map((l) => l.friendId));
  const names = nonEmpty(due.flatMap((b) => friendsOf(b).flatMap((f) => (late.has(f.id) ? [] : [plainName(f.shortName)]))));
  return names === null ? null : dueTodayNote(names);
}

const ownOf = (person: Person): Own[] => [
  { on: person.reviewOn, at: person.reviewAt, column: "review_sent_for", id: "review", note: review },
  { on: person.stillOpenOn, at: person.stillOpenAt, column: "still_open_sent_for", id: "due-today", note: dueToday },
];

// Marks `column` for `day`; false when it already was (another run, or earlier this hour).
async function mark(db: Db, person: Person, column: Own["column"], day: string): Promise<boolean> {
  const marked = await db.query(
    `update users set ${column} = $2 where id = $1 and ${column} is distinct from $2::date returning id`,
    [person.id, day],
  );
  return marked.rowCount === 1;
}

// One run: each person with one of these due in the last hour, not yet sent today. Answers how many were sent, and why
// any phone failed; `report` hears of each person's error (a database blip), and the run goes on.
export async function sendOwnNotes(
  pool: pg.Pool,
  apns: Apns,
  now: Date,
  report: (error: unknown, userId: string) => void,
): Promise<{ sent: number; failed: string[] }> {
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
  for (const person of people.rows) {
    try {
      const local = localAt(person.timeZone, now);
      for (const own of ownOf(person)) {
        const day = own.on ? dueDay(own.at, local) : null;
        if (day === null) continue;
        const note = await inTransaction(pool, async (db) => ((await mark(db, person, own.column, day)) ? own.note(db, person, day) : null));
        if (note === null) continue;
        const result = await toPhones(pool, apns, person.id, note, `${own.id}:${day}`);
        if (result.took) sent += 1;
        failed.push(...result.failed);
      }
    } catch (error) {
      report(error, person.id);
    }
  }
  return { sent, failed };
}
