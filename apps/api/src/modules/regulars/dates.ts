// The dates of repeats (specs/016-repeats, plan.md): a rule makes one reminder for each date it names, up to 7 days
// ahead, when it is saved (store.ts) and then by the nightly job. Every query is by your own user_id.
import type pg from "pg";
import { inTransaction } from "../../db.js";
import { todayFor } from "../../rules/day.js";
import { allToCome } from "../../rules/reminders.js";
import { datesBetween, pingsOn, type Remind, type Repeat, type RulePing } from "../../rules/repeats.js";
import { addDays } from "../../rules/today.js";
import { isFriendId } from "../friends/friends.js";
import { allYourFriends } from "../promises/store.js";
import { addPings, type Db } from "../reminders/store.js";
import { repeatOf, type SentRepeat } from "./shape.js";

// Whose rules they are, and what their today is worked out from.
export interface Person {
  id: string;
  timeZone: string;
  daysAhead: number;
}

export interface Regular {
  id: string;
  friendIds: string[];
  text: string;
  details: string;
  time: string | null;
  repeat: Repeat;
  remind: Remind;
  // The last day its dates are made up to; null before any.
  madeThrough: string | null;
  endedAt: Date | null;
  // The days its reminders are on now, from today on, soonest first, none in Recently deleted.
  dates: { day: string; done: boolean }[];
  // The dates from today on it won't make again: each already made, wherever it is now and also when deleted.
  made: string[];
  // How its last 7 dates went: those whose day has ended, and today's once it's done. One you moved counts on the day it
  // is on now, and one you deleted doesn't count.
  recent: { done: number; of: number };
}

const DAYS_AHEAD = 7;

export interface Row {
  id: string;
  friend_ids: string[];
  text: string;
  details: string;
  time: string | null;
  every: SentRepeat["every"];
  interval: number;
  weekdays: number[] | null;
  month_day: number | null;
  starts_on: string;
  ends_on: string | null;
  remind_on: boolean;
  pings: RulePing[] | null;
  made_through: string | null;
  ended_at: Date | null;
  dates: { day: string; done: boolean }[];
  made: string[];
  recent: { done: number; of: number };
}

// Your rules, for `regularFrom`; more conditions go after it. $1 is you, $2 is today.
export const REGULARS = `
  select g.id, g.text, g.details, to_char(g.time, 'HH24:MI') as time, g.every, g.interval, g.weekdays, g.month_day,
    g.starts_on::text, g.ends_on::text, g.remind_on, g.pings, g.made_through::text, g.ended_at,
    array(select f.friend_id::text from regular_friends f where f.regular_id = g.id order by f.created_at, f.id) as friend_ids,
    coalesce((select json_agg(json_build_object('day', r.day, 'done', r.done_at is not null) order by r.day)
              from reminders r where r.regular_id = g.id and r.deleted_at is null and r.day >= $2::date), '[]') as dates,
    array(select r.regular_day::text from reminders r where r.regular_id = g.id and r.regular_day >= $2::date) as made,
    (select json_build_object('done', count(l.done_at), 'of', count(*))
     from (select r.done_at from reminders r
           where r.regular_id = g.id and r.deleted_at is null and (r.day < $2::date or (r.day = $2::date and r.done_at is not null))
           order by r.day desc limit 7) l) as recent
  from regulars g where g.user_id = $1`;

export function regularFrom(row: Row): Regular {
  const repeat = repeatOf({
    every: row.every,
    interval: row.interval,
    weekdays: row.weekdays ?? undefined,
    monthDay: row.month_day ?? undefined,
    startsOn: row.starts_on,
    endsOn: row.ends_on ?? undefined,
  });
  // The table's own check (regulars_repeat) lets no such row in.
  if (repeat === null) throw new Error(`repeat ${row.id} has no weekdays or no day of the month`);
  return {
    id: row.id,
    friendIds: row.friend_ids,
    text: row.text,
    details: row.details,
    time: row.time,
    repeat,
    remind: { time: row.time, on: row.remind_on, pings: row.pings },
    madeThrough: row.made_through,
    endedAt: row.ended_at,
    dates: row.dates,
    made: row.made,
    recent: row.recent,
  };
}

// Your repeating reminder with this id, stopped or not.
export async function byId(db: Db, userId: string, id: string, today: string): Promise<Regular | null> {
  if (!isFriendId(id)) return null;
  const found = await db.query<Row>(`${REGULARS} and g.id = $3 and g.makes = 'reminder'`, [userId, today, id]);
  return found.rows[0] === undefined ? null : regularFrom(found.rows[0]);
}

// One action at a time for you, as every change to your bubbles takes it, so a save and the job never make dates at once.
export const oneAtATime = (db: Db, userId: string) => db.query("select pg_advisory_xact_lock(hashtext('keep:' || $1))", [userId]);

// Makes the dates your rules name from today to 7 days ahead that aren't made yet, each with its pings still to come.
// A date already made is left alone, also one you deleted (the unique index on the rule and its date), and a day you moved
// another of its dates to gets no second one.
export async function makeDates(db: Db, person: Omit<Person, "daysAhead">, today: string, now: Date): Promise<void> {
  const through = addDays(today, DAYS_AHEAD);
  const rules = await db.query<Row>(
    `${REGULARS} and g.makes = 'reminder' and g.ended_at is null and (g.made_through is null or g.made_through < $3) order by g.id`,
    [person.id, today, through],
  );
  for (const rule of rules.rows.map(regularFrom)) {
    // Its friend is in Recently deleted: nothing is made until they're restored.
    if (!(await allYourFriends(db, person.id, rule.friendIds))) continue;
    const from = rule.madeThrough !== null && rule.madeThrough >= today ? addDays(rule.madeThrough, 1) : today;
    const made = await db.query<{ id: string; day: string }>(
      `insert into reminders (user_id, friend_id, what, details, day, regular_id, regular_day, action_id)
       select $1, $2, $3, $4, d, $5, d, gen_random_uuid() from unnest($6::date[]) as d
       where not exists (select 1 from reminders r where r.regular_id = $5 and r.day = d)
       on conflict (regular_id, regular_day) where regular_id is not null do nothing
       returning id, regular_day::text as day`,
      [person.id, rule.friendIds[0] ?? null, rule.text, rule.details, rule.id, datesBetween(rule.repeat, from, through)],
    );
    for (const { id, day } of made.rows) {
      await addPings(db, id, pingsOn(day, rule.remind).filter((ping) => allToCome(person.timeZone, [ping], now)));
    }
    await db.query("update regulars set made_through = $2 where id = $1", [rule.id, through]);
  }
}

// The nightly job, run every hour: everyone's dates up to 7 days after the day it is an hour from `now`, so a day's are
// there before it starts. One person's error goes to `onError` and the others go on. pretendDays: staging and the Mac
// read days_ahead (Next day); production never does, as in me/users.ts.
export async function topUpDates(
  pool: pg.Pool,
  now: Date,
  { pretendDays, onError }: { pretendDays: boolean; onError: (error: unknown, userId: string) => void },
): Promise<void> {
  const soon = new Date(now.getTime() + 60 * 60_000);
  const people = await pool.query<Person>(
    `select u.id, u.time_zone as "timeZone", ${pretendDays ? "u.days_ahead" : "0"} as "daysAhead" from users u
     where exists (select 1 from regulars g where g.user_id = u.id and g.ended_at is null) order by u.id`,
  );
  for (const person of people.rows) {
    try {
      await inTransaction(pool, async (db) => {
        await oneAtATime(db, person.id);
        await makeDates(db, person, todayFor(person, soon).date, now);
      });
    } catch (error) {
      onError(error, person.id);
    }
  }
}
