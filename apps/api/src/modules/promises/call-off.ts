import type pg from "pg";
import { callOffState } from "../../rules/promises.js";
import { insertedId, lockYours } from "./change.js";
import { undoableChange } from "./done.js";
import type { YourBubble } from "./read.js";
import { inTransaction, reread } from "./store.js";

export type CalledOff =
  | { status: "called_off"; bubble: YourBubble; changeId: string | null }
  | { status: "not_found" }
  | { status: "not_open" | "would_break" | "in_check_in" };

export type FriendCancelled =
  | { status: "cancelled"; bubble: YourBubble }
  | { status: "not_found" }
  | { status: "not_open" | "not_its_day" | "no_friend" };

export interface CallOffStore {
  // Calls off every open answer on it: before its day `cancelled`, at no cost; from its day on `missed` (broken), only
  // when the app said so (countsAsBroken), so a free call-off sent at 11:59 PM that arrives after midnight asks first.
  // Already called off: answered as it is. `now` is the moment, for Undo's window.
  callOff(userId: string, today: string, now: Date, id: string, countsAsBroken: boolean): Promise<CalledOff>;
  // "Sam cancelled", on its day: Sam's answer becomes friend_cancelled, at no cost. Already so: answered as it is.
  // Calling off is then nothing more (409 not_open): what follows is "I went anyway" or Pick a new day.
  friendCancelled(userId: string, today: string, now: Date, id: string, friendId: string): Promise<FriendCancelled>;
}

export function callOffStore(pool: pg.Pool): CallOffStore {
  return {
    callOff(userId, today, now, id, countsAsBroken) {
      return inTransaction(pool, async (db) => {
        const bubble = await lockYours(db, userId, id);
        if (bubble === null) return { status: "not_found" };
        if (bubble.kind !== "promise" || bubble.day === null) return { status: "not_open" };
        const open = bubble.rows.filter((r) => r.state === "open");
        if (open.length === 0) {
          // A resend of a call-off finds it called off: the same answer, and Undo while its window lasts.
          if (bubble.state !== "cancelled" && bubble.state !== "missed") return { status: "not_open" };
          const change = await undoableChange(db, bubble.id, "cancelled", now);
          return { status: "called_off", bubble, changeId: change?.id ?? null };
        }
        // An open promise from an earlier day waits for the check-in (F7), where Did it another day and the rest are.
        if (bubble.day < today) return { status: "in_check_in" };
        const state = callOffState(bubble.day, today);
        if (state === "missed" && !countsAsBroken) return { status: "would_break" };
        await db.query(
          "update bubble_members set state = $3 where bubble_id = $1 and user_id = $2 and state = 'open'",
          [bubble.id, userId, state],
        );
        const rowsBefore = bubble.rows.map((r) => ({ friendId: r.friend?.id ?? null, state: r.state, doneOn: r.doneOn }));
        const change = await db.query<{ id: string }>(
          `insert into bubble_changes (user_id, bubble_id, kind, old, new, created_at)
           values ($1, $2, 'cancelled', $3, $4, $5) returning id`,
          [userId, bubble.id, { rows: rowsBefore }, { state }, now],
        );
        return { status: "called_off", bubble: await reread(db, userId, bubble.id), changeId: insertedId(change.rows) };
      });
    },
    friendCancelled(userId, today, now, id, friendId) {
      return inTransaction(pool, async (db) => {
        const bubble = await lockYours(db, userId, id);
        if (bubble === null) return { status: "not_found" };
        if (bubble.kind !== "promise") return { status: "not_open" };
        if (bubble.day !== today) return { status: "not_its_day" };
        const row = bubble.rows.find((r) => r.friend?.id === friendId.toLowerCase());
        if (row === undefined || (row.state !== "open" && row.state !== "friend_cancelled")) return { status: "no_friend" };
        if (row.state === "open") {
          await db.query(
            "update bubble_members set state = 'friend_cancelled' where bubble_id = $1 and user_id = $2 and friend_id = $3",
            [bubble.id, userId, row.friend?.id],
          );
          // Kept with the bubble's changes, so an Undo of something earlier can't jump over it.
          const rowsBefore = [{ friendId: row.friend?.id ?? null, state: row.state, doneOn: row.doneOn }];
          await db.query(
            `insert into bubble_changes (user_id, bubble_id, kind, old, new, created_at)
             values ($1, $2, 'cancelled', $3, $4, $5)`,
            [userId, bubble.id, { rows: rowsBefore }, { state: "friend_cancelled" }, now],
          );
        }
        return { status: "cancelled", bubble: await reread(db, userId, bubble.id) };
      });
    },
  };
}
