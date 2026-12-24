// "Stop repeating Gym with June?" (specs/016-repeats, 6): asked at the second skip in a row.
import { nextUnmade } from "../../rules/repeats.js";
import { addDays } from "../../rules/today.js";
import { readBubble, type Db, type YourBubble } from "../promises/read.js";

// Whether this date is called off and so is the one right before or after it. It's read from the dates themselves, so
// Undo of either takes it out of the count. One you deleted is passed over; one not made yet is still on. null when it
// doesn't repeat, or its repeat has stopped.
export async function askToEnd(db: Db, userId: string, { id, state, regular }: YourBubble): Promise<boolean | null> {
  if (regular === null) return null;
  if (state !== "cancelled") return false;
  const found = await db.query<{ id: string; day: string; deleted: boolean }>(
    `select id, regular_day::text as day, deleted_at is not null as deleted from bubbles where regular_id = $1 order by regular_day`,
    [regular.id],
  );
  const made = found.rows.map((date) => date.day);
  const dates = found.rows.filter((date) => !date.deleted);
  const at = dates.findIndex((date) => date.id === id);
  for (const first of [at - 1, at]) {
    const [one, next] = [dates[first], dates[first + 1]];
    if (one === undefined || next === undefined) continue;
    const between = nextUnmade(regular, addDays(one.day, 1), made);
    const beside = one.id === id ? next : one;
    if ((between === null || between > next.day) && (await readBubble(db, userId, beside.id))?.state === "cancelled") return true;
  }
  return false;
}
