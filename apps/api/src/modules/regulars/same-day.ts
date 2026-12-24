// No two dates of one repeating promise on the same day (specs/016-repeats, "Smaller rules"), whichever way one moves.
import { datesBetween } from "../../rules/repeats.js";
import type { Db } from "../promises/read.js";
import { ruleSql, type Rule } from "../reminders/shape.js";

// Whether `day` is another date of this promise's repeat: one it names, made yet or not, or one that another of its dates
// was moved to. One in Recently deleted counts, as you can restore it; those that went with Stop repeating don't. A
// make-up goes with the date it makes up, so June's and Noah's for the same Tuesday can share a day. False when it
// doesn't repeat. Asked under your 'keep:' lock.
export async function isAnothersDay(db: Db, userId: string, id: string, day: string): Promise<boolean> {
  const found = await db.query<{ promise: string; date: string; regularId: string; regularDay: string; rule: Rule | null }>(
    `with recursive made as (
       select b.id as promise, b.id, b.regular_id, b.regular_day, b.makes_up_for_bubble_id
       from bubble_members p join bubbles b on b.id = p.bubble_id
       where p.user_id = $1 and (b.id = $2 or b.day = $3)
         and not exists (select 1 from regulars g where g.id = b.regular_id and g.ended_at = b.deleted_at)
       union
       select made.promise, b.id, b.regular_id, b.regular_day, b.makes_up_for_bubble_id
       from made join bubbles b on b.id = made.makes_up_for_bubble_id where made.regular_id is null)
     select promise, id as date, regular_id as "regularId", regular_day::text as "regularDay", ${ruleSql("made")} as rule
     from made where regular_id is not null`,
    [userId, id, day],
  );
  const mine = found.rows.find((one) => one.promise === id);
  if (mine === undefined) return false;
  if (found.rows.some((one) => one.regularId === mine.regularId && one.date !== mine.date)) return true;
  return mine.rule !== null && day !== mine.regularDay && datesBetween(mine.rule, day, day).length > 0;
}
