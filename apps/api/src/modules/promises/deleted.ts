import type pg from "pg";
import { deleteRefusal, restoredState } from "../../rules/promises.js";
import { wipedOn } from "../../rules/recently-deleted.js";
import { dayAt } from "../../rules/day.js";
import { lockWithFriends, lockYours } from "./change.js";
import { isBubbleId, readBubble, readBubbles, type Db, type YourBubble } from "./read.js";
import { inTransaction } from "../../db.js";
import { reread } from "./store.js";
import { NO_DRAFT } from "../show-up/no-draft.js";

// A promise in Recently deleted, with the local day it was deleted.
export interface DeletedPromise {
  bubble: YourBubble;
  deletedAt: Date;
  deletedOn: string;
}

export type Deleted = { status: "deleted" } | { status: "not_found" } | { status: "not_open" | "on_its_day" | "in_check_in" };

export interface DeletedStore {
  // Moves an open promise, before its day (by `tapped`), to Recently deleted. Already there: nothing new. `arrivedOn`: the
  // day it got here, later when it was tapped with no connection.
  remove(userId: string, tapped: string, arrivedOn: string, now: Date, id: string): Promise<Deleted>;
  // Brings it back; one whose day has passed (by `today`) comes back called off, so restoring never breaks a promise.
  // Not deleted: answered as it is. null from its wipe day on, counted in real days (`realToday`, no Next days), as
  // the wipe counts them.
  restore(userId: string, timeZone: string, today: string, realToday: string, id: string): Promise<YourBubble | null>;
  // Your promises in Recently deleted, newest first, with the day each was deleted in `timeZone`; none past its wipe day
  // (by `realToday`, as restore), whether or not the job has run yet. Not the week of dates that Stop repeating deletes at
  // once (specs/016-repeats, 8): today's promise stays.
  recentlyDeleted(userId: string, timeZone: string, realToday: string): Promise<DeletedPromise[]>;
  // Gone for good ("Delete now"); false when it isn't yours or isn't in Recently deleted.
  deleteNow(userId: string, id: string): Promise<boolean>;
}

// Into Recently deleted. A make-up that's deleted no longer makes its promise up, so that one can be made up again.
// Its Text draft goes too (specs/007-hold-drop): restoring it brings no old words back.
export async function hide(db: Db, bubbleId: string, now: Date): Promise<void> {
  await db.query(
    `update bubbles set deleted_at = $2, makes_up_for_bubble_id = null, ${NO_DRAFT}
     where id = $1`,
    [bubbleId, now],
  );
}

export function deletedStore(pool: pg.Pool): DeletedStore {
  return {
    remove(userId, tapped, arrivedOn, now, id) {
      return inTransaction(pool, async (db) => {
        const bubble = await lockYours(db, userId, id);
        if (bubble === null) return (await readBubble(db, userId, id))?.deletedAt ? { status: "deleted" } : { status: "not_found" };
        if (bubble.kind !== "promise" || bubble.day === null) return { status: "not_open" };
        // An open promise from an earlier day waits for the check-in (F7).
        if (bubble.state === "open" && bubble.day < tapped) return { status: "in_check_in" };
        const refusal = deleteRefusal(bubble.day, tapped, bubble.state === "open");
        if (refusal !== null) return { status: refusal };
        // Its day came before the delete did: an answer about one of its friends stays in the history.
        if (bubble.day <= arrivedOn && bubble.rows.some((row) => row.state !== "open")) return { status: "not_open" };
        await hide(db, bubble.id, now);
        return { status: "deleted" };
      });
    },
    restore(userId, timeZone, today, realToday, id) {
      return inTransaction(pool, async (db) => {
        if (!isBubbleId(id)) return null;
        await lockWithFriends(db, userId, id);
        const bubble = await readBubble(db, userId, id);
        if (bubble === null || bubble.deletedAt === null || bubble.day === null) return bubble;
        // From its wipe day on it's gone, whether or not the job has run yet.
        // (In the same time zone `today` was worked out in.)
        if (realToday >= wipedOn(dayAt(timeZone, bubble.deletedAt).date)) return null;
        await db.query("update bubbles set deleted_at = null where id = $1", [bubble.id]);
        for (const state of new Set(bubble.rows.map((r) => r.state))) {
          const after = restoredState(state, bubble.day, today);
          if (after === state) continue;
          await db.query("update bubble_members set state = $4 where bubble_id = $1 and user_id = $2 and state = $3", [
            bubble.id,
            userId,
            state,
            after,
          ]);
        }
        return reread(db, userId, bubble.id);
      });
    },
    async recentlyDeleted(userId, timeZone, realToday) {
      const bubbles = await readBubbles(
        pool,
        userId,
        "b.deleted_at is not null and not exists (select 1 from regulars g where g.id = b.regular_id and g.ended_at = b.deleted_at)",
      );
      return bubbles
        .flatMap((bubble) => (bubble.deletedAt === null ? [] : [{ bubble, deletedAt: bubble.deletedAt }]))
        .sort((a, b) => b.deletedAt.getTime() - a.deletedAt.getTime())
        .map(({ bubble, deletedAt }) => ({ bubble, deletedAt, deletedOn: dayAt(timeZone, deletedAt).date }))
        .filter(({ deletedOn }) => wipedOn(deletedOn) > realToday);
    },
    deleteNow(userId, id) {
      return inTransaction(pool, async (db) => {
        if (!isBubbleId(id)) return false;
        // After any keep or call-off of yours still saving (they take this lock first), so a resent one finishes
        // before the promise is gone for good.
        await db.query("select pg_advisory_xact_lock(hashtext('keep:' || $1))", [userId]);
        await lockWithFriends(db, userId, id);
        // Whatever its rows earned is kept first, for a rollback to F7 task 1 (the star ledger keeps its rows).
        await db.query(
          `update users set stars_from_wiped = stars_from_wiped + (select coalesce(sum(p.stars_earned), 0) from bubble_members p
             join bubbles b on b.id = p.bubble_id where p.bubble_id = $2 and p.user_id = $1 and b.deleted_at is not null)
           where id = $1`,
          [userId, id],
        );
        // Deleting the bubble takes its rows and changes with it (cascade).
        const result = await db.query(
          `delete from bubbles b using bubble_members p
           where p.bubble_id = b.id and p.user_id = $1 and b.id = $2 and b.deleted_at is not null`,
          [userId, id],
        );
        return (result.rowCount ?? 0) > 0;
      });
    },
  };
}
