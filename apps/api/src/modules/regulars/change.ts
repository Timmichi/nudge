// Changing a repeating reminder (specs/016-repeats, 7): the rule changes, and with it every reminder of it still open
// from today on. Finished ones keep what they said, and one you deleted stays deleted.
import { isDeepStrictEqual } from "node:util";
import type pg from "pg";
import { inTransaction } from "../../db.js";
import { todayFor } from "../../rules/day.js";
import { allToCome } from "../../rules/reminders.js";
import { datesBetween, nextDate, pingsOn, startingFrom, type Remind, type Repeat } from "../../rules/repeats.js";
import { addDays } from "../../rules/today.js";
import { isFriendId } from "../friends/friends.js";
import { allYourFriends } from "../promises/store.js";
import { addPings, type Db } from "../reminders/store.js";
import { DAYS_AHEAD, makeDates, oneAtATime, regularFrom, REGULARS, type Person, type Regular, type Row } from "./dates.js";

// Only the fields sent change.
export interface RegularChange {
  // null: Just me.
  friendId?: string | null | undefined;
  text?: string | undefined;
  details?: string | undefined;
  // null: any time.
  time?: string | null | undefined;
  repeat?: Repeat | undefined;
  remind?: Omit<Remind, "time"> | undefined;
}

// past_day: moved to start before today. bad_request: the new repeat has no date from today on.
export type ChangedRegular = { status: "changed"; regular: Regular } | { status: "not_found" | "past_day" | "bad_request" };

async function byId(db: Db, userId: string, id: string, today: string): Promise<Regular | null> {
  if (!isFriendId(id)) return null;
  const found = await db.query<Row>(`${REGULARS} and g.id = $3 and g.ended_at is null and g.makes = 'reminder'`, [userId, today, id]);
  return found.rows[0] === undefined ? null : regularFrom(found.rows[0]);
}

export function changeRegular(pool: pg.Pool, person: Person, now: Date, id: string, sent: RegularChange): Promise<ChangedRegular> {
  const today = todayFor(person, now).date;
  return inTransaction(pool, async (db) => {
    await oneAtATime(db, person.id);
    const before = await byId(db, person.id, id, today);
    if (before === null) return { status: "not_found" };
    const friendIds = sent.friendId == null ? [] : [sent.friendId];
    if (!(await allYourFriends(db, person.id, friendIds))) return { status: "not_found" };
    const time = sent.time === undefined ? before.time : sent.time;
    const remind: Remind = { ...before.remind, ...sent.remind, time };
    const remade = sent.repeat !== undefined && !isDeepStrictEqual(sent.repeat, before.repeat);
    let repeat = before.repeat;
    if (sent.repeat !== undefined && remade) {
      if (sent.repeat.startsOn < today && sent.repeat.startsOn !== before.repeat.startsOn) return { status: "past_day" };
      const starting = await startOf(db, id, sent.repeat, remind, person.timeZone, today, now);
      if (starting === null) return { status: "bad_request" };
      repeat = starting;
    }
    // A new repeat's dates are worked out again from today (makeDates).
    await db.query(
      `update regulars set text = coalesce($2, text), details = coalesce($3, details), time = $4, remind_on = $5, pings = $6,
         every = $7, interval = $8, weekdays = $9, month_day = $10, starts_on = $11, ends_on = $12,
         made_through = case when $13 then null else made_through end
       where id = $1`,
      [id, sent.text ?? null, sent.details ?? null, time, remind.on, remind.pings === null ? null : JSON.stringify(remind.pings), ...repeatColumns(repeat), remade],
    );
    if (sent.friendId !== undefined) {
      await db.query("delete from regular_friends where regular_id = $1", [id]);
      await db.query("insert into regular_friends (regular_id, user_id, friend_id) select $1, $2, f from unnest($3::uuid[]) as f", [id, person.id, friendIds]);
    }
    const open = await openDates(db, id, today);
    const kept = remade ? await keepNamed(db, open, repeat, today) : open;
    await db.query(
      `update reminders set what = coalesce($2, what), details = coalesce($3, details),
         friend_id = case when $4 then $5::uuid else friend_id end, undo = undo || '{"ended": true}'
       where id = any($1::uuid[])`,
      [kept.map((date) => date.id), sent.text ?? null, sent.details ?? null, sent.friendId !== undefined, sent.friendId ?? null],
    );
    if (!isDeepStrictEqual(remind, before.remind)) {
      await db.query("delete from reminder_pings where reminder_id = any($1::uuid[]) and sent_at is null", [kept.map((date) => date.id)]);
      for (const date of kept) {
        await addPings(db, date.id, pingsOn(date.day, remind).filter((ping) => allToCome(person.timeZone, [ping], now)));
      }
    }
    await makeDates(db, person, today, now);
    const regular = await byId(db, person.id, id, today);
    if (regular === null) throw new Error("a repeat just changed can't be read");
    return { status: "changed", regular };
  });
}

// `every` to `ends_on`, in that order, as `regulars` keeps a repeat.
export const repeatColumns = (repeat: Repeat) => [
  repeat.every,
  repeat.every === "week" ? repeat.interval : 1,
  repeat.every === "week" ? repeat.weekdays : null,
  repeat.every === "month" ? repeat.monthDay : null,
  repeat.startsOn,
  repeat.endsOn,
];

// A new repeat as it is saved: as a new rule's (startingFrom), unless today already has its reminder, done or not.
// null when it names no date from today on.
async function startOf(db: Db, id: string, repeat: Repeat, remind: Remind, timeZone: string, today: string, now: Date): Promise<Repeat | null> {
  const todays = await db.query("select 1 from reminders where regular_id = $1 and regular_day = $2", [id, today]);
  if (todays.rowCount === 0) return startingFrom(repeat, remind, timeZone, today, now);
  return nextDate(repeat, today) === null ? null : repeat;
}

interface OpenDate {
  id: string;
  // Its day now, and the repeat's date it was made for.
  day: string;
  regularDay: string;
}

// Its reminders still to do, from today on, locked for the change.
async function openDates(db: Db, id: string, today: string): Promise<OpenDate[]> {
  const found = await db.query<OpenDate>(
    `select id, day::text as day, regular_day::text as "regularDay" from reminders
     where regular_id = $1 and day >= $2::date and done_at is null and deleted_at is null order by regular_day for update`,
    [id, today],
  );
  return found.rows;
}

// The open ones a new repeat still names; the others go for good, and so does one you moved onto a day it now names.
async function keepNamed(db: Db, open: OpenDate[], repeat: Repeat, today: string): Promise<OpenDate[]> {
  const days = open.flatMap((date) => [date.day, date.regularDay]).sort();
  const named = new Set(datesBetween(repeat, days[0] ?? today, days.at(-1) ?? addDays(today, DAYS_AHEAD)));
  const stays = (date: OpenDate) => named.has(date.regularDay) && (date.day === date.regularDay || !named.has(date.day));
  await db.query("delete from reminders where id = any($1::uuid[])", [open.filter((date) => !stays(date)).map((date) => date.id)]);
  return open.filter(stays);
}
