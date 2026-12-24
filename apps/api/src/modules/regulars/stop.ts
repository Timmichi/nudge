// Stop repeating a reminder, and its Undo (specs/016-repeats, 8): the rule ends and its reminders still open from today
// on go to Recently deleted, all with the rule's own `ended_at`, which is how Undo finds them again. Finished ones stay.
// While its friend is in Recently deleted, their reminders are too, so neither finds it. Nor a promise's: stopping one
// comes with its own step (specs/016-repeats, tasks S5).
import type pg from "pg";
import { inTransaction } from "../../db.js";
import { todayFor } from "../../rules/day.js";
import { canUndo } from "../../rules/promises.js";
import { allYourFriends } from "../promises/store.js";
import { byId, oneAtATime, type Person, type Regular } from "./dates.js";

// too_late: more than 10 seconds after it was stopped.
export type UndoneEnd = { status: "undone"; regular: Regular } | { status: "not_found" | "too_late" };

export function endRegular(pool: pg.Pool, person: Person, now: Date, id: string): Promise<Regular | null> {
  const today = todayFor(person, now).date;
  return inTransaction(pool, async (db) => {
    await oneAtATime(db, person.id);
    const regular = await byId(db, person.id, id, today);
    if (regular === null || regular.countsAs !== null || !(await allYourFriends(db, person.id, regular.friendIds))) return null;
    if (regular.endedAt !== null) return regular;
    await db.query("update regulars set ended_at = $2 where id = $1", [id, now]);
    await db.query(
      `update reminders set deleted_at = $2
       where regular_id = $1 and day >= $3::date and done_at is null and deleted_at is null`,
      [id, now, today],
    );
    return byId(db, person.id, id, today);
  });
}

// Not stopped, or brought back already: answered as it is.
export function undoEnd(pool: pg.Pool, person: Person, now: Date, id: string): Promise<UndoneEnd> {
  const today = todayFor(person, now).date;
  return inTransaction(pool, async (db) => {
    await oneAtATime(db, person.id);
    const stopped = await byId(db, person.id, id, today);
    if (stopped === null || stopped.countsAs !== null || !(await allYourFriends(db, person.id, stopped.friendIds))) return { status: "not_found" };
    if (stopped.endedAt === null) return { status: "undone", regular: stopped };
    if (!canUndo(stopped.endedAt, now, true)) return { status: "too_late" };
    await db.query("update reminders set deleted_at = null where regular_id = $1 and deleted_at = $2", [id, stopped.endedAt]);
    await db.query("update regulars set ended_at = null where id = $1", [id]);
    const regular = await byId(db, person.id, id, today);
    if (regular === null) throw new Error("a repeat just brought back can't be read");
    return { status: "undone", regular };
  });
}
