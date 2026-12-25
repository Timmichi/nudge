// Skipping one date of a repeating promise (specs/016-repeats, 6): it's called off, free before its day.
import type pg from "pg";
import { inTransaction } from "../../db.js";
import { todayFor } from "../../rules/day.js";
import { datesBetween } from "../../rules/repeats.js";
import { callOffIn, type CalledOff } from "../promises/call-off.js";
import { knownAction } from "../promises/change.js";
import type { Db } from "../reminders/store.js";
import { byId, makePromises, oneAtATime, type Person, type Regular } from "./dates.js";
import { isFound } from "./stop.js";

// askToEnd: it's the second skip in a row (ask-to-end.ts). The ids are what Undo needs. The others are the call-off's own refusals.
export type Skipped =
  | { status: "skipped"; askToEnd: boolean; bubbleId: string; changeId: string }
  | Exclude<CalledOff, { status: "called_off" }>;

// The repeat's date on this day, also one you moved here.
async function dateOn(db: Db, { id }: Regular, day: string): Promise<string | null> {
  const found = await db.query<{ id: string }>("select id from bubbles where regular_id = $1 and day = $2 and deleted_at is null", [id, day]);
  return found.rows[0]?.id ?? null;
}

// `day`: one of its dates, also one after today that isn't made yet, such as next month's in Coming up. That one is made
// called off, so the nightly job finds it there and doesn't make it again.
export function skipDate(pool: pg.Pool, person: Person, now: Date, id: string, actionId: string, day: string): Promise<Skipped> {
  const today = todayFor(person, now).date;
  return inTransaction(pool, async (db) => {
    await oneAtATime(db, person.id);
    const rule = await byId(db, person.id, id, today);
    if (rule === null || rule.countsAs === null || rule.endedAt !== null || !(await isFound(db, person.id, rule))) return { status: "not_found" };
    if (day > today && (await dateOn(db, rule, day)) === null) {
      // The call-off would refuse an actionId used already, after the date is made for it.
      if ((await knownAction(db, person.id, actionId)) !== null) return { status: "bad_request" };
      await makePromises(db, person, rule, datesBetween(rule.repeat, day, day), today, now);
    }
    const date = await dateOn(db, rule, day);
    if (date === null) return { status: "not_found" };
    const off = await callOffIn(db, person.id, today, now, date, actionId, false);
    if (off.status !== "called_off") return off;
    return { status: "skipped", askToEnd: off.askToEnd === true, bubbleId: date, changeId: off.changeId };
  });
}
