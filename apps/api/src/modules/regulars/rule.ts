// Writing a repeat's rule as it is after a change, and which of its open dates stay under a new repeat (specs/016-repeats,
// 7). Reminders (change.ts) and promises (change-promise.ts) share both.
import { datesBetween, type Repeat } from "../../rules/repeats.js";
import type { Db } from "../reminders/store.js";
import type { Regular } from "./dates.js";

// `every` to `ends_on`, in that order, as `regulars` keeps a repeat.
export const repeatColumns = (repeat: Repeat) => [
  repeat.every,
  repeat.every === "week" ? repeat.interval : 1,
  repeat.every === "week" ? repeat.weekdays : null,
  repeat.every === "month" ? repeat.monthDay : null,
  repeat.startsOn,
  repeat.endsOn,
];

// friendIds null: who it's for or with stays. They're a millisecond apart, in the order given, as on a promise (addRows).
export async function writeRule(db: Db, userId: string, rule: Omit<Regular, "friendIds">, friendIds: string[] | null): Promise<void> {
  const { id, text, details, countsAs, place, remind, repeat, madeThrough } = rule;
  const pings = remind.pings === null ? null : JSON.stringify(remind.pings);
  await db.query(
    `update regulars set text = $2, details = $3, counts_as = $4, place = $5, time = $6, remind_on = $7, pings = $8, made_through = $9,
       every = $10, interval = $11, weekdays = $12, month_day = $13, starts_on = $14, ends_on = $15
     where id = $1`,
    [id, text, details, countsAs, place, remind.time, remind.on, pings, madeThrough, ...repeatColumns(repeat)],
  );
  if (friendIds === null) return;
  await db.query("delete from regular_friends where regular_id = $1", [id]);
  await db.query(
    `insert into regular_friends (regular_id, user_id, friend_id, created_at)
     select $1, $2, friend, now() + make_interval(secs => n / 1000.0) from unnest($3::uuid[]) with ordinality as given(friend, n)`,
    [id, userId, friendIds],
  );
}

export interface OpenDate {
  id: string;
  // Its day now, and the repeat's date it was made for.
  day: string;
  regularDay: string;
  // It stays whatever the new repeat says.
  stays?: boolean;
}

// The open ones that stay under a new repeat: those on its dates, and any you moved, unless it now ends before them. The
// others go for good. One you moved onto a day it now names becomes that date's, so its old date can be made again; of
// two on one day, only the first does.
export async function keepNamed<T extends OpenDate>(db: Db, table: "reminders" | "bubbles", id: string, open: T[], repeat: Repeat, today: string): Promise<T[]> {
  const days = open.map((date) => date.day).sort();
  const named = new Set(datesBetween(repeat, days[0] ?? today, days.at(-1) ?? today));
  const ended = (day: string) => repeat.endsOn !== null && day > repeat.endsOn;
  const stays = (date: T) =>
    date.stays === true || (date.day === date.regularDay ? named.has(date.day) : !(ended(date.day) && ended(date.regularDay)));
  await db.query(`delete from ${table} where id = any($1::uuid[])`, [open.filter((date) => !stays(date)).map((date) => date.id)]);
  const kept = open.filter(stays);
  await db.query(
    `update ${table} set regular_day = day where id in (
       select distinct on (r.day) r.id from ${table} r where r.id = any($1::uuid[]) and r.day <> r.regular_day
         and not exists (select 1 from ${table} other where other.regular_id = $2 and other.regular_day = r.day)
       order by r.day, r.regular_day)`,
    [kept.filter((date) => named.has(date.day)).map((date) => date.id), id],
  );
  return kept;
}
