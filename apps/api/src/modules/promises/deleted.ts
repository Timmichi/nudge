import type pg from "pg";
import { deleteRefusal, restoredState } from "../../rules/promises.js";
import { addDays } from "../../rules/today.js";
import { todayIn } from "../friends/standing.js";
import { lockWithFriends, lockYours } from "./change.js";
import { isBubbleId, readBubble, readBubbles, type Db, type YourBubble } from "./read.js";
import { inTransaction, reread } from "./store.js";

// Recently deleted keeps a promise this many days; the hourly job wipes it the day after (wipedOn).
export const KEPT_DAYS = 30;

// A promise in Recently deleted, with the local day it was deleted.
export interface DeletedPromise {
  bubble: YourBubble;
  deletedAt: Date;
  deletedOn: string;
}

export type Deleted = { status: "deleted" } | { status: "not_found" } | { status: "not_open" | "on_its_day" | "in_check_in" };

export interface DeletedStore {
  // Moves an open promise, before its day, to Recently deleted. Already there: nothing new.
  remove(userId: string, today: string, now: Date, id: string): Promise<Deleted>;
  // Brings it back; one whose day has passed comes back called off, so restoring never breaks a promise. Not
  // deleted: answered as it is.
  restore(userId: string, today: string, id: string): Promise<YourBubble | null>;
  // Your promises in Recently deleted, newest first, with the day each was deleted in `timeZone`; none past its wipe day
  // (`today`), whether or not the job has run yet.
  recentlyDeleted(userId: string, timeZone: string, today: string): Promise<DeletedPromise[]>;
  // Gone for good ("Delete now"); false when it isn't yours or isn't in Recently deleted.
  deleteNow(userId: string, id: string): Promise<boolean>;
}

// The day a promise deleted on `deletedOn` is wiped: kept 30 days, gone on the 31st.
export const wipedOn = (deletedOn: string): string => addDays(deletedOn, KEPT_DAYS + 1);

export function deletedStore(pool: pg.Pool): DeletedStore {
  return {
    remove(userId, today, now, id) {
      return inTransaction(pool, async (db) => {
        const bubble = await lockYours(db, userId, id);
        if (bubble === null) return (await readBubble(db, userId, id))?.deletedAt ? { status: "deleted" } : { status: "not_found" };
        if (bubble.kind !== "promise" || bubble.day === null) return { status: "not_open" };
        // An open promise from an earlier day waits for the check-in (F7).
        if (bubble.state === "open" && bubble.day < today) return { status: "in_check_in" };
        const refusal = deleteRefusal(bubble.day, today, bubble.state === "open");
        if (refusal !== null) return { status: refusal };
        // A make-up that's deleted no longer makes its promise up, so that one can be made up again.
        await db.query("update bubbles set deleted_at = $2, makes_up_for_bubble_id = null where id = $1", [bubble.id, now]);
        return { status: "deleted" };
      });
    },
    restore(userId, today, id) {
      return inTransaction(pool, async (db) => {
        if (!isBubbleId(id)) return null;
        await lockWithFriends(db, userId, id);
        const bubble = await readBubble(db, userId, id);
        if (bubble === null || bubble.deletedAt === null || bubble.day === null) return bubble;
        // From its wipe day on it's gone, whether or not the job has run yet.
        if (today >= wipedOn(todayIn(await timeZoneOf(db, userId), bubble.deletedAt).date)) return null;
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
    async recentlyDeleted(userId, timeZone, today) {
      const bubbles = await readBubbles(pool, userId, "b.deleted_at is not null");
      return bubbles
        .flatMap((bubble) => (bubble.deletedAt === null ? [] : [{ bubble, deletedAt: bubble.deletedAt }]))
        .sort((a, b) => b.deletedAt.getTime() - a.deletedAt.getTime())
        .map(({ bubble, deletedAt }) => ({ bubble, deletedAt, deletedOn: todayIn(timeZone, deletedAt).date }))
        .filter(({ deletedOn }) => wipedOn(deletedOn) > today);
    },
    deleteNow(userId, id) {
      return inTransaction(pool, async (db) => {
        if (!isBubbleId(id)) return false;
        // After any keep or call-off of yours still saving (they take this lock first), so a resent one finishes
        // before the promise is gone for good.
        await db.query("select pg_advisory_xact_lock(hashtext('keep:' || $1))", [userId]);
        await lockWithFriends(db, userId, id);
        // Whatever its rows earned is kept first, so deleting never takes back stars.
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

async function timeZoneOf(db: Db, userId: string): Promise<string> {
  const found = await db.query<{ time_zone: string }>("select time_zone from users where id = $1", [userId]);
  const zone = found.rows[0]?.time_zone;
  if (zone === undefined) throw new Error(`no account ${userId}`);
  return zone;
}
