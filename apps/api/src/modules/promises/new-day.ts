import type pg from "pg";
import { lockYours } from "./change.js";
import { readBubble, type YourBubble } from "./read.js";
import { addRows, inTransaction, reread } from "./store.js";

export type MadeUp =
  | { status: "new" | "again"; bubble: YourBubble }
  | { status: "not_found" }
  | { status: "past_day" }
  | { status: "nothing_to_make_up" | "already_made_up" | "id_taken" };

export interface NewDayStore {
  // Pick a new day: a new promise (the app's id) that makes up for this broken or friend-cancelled one, for the
  // friends whose part didn't happen, with the same words, details, kind and place. It counts as moved, so it earns
  // no Kept your word bonus. Again with the same id: the promise already made. `now` is the moment (its first move).
  newDay(userId: string, today: string, now: Date, id: string, made: { id: string; day: string; time: string | null }): Promise<MadeUp>;
}

export function newDayStore(pool: pg.Pool): NewDayStore {
  return {
    newDay(userId, today, now, id, made) {
      return inTransaction(pool, async (db) => {
        const broken = await lockYours(db, userId, id);
        if (broken === null) return { status: "not_found" };
        const already = await db.query<{ id: string }>("select id from bubbles where makes_up_for_bubble_id = $1", [broken.id]);
        const madeUp = already.rows[0]?.id;
        if (madeUp !== undefined) {
          const resent = madeUp === made.id.toLowerCase() ? await readBubble(db, userId, madeUp) : null;
          return resent === null ? { status: "already_made_up" } : { status: "again", bubble: resent };
        }
        // The friends whose part didn't happen: broken, or cancelled by them and not gone to anyway.
        const missed = broken.rows.filter((r) => r.state === "missed" || (r.state === "friend_cancelled" && r.doneOn === null));
        if (broken.kind !== "promise" || missed.length === 0) return { status: "nothing_to_make_up" };
        if (made.day < today) return { status: "past_day" };
        const inserted = await db.query(
          `insert into bubbles (id, kind, text, details, counts_as, day, time, place, first_day, promised_counts_as,
                                moved_at, makes_up_for_bubble_id)
           select $1, 'promise', text, details, counts_as, $2, $3, place, $2, counts_as, $4, id from bubbles where id = $5
           on conflict (id) do nothing`,
          [made.id, made.day, made.time, now, broken.id],
        );
        if (inserted.rowCount === 0) return { status: "id_taken" };
        await addRows(db, userId, made.id, missed.flatMap((r) => (r.friend === null ? [] : [r.friend.id])), today);
        return { status: "new", bubble: await reread(db, userId, made.id) };
      });
    },
  };
}
