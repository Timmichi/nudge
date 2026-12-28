// Changing a repeating reminder (specs/016-repeats, 7): the rule changes, and with it every reminder of it still open
// from today on. Finished ones keep what they said, and one you deleted stays deleted. A repeating promise's is in
// change-promise.ts.
import { isDeepStrictEqual } from "node:util";
import type pg from "pg";
import { inTransaction } from "../../db.js";
import { todayFor } from "../../rules/day.js";
import type { PartOfDay } from "../../rules/part-of-day.js";
import { allToCome } from "../../rules/reminders.js";
import { nextDate, pingsOn, startingFrom, type Remind, type Repeat } from "../../rules/repeats.js";
import type { CountsAs } from "../../rules/stars.js";
import { allYourFriends } from "../promises/store.js";
import { addPings, type Db } from "../reminders/store.js";
import { changePromises } from "./change-promise.js";
import { byId, makeDates, oneAtATime, type Person, type Regular } from "./dates.js";
import { keepNamed, writeRule, type OpenDate } from "./rule.js";

// Only the fields sent change.
export interface RegularChange {
  // None (Just me) or one for a reminder, 1 to 5 for a promise.
  friendIds?: string[] | undefined;
  text?: string | undefined;
  details?: string | undefined;
  // A promise's only.
  countsAs?: CountsAs | undefined;
  // null: no place.
  place?: string | null | undefined;
  // null: no time. A time takes the place of a part of the day, and the other way round.
  time?: string | null | undefined;
  // A promise's only; null: no part.
  partOfDay?: PartOfDay | null | undefined;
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
      const changed = await changePromises(db, person, now, today, { ...before, countsAs: before.countsAs }, sent);
      return changed === "changed" ? { status: changed, regular: await reread(db, person.id, id, today) } : { status: changed };
    }
    const { friendIds = [] } = sent;
    const promiseOnly = [sent.countsAs, sent.place, sent.partOfDay].some((value) => value !== undefined);
    if (friendIds.length > 1 || promiseOnly) return { status: "bad_request" };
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
    const rule = { ...before, text: sent.text ?? before.text, details: sent.details ?? before.details, repeat, remind, madeThrough };
    await writeRule(db, person.id, rule, sent.friendIds ?? null);
    const open = await openDates(db, id, today);
    const kept = remade ? await keepNamed(db, "reminders", id, open, repeat) : open;
    await db.query(
      `update reminders set what = coalesce($2, what), details = coalesce($3, details),
         friend_id = case when $4 then $5::uuid else friend_id end, undo = undo || '{"ended": true}'
       where id = any($1::uuid[])`,
      [kept.map((date) => date.id), sent.text ?? null, sent.details ?? null, sent.friendIds !== undefined, friendIds[0] ?? null],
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

// Whether today already has its reminder, done or not: the one made for today, unless you moved it away, or one you
// moved here.
async function hasTodays(db: Db, id: string, today: string): Promise<boolean> {
  const todays = await db.query("select 1 from reminders where regular_id = $1 and day = $2", [id, today]);
  return todays.rows.length > 0;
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
