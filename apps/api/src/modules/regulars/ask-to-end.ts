// "Stop repeating Gym with June?" (specs/016-repeats, 6): asked at the second skip in a row.
import { nextUnmade } from "../../rules/repeats.js";
import { addDays } from "../../rules/today.js";
import { readBubble, type Db, type YourBubble } from "../promises/read.js";

// Whether this date is called off and so is the one right before or after it. It's read from the dates themselves, so
// Undo of either takes it out of the count. One you deleted is passed over, and so is a day its repeat names that had gone
// by when it changed; one not made yet is still on. null when it doesn't repeat, or its repeat has stopped.
export async function askToEnd(db: Db, userId: string, { id, state, regular }: YourBubble): Promise<boolean | null> {
  if (regular === null) return null;
  if (state !== "cancelled") return false;
  const found = await db.query<{ id: string; day: string; deleted: boolean; madeThrough: string | null }>(
    `select b.id, b.regular_day::text as day, b.deleted_at is not null as deleted, g.made_through::text as "madeThrough"
     from bubbles b join regulars g on g.id = b.regular_id where g.id = $1 order by b.regular_day`,
    [regular.id],
  );
  const made = found.rows.map((date) => date.day);
  const dates = found.rows.filter((date) => !date.deleted);
  const at = dates.findIndex((date) => date.id === id);
  for (const first of [at - 1, at]) {
    const [one, next] = [dates[first], dates[first + 1]];
    if (one === undefined || next === undefined) continue;
    const last = one.madeThrough !== null && one.madeThrough > one.day ? one.madeThrough : one.day;
    const between = nextUnmade(regular, addDays(last, 1), made);
    const beside = one.id === id ? next : one;
    if ((between === null || between > next.day) && (await readBubble(db, userId, beside.id))?.state === "cancelled") return true;
  }
  return false;
}
