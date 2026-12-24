// Changing a repeating reminder (specs/016-repeats, 7): the rule changes, and with it every reminder of it still open
// from today on. Finished ones keep what they said, and one you deleted stays deleted. A repeating promise's is in
// change-promise.ts.
import { isDeepStrictEqual } from "node:util";
import type pg from "pg";
import { inTransaction } from "../../db.js";
import { todayFor } from "../../rules/day.js";
import { allToCome } from "../../rules/reminders.js";
import { datesBetween, nextDate, pingsOn, startingFrom, type Remind, type Repeat } from "../../rules/repeats.js";
import { allYourFriends } from "../promises/store.js";
import { addPings, type Db } from "../reminders/store.js";
import { changePromises } from "./change-promise.js";
import { byId, makeDates, oneAtATime, type Person, type Regular } from "./dates.js";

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

export function changeRegular(pool: pg.Pool, person: Person, now: Date, id: string, sent: RegularChange): Promise<ChangedRegular> {
  const today = todayFor(person, now).date;
  return inTransaction(pool, async (db) => {
    await oneAtATime(db, person.id);
    const before = await byId(db, person.id, id, today);
    if (before === null || before.endedAt !== null) return { status: "not_found" };
    if (before.countsAs !== null) {
      const changed = await changePromises(db, person, now, today, before, sent);
      return changed === "changed" ? { status: changed, regular: await reread(db, person.id, id, today) } : { status: changed };
    }
    const friendIds = sent.friendId == null ? [] : [sent.friendId];
    // The friend it has now too, so it can't change while they're in Recently deleted; locked before its reminders, the
    // order deleting a friend takes them in.
    if (!(await allYourFriends(db, person.id, [...before.friendIds, ...friendIds]))) return { status: "not_found" };
    const time = sent.time === undefined ? before.time : sent.time;
    const remind: Remind = { ...before.remind, ...sent.remind, time };
    const remade = sent.repeat !== undefined && !isDeepStrictEqual(sent.repeat, before.repeat);
    const repeat = sent.repeat ?? before.repeat;
    // A new repeat's dates are made again from today, or from tomorrow when it's too late for today's.
    let madeThrough = before.madeThrough;
    if (remade) {
      if (repeat.startsOn < today && repeat.startsOn !== before.repeat.startsOn) return { status: "past_day" };
      const starting = (await hasTodays(db, id, today)) ? repeat : startingFrom(repeat, remind, person.timeZone, today, now);
      if (starting === null || nextDate(starting, today) === null) return { status: "bad_request" };
      madeThrough = starting.startsOn === repeat.startsOn ? null : today;
    }
    await db.query(
      `update regulars set text = coalesce($2, text), details = coalesce($3, details), time = $4, remind_on = $5, pings = $6,
         every = $7, interval = $8, weekdays = $9, month_day = $10, starts_on = $11, ends_on = $12,
         made_through = $13
       where id = $1`,
      [id, sent.text ?? null, sent.details ?? null, time, remind.on, remind.pings === null ? null : JSON.stringify(remind.pings), ...repeatColumns(repeat), madeThrough],
    );
    if (sent.friendId !== undefined) {
      await db.query("delete from regular_friends where regular_id = $1", [id]);
      await db.query("insert into regular_friends (regular_id, user_id, friend_id) select $1, $2, f from unnest($3::uuid[]) as f", [id, person.id, friendIds]);
    }
    const open = await openDates(db, id, today);
    const kept = remade ? await keepNamed(db, id, open, repeat, today) : open;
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
    return { status: "changed", regular: await reread(db, person.id, id, today) };
  });
}

async function reread(db: Db, userId: string, id: string, today: string): Promise<Regular> {
  const regular = await byId(db, userId, id, today);
  if (regular === null) throw new Error("a repeat just changed can't be read");
  return regular;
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

// Whether today already has its reminder, done or not: the one made for today, unless you moved it away, or one you
// moved here.
async function hasTodays(db: Db, id: string, today: string): Promise<boolean> {
  const todays = await db.query("select 1 from reminders where regular_id = $1 and day = $2", [id, today]);
  return todays.rows.length > 0;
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

// The open ones that stay under a new repeat: those on its dates, and any you moved, unless it now ends before them. The
// others go for good. One you moved onto a day it now names becomes that date's, so its old date can be made again; of
// two on one day, only the first does.
async function keepNamed(db: Db, id: string, open: OpenDate[], repeat: Repeat, today: string): Promise<OpenDate[]> {
  const days = open.map((date) => date.day).sort();
  const named = new Set(datesBetween(repeat, days[0] ?? today, days.at(-1) ?? today));
  const ended = (day: string) => repeat.endsOn !== null && day > repeat.endsOn;
  const stays = (date: OpenDate) => (date.day === date.regularDay ? named.has(date.day) : !(ended(date.day) && ended(date.regularDay)));
  await db.query("delete from reminders where id = any($1::uuid[])", [open.filter((date) => !stays(date)).map((date) => date.id)]);
  const kept = open.filter(stays);
  await db.query(
    `update reminders set regular_day = day where id in (
       select distinct on (r.day) r.id from reminders r where r.id = any($1::uuid[]) and r.day <> r.regular_day
         and not exists (select 1 from reminders other where other.regular_id = $2 and other.regular_day = r.day)
       order by r.day, r.regular_day)`,
    [kept.filter((date) => named.has(date.day)).map((date) => date.id), id],
  );
  return kept;
}
