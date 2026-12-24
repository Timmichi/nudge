// Stop repeating, and its Undo (specs/016-repeats, 8): the rule ends, and its dates still open go to Recently deleted, all
// with the rule's own `ended_at`, which is how Undo finds them again. A reminder's go from today on. A promise's go after
// today: stopping can't be a way around calling today's off, which breaks it. Answered ones stay, and a later date answered
// for only some of its friends is called off for the rest, so nothing after today can ping or become a miss.
import { randomUUID } from "node:crypto";
import type pg from "pg";
import { inTransaction } from "../../db.js";
import { todayFor } from "../../rules/day.js";
import { canUndo } from "../../rules/promises.js";
import { callOffIn } from "../promises/call-off.js";
import { yourFriends } from "../promises/store.js";
import { undoIn } from "../promises/undo.js";
import type { Db } from "../reminders/store.js";
import { ANSWERED } from "./change-promise.js";
import { byId, oneAtATime, type Person, type Regular } from "./dates.js";

// too_late: more than 10 seconds after it was stopped.
export type UndoneEnd = { status: "undone"; regular: Regular } | { status: "not_found" | "too_late" };

// While its friend, or everyone on a promise, is in Recently deleted, its dates are hidden with them, so neither finds it.
// Locks its friends before its dates, the order deleting a friend takes them in.
export async function isFound(db: Db, userId: string, { countsAs, friendIds }: Regular): Promise<boolean> {
  const live = await yourFriends(db, userId, friendIds);
  return countsAs === null ? live.length === friendIds.length : live.length > 0;
}

export function endRegular(pool: pg.Pool, person: Person, now: Date, id: string): Promise<Regular | null> {
  const today = todayFor(person, now).date;
  return inTransaction(pool, async (db) => {
    await oneAtATime(db, person.id);
    const regular = await byId(db, person.id, id, today);
    if (regular === null || !(await isFound(db, person.id, regular))) return null;
    if (regular.endedAt !== null) return regular;
    await db.query("update regulars set ended_at = $2 where id = $1", [id, now]);
    await db.query(
      `update reminders set deleted_at = $2
       where regular_id = $1 and day >= $3::date and done_at is null and deleted_at is null`,
      [id, now, today],
    );
    // Before the dates below are written: each call-off locks who's on it first, the order deleting a friend takes them in.
    const answered = await db.query<{ id: string }>(
      `select id from bubbles b where regular_id = $1 and day > $2::date and deleted_at is null and ${ANSWERED} order by day`,
      [id, today],
    );
    for (const date of answered.rows) await callOffIn(db, person.id, today, now, date.id, randomUUID(), false);
    // Everything else about them stays, so Undo has it: their friends, words and reminders.
    await db.query(
      `update bubbles b set deleted_at = $2 where regular_id = $1 and day > $3::date and deleted_at is null and not ${ANSWERED}`,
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
    if (stopped === null || !(await isFound(db, person.id, stopped))) return { status: "not_found" };
    if (stopped.endedAt === null) return { status: "undone", regular: stopped };
    if (!canUndo(stopped.endedAt, now, true)) return { status: "too_late" };
    for (const table of ["reminders", "bubbles"]) {
      await db.query(`update ${table} set deleted_at = null where regular_id = $1 and deleted_at = $2`, [id, stopped.endedAt]);
    }
    // The call-offs it made have its time too. One changed since stays as it is, as its own Undo would leave it.
    const calledOff = await db.query<{ id: string; date: string }>(
      `select c.id, c.bubble_id as date from bubble_changes c join bubbles b on b.id = c.bubble_id
       where b.regular_id = $1 and c.kind = 'cancelled' and c.created_at = $2`,
      [id, stopped.endedAt],
    );
    for (const change of calledOff.rows) await undoIn(db, person.id, now, change.date, change.id);
    await db.query("update regulars set ended_at = null where id = $1", [id]);
    const regular = await byId(db, person.id, id, today);
    if (regular === null) throw new Error("a repeat just brought back can't be read");
    return { status: "undone", regular };
  });
}
