// Changing a repeating promise from now on (specs/016-repeats, 7 and 11: "Every Tuesday from now"): the rule changes, and
// with it every date of it still open from today on. Answered ones stay as they are.
import { isDeepStrictEqual } from "node:util";
import type { Remind } from "../../rules/repeats.js";
import { yourFriends } from "../promises/store.js";
import { remindAgain } from "../reminders/promise-reminder.js";
import type { Db } from "../reminders/store.js";
import type { RegularChange } from "./change.js";
import { choiceOn, type Person, type Regular } from "./dates.js";

export async function changePromises(
  db: Db,
  person: Person,
  now: Date,
  today: string,
  before: Regular,
  { remind: sent, ...others }: RegularChange,
): Promise<"changed" | "not_found" | "bad_request"> {
  // Its other fields come with the next step (specs/016-repeats, tasks S4d).
  if (Object.values(others).some((value) => value !== undefined)) return "bad_request";
  // Everyone on it is in Recently deleted; locked before its dates, the order deleting a friend takes them in.
  if ((await yourFriends(db, person.id, before.friendIds)).length === 0) return "not_found";
  const remind: Remind = { ...before.remind, ...sent };
  if (isDeepStrictEqual(remind, before.remind)) return "changed";
  await db.query("update regulars set remind_on = $2, pings = $3 where id = $1", [
    before.id,
    remind.on,
    remind.pings === null ? null : JSON.stringify(remind.pings),
  ]);
  for (const date of await openDates(db, before.id, today)) {
    await remindAgain(db, person.id, now, date, choiceOn(date.day, remind, person.timeZone, now));
  }
  return "changed";
}

interface OpenDate {
  id: string;
  // Its day now, which may be one you moved it to.
  day: string;
  time: string | null;
}

// Its promises still to keep, from today on, locked for the change.
async function openDates(db: Db, id: string, today: string): Promise<OpenDate[]> {
  const found = await db.query<OpenDate>(
    `select b.id, b.day::text as day, to_char(b.time, 'HH24:MI') as time from bubbles b
     where b.regular_id = $1 and b.day >= $2::date and b.deleted_at is null
       and exists (select 1 from bubble_members p where p.bubble_id = b.id and p.state = 'open')
     order by b.regular_day for update of b`,
    [id, today],
  );
  return found.rows;
}
