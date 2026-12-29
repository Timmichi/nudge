// Nudge's own notifications (specs/012-reminders, spec 9; plan.md "API"), sent by the each-minute job after the pings,
// each once a Nudge day: the evening review and the due-today one at their times in Settings, the review only while you've
// opened the app in the last 3 days, and the flame's two. Each is marked for its day before it's sent (at most once: a phone
// Apple didn't take misses that day's), in one transaction with reading what it says, so an error reading leaves it for
// the next minute's run. One person's error is reported and the others go on. The real clock, as for pings.
import type pg from "pg";
import {
  dueDay,
  dueTodayNote,
  LAST_DAY_AT,
  lastDayNote,
  QUIET_AFTER_HOURS,
  reviewNote,
  SAVE_AT,
  saveNote,
  type Lines,
  type OwnNote,
  type WaitingFor,
} from "../../rules/notifications.js";
import { plainName } from "../../rules/friend-names.js";
import { localAt, momentOf, pingNudgeDay, remindsByDefault, type Ping } from "../../rules/reminders.js";
import { standsIn, stretchOf } from "../../rules/rhythm.js";
import { addDays } from "../../rules/today.js";
import { inTransaction } from "../../db.js";
import { firstNameShared, shortNameOf } from "../friends/friends.js";
import { lockYou } from "../nudges/answers.js";
import { openToday } from "../nudges/due-bubble.js";
import { rhythmFriends } from "../nudges/renew.js";
import { readBubbles, type Db, type YourBubble } from "../promises/read.js";
import { bubbleSentences } from "../promises/shape.js";
import { countFriends } from "../streak/count.js";
import { flameNow, lateOn } from "../streak/flame-now.js";
import type { Apns } from "./apns.js";
import { LATE_MINUTES, toPhones } from "./pings.js";

interface Person {
  id: string;
  timeZone: string;
  daysAhead: number;
  // The app opened in the last 3 days.
  opened: boolean;
  reviewOn: boolean;
  reviewAt: string;
  stillOpenOn: boolean;
  stillOpenAt: string;
  flameOn: boolean;
}

// One of the notifications for a person: when it's due, where its day is marked, and what it says, or null to send
// nothing.
interface Own {
  on: boolean;
  at: string;
  column: "review_sent_for" | "still_open_sent_for" | "last_day_sent_for" | "save_sent_for";
  id: string;
  note: (db: Db, person: Person, day: string, now: Date) => Promise<OwnNote | null>;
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

// Promises as a notification lists them: soonest first, those with no time last.
const linesOf = (promises: YourBubble[]): Lines | null =>
  nonEmpty([...promises].sort((a, b) => (a.time ?? "99").localeCompare(b.time ?? "99")).map((b) => bubbleSentences(b).shortSentence));

// Tomorrow's open promises, and who is due.
async function review(db: Db, person: Person, today: string): Promise<OwnNote | null> {
  const tomorrow = addDays(today, 1);
  const promises = await readBubbles(db, person.id, "p.state = 'open' and b.deleted_at is null and b.kind = 'promise' and b.day in ($2, $3)", [
    today,
    tomorrow,
  ]);
  const due = await dueOn(db, person.id, today, tomorrow, promises);
  return reviewNote(linesOf(promises.filter((b) => b.day === tomorrow)), nonEmpty(due));
}

// Whether a promise's own reminder speaks for it today: one came, or can still come (pings.ts sends none over an hour
// late).
function remindsToday({ reminder }: YourBubble, timeZone: string, today: string, now: Date): boolean {
  const canCome = (ping: Ping) => reminder?.on === true && momentOf(timeZone, ping).getTime() > now.getTime() - LATE_MINUTES * 60_000;
  return reminder?.pings.some((ping) => pingNudgeDay(ping) === today && (ping.sent || canCome(ping))) === true;
}

// Whether you turned a promise's reminder off. Nudge turns one off too, when a move leaves it no ping to come: one that
// starts off (no time of day) and that you had turned on. That one has no ping left, where yours keeps them.
const turnedOff = ({ reminder, time, partOfDay }: YourBubble): boolean =>
  reminder !== null &&
  !reminder.on &&
  reminder.byHand?.switch === true &&
  (remindsByDefault({ time, partOfDay }) || reminder.pings.some((ping) => !ping.sent));

// Today's open promises with no reminder of their own today, and whose "Catch up with Leo" is on Today on its due day. Not
// a friend who is already late, from a missed promise: a call isn't enough for them, and the flame's two are about them.
async function dueToday(db: Db, person: Person, today: string, now: Date): Promise<OwnNote | null> {
  const open = await readBubbles(db, person.id, "p.state = 'open' and b.deleted_at is null and b.kind in ('promise', 'nudge') and b.day <= $2", [
    today,
  ]);
  const board = openToday(open, today);
  const promises = board.filter((b) => b.kind === "promise" && b.day === today && !turnedOff(b) && !remindsToday(b, person.timeZone, today, now));
  const due = board.filter((b) => b.kind === "nudge" && b.nudgeType === "rhythm" && b.dueOn === today);
  const late = new Set(lateOn(await countFriends(db, person.id, today), today).map((l) => l.friendId));
  const names = nonEmpty(due.flatMap((b) => friendsOf(b).flatMap((f) => (late.has(f.id) ? [] : [plainName(f.shortName)]))));
  return dueTodayNote(linesOf(promises), names);
}

// A flame note for the day someone is `daysLate` days late, about everyone late by that or more, while the flame is still
// there to keep: on the second day it goes out tomorrow, and it's only still there on the third while it can be saved, so
// anyone on their third needs catching up with too. Counted
// for Today's day, Next day's pretend days (staging) included, as every other count of the flame is.
const flameNote =
  (daysLate: number, write: (late: WaitingFor, days: number) => OwnNote): Own["note"] =>
  async (db, person, day) => {
    const flame = await flameNow(db, person.id, addDays(day, person.daysAhead));
    if (flame.flame !== "paused" || flame.days === 0 || !flame.late.some((l) => l.daysLate === daysLate)) return null;
    const named = (promised: boolean) =>
      namesOf(
        db,
        person.id,
        flame.late.filter((l) => l.daysLate >= daysLate && flame.promiseOpen.includes(l.friendId) === promised).map((l) => l.friendId),
      );
    return write({ catchUp: await named(false), promised: await named(true) }, flame.days);
  };

const ownOf = (person: Person): Own[] => [
  { on: person.opened && person.reviewOn, at: person.reviewAt, column: "review_sent_for", id: "review", note: review },
  { on: person.stillOpenOn, at: person.stillOpenAt, column: "still_open_sent_for", id: "due-today", note: dueToday },
  { on: person.flameOn, at: LAST_DAY_AT, column: "last_day_sent_for", id: "last-day", note: flameNote(2, lastDayNote) },
  { on: person.flameOn, at: SAVE_AT, column: "save_sent_for", id: "save", note: flameNote(3, saveNote) },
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
    `select u.id, u.time_zone as "timeZone", u.days_ahead as "daysAhead",
            coalesce(u.opened_at > $1::timestamptz - make_interval(hours => $2), false) as opened,
            u.review_on as "reviewOn", to_char(u.review_at, 'HH24:MI') as "reviewAt",
            u.still_open_on as "stillOpenOn", to_char(u.still_open_at, 'HH24:MI') as "stillOpenAt",
            u.check_in_warning_on as "flameOn"
     from users u
     where (u.review_on or u.still_open_on or u.check_in_warning_on) and exists (select 1 from devices d where d.user_id = u.id)`,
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
        const note = await inTransaction(pool, async (db) => {
          // Before the mark, as everything that counts the flame takes it first.
          await lockYou(db, person.id);
          return (await mark(db, person, own.column, day)) ? own.note(db, person, day, now) : null;
        });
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
