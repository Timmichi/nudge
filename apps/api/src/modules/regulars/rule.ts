// Writing a repeat's rule as it is after a change (specs/016-repeats, 7), for reminders (change.ts) and promises
// (change-promise.ts).
import type { Repeat } from "../../rules/repeats.js";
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
