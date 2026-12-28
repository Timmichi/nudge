// The dates of repeats (specs/016-repeats, plan.md): a rule makes one promise or reminder for each date it names, up to
// 7 days ahead, when it is saved (store.ts) and then by the nightly job. Every query is by your own user_id.
import type pg from "pg";
import { inTransaction } from "../../db.js";
import { DAY_ENDS_AT, todayFor } from "../../rules/day.js";
import type { PartOfDay } from "../../rules/part-of-day.js";
import { allToCome, momentOf } from "../../rules/reminders.js";
import { datesBetween, pingsOn, type Remind, type Repeat, type RulePing } from "../../rules/repeats.js";
import type { CountsAs } from "../../rules/stars.js";
import { addDays } from "../../rules/today.js";
import { firstNameShared, isFriendId } from "../friends/friends.js";
import { addRows, yourFriends } from "../promises/store.js";
import { promiseReminderOf, savePromiseReminder, type ReminderChoice } from "../reminders/promise-reminder.js";
import type { StoredName } from "../reminders/shape.js";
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
  // Those of them in Recently deleted: its dates have them, hidden, and no answer shows them.
  hiddenIds: string[];
  // The others' names, in the same order.
  names: StoredName[];
  text: string;
  details: string;
  // What its promises count as, and where; null on a reminder.
  countsAs: CountsAs | null;
  place: string | null;
  time: string | null;
  // A promise's part of the day, when it has one instead of a time.
  partOfDay: PartOfDay | null;
  repeat: Repeat;
  remind: Remind;
  // The last day its dates are made up to; null before any.
  madeThrough: string | null;
  endedAt: Date | null;
  // The days its promises or reminders are on now, from today on, soonest first, none in Recently deleted. A promise is
  // done here once it has nobody's answer to wait for, kept or called off.
  dates: { day: string; done: boolean }[];
  // The days from today on that nothing more is made on: each one's own date and the day it's on now, deleted ones too,
  // and the days of make-ups.
  taken: string[];
  // How a reminder's last 7 dates went: those whose day has ended, and today's once it's done. One you moved counts on
  // the day it is on now, and one you deleted doesn't count. A promise's aren't counted.
  recent: { done: number; of: number };
}

const DAYS_AHEAD = 7;

export interface Row {
  id: string;
  friend_ids: string[];
  hidden_ids: string[];
  names: StoredName[];
  text: string;
  details: string;
  counts_as: CountsAs | null;
  place: string | null;
  time: string | null;
  part_of_day: PartOfDay | null;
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
  taken: string[];
  recent: { done: number; of: number };
}

// A repeat's own promises, their make-ups, and make-ups of those: the date each was made for and the day it's on now.
const withPromises = (ruleId: string) => `
  with recursive promised as (
    select id, regular_day, day from bubbles where regular_id = ${ruleId}
    union all
    select b.id, b.day, b.day from promised join bubbles b on b.makes_up_for_bubble_id = promised.id)`;

// Your rules, for `regularFrom`; more conditions go after it. $1 is you, $2 is today.
export const REGULARS = `
  select g.id, g.text, g.details, g.counts_as, g.place, to_char(g.time, 'HH24:MI') as time, g.part_of_day, g.every, g.interval, g.weekdays, g.month_day,
    g.starts_on::text, g.ends_on::text, g.remind_on, g.pings, g.made_through::text, g.ended_at,
    array(select f.friend_id::text from regular_friends f where f.regular_id = g.id order by f.created_at, f.id) as friend_ids,
    array(select f.id::text from regular_friends m join friends f on f.id = m.friend_id
          where m.regular_id = g.id and f.deleted_at is not null) as hidden_ids,
    (select coalesce(json_agg(json_build_object('firstName', f.first_name, 'lastName', f.last_name, 'shared', ${firstNameShared("f")})
                              order by m.created_at, m.id), '[]')
     from regular_friends m join friends f on f.id = m.friend_id where m.regular_id = g.id and f.deleted_at is null) as names,
    coalesce((select json_agg(json_build_object('day', d.day, 'done', d.done) order by d.day) from (
       select r.day, r.done_at is not null as done from reminders r
       where r.regular_id = g.id and r.deleted_at is null and r.day >= $2::date
       union all
       select b.day, not exists (select 1 from bubble_members p join friends f on f.id = p.friend_id
                                 where p.bubble_id = b.id and p.user_id = g.user_id and p.state = 'open' and f.deleted_at is null)
       from bubbles b where b.regular_id = g.id and b.deleted_at is null and b.day >= $2::date) d), '[]') as dates,
    array(${withPromises("g.id")}
          select d::text from (select regular_day, day from reminders where regular_id = g.id
                               union all select regular_day, day from promised) m, unnest(array[m.regular_day, m.day]) d
          where d >= $2::date) as taken,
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
    hiddenIds: row.hidden_ids,
    names: row.names,
    text: row.text,
    details: row.details,
    countsAs: row.counts_as,
    place: row.place,
    time: row.time,
    partOfDay: row.part_of_day,
    repeat,
    remind: { time: row.time, on: row.remind_on, pings: row.pings },
    madeThrough: row.made_through,
    endedAt: row.ended_at,
    dates: row.dates,
    taken: row.taken,
    recent: row.recent,
  };
}

// Your repeat with this id, stopped or not.
export async function byId(db: Db, userId: string, id: string, today: string): Promise<Regular | null> {
  if (!isFriendId(id)) return null;
  const found = await db.query<Row>(`${REGULARS} and g.id = $3`, [userId, today, id]);
  return found.rows[0] === undefined ? null : regularFrom(found.rows[0]);
}

// One action at a time for you, as every change to your bubbles takes it, so a save and the job never make dates at once.
export const oneAtATime = (db: Db, userId: string) => db.query("select pg_advisory_xact_lock(hashtext('keep:' || $1))", [userId]);

// Makes the dates your rules name from today to 7 days ahead that aren't made yet, a reminder's with its pings still to come.
// A date already made is left alone, also one you deleted (the unique index on the rule and its date), and a day you moved
// another of its dates to gets no second one.
export async function makeDates(db: Db, person: Omit<Person, "daysAhead">, today: string, now: Date): Promise<void> {
  const through = addDays(today, DAYS_AHEAD);
  // The job runs before `today` starts and Next day pretends it has: a promise's pings count from its start, or next
  // week's would look 8 days away and ping a week early (rules/reminders.ts defaultPromisePings).
  const dayStarts = momentOf(person.timeZone, { day: today, time: `0${String(DAY_ENDS_AT)}:00` });
  const madeAt = dayStarts > now ? dayStarts : now;
  const rules = await db.query<Row>(
    `${REGULARS} and g.ended_at is null and (g.made_through is null or g.made_through < $3) order by g.id`,
    [person.id, today, through],
  );
  for (const rule of rules.rows.map(regularFrom)) {
    // Everyone on it is in Recently deleted: nothing is made until someone is restored.
    if (rule.friendIds.length > 0 && (await yourFriends(db, person.id, rule.friendIds)).length === 0) continue;
    const from = rule.madeThrough !== null && rule.madeThrough >= today ? addDays(rule.madeThrough, 1) : today;
    const days = datesBetween(rule.repeat, from, through);
    await db.query("update regulars set made_through = $2 where id = $1", [rule.id, through]);
    if (rule.countsAs !== null) {
      await makePromises(db, person, rule, days, today, madeAt);
      continue;
    }
    const made = await db.query<{ id: string; day: string }>(
      `insert into reminders (user_id, friend_id, what, details, day, regular_id, regular_day, action_id)
       select $1, $2, $3, $4, d, $5, d, gen_random_uuid() from unnest($6::date[]) as d
       where not exists (select 1 from reminders r where r.regular_id = $5 and r.day = d)
       on conflict (regular_id, regular_day) where regular_id is not null do nothing
       returning id, regular_day::text as day`,
      [person.id, rule.friendIds[0] ?? null, rule.text, rule.details, rule.id, days],
    );
    for (const { id, day } of made.rows) {
      await addPings(db, id, pingsOn(day, rule.remind).filter((ping) => allToCome(person.timeZone, [ping], now)));
    }
  }
}

// What Remind me says on one of a promise's dates (specs/016-repeats, 11): the repeat's own pings still to come, or the
// default for its day and time of day (null).
export const choiceOn = (day: string, remind: Remind, timeZone: string, now: Date): ReminderChoice => ({
  on: remind.on,
  pings: remind.pings === null ? null : pingsOn(day, { ...remind, on: true }).filter((ping) => allToCome(timeZone, [ping], now)),
});

// Each is a promise like one made by hand that day (promises/store.ts), with its own reminder. A friend in Recently
// deleted is put on it too, hidden with them, so restoring them brings their part back. A day with a make-up of another of
// its dates gets no second one.
export async function makePromises(db: Db, { id: userId, timeZone }: Omit<Person, "daysAhead">, rule: Regular, days: string[], today: string, now: Date): Promise<void> {
  const made = await db.query<{ id: string; day: string }>(
    `${withPromises("$1")}
     insert into bubbles (kind, text, details, counts_as, promised_counts_as, day, first_day, time, part_of_day, place, regular_id, regular_day)
     select 'promise', $2, $3, $4, $4, d, d, $5, $6, $7, $1, d from unnest($8::date[]) as d
     where not exists (select 1 from promised where promised.day = d)
     on conflict (regular_id, regular_day) where regular_id is not null do nothing
     returning id, day::text as day`,
    [rule.id, rule.text, rule.details, rule.countsAs, rule.time, rule.partOfDay, rule.place, days],
  );
  for (const { id, day } of made.rows) {
    await addRows(db, userId, id, rule.friendIds, today);
    const reminder = await promiseReminderOf(db, userId, now, { day, time: rule.time, partOfDay: rule.partOfDay }, choiceOn(day, rule.remind, timeZone, now));
    if (reminder !== null) await savePromiseReminder(db, userId, now, { id, text: rule.text }, reminder);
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
