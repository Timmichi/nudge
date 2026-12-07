import type pg from "pg";
import { canUndo, type MemberState } from "../../rules/promises.js";
import { lockYours } from "./change.js";
import { isBubbleId, type YourBubble } from "./read.js";
import { inTransaction, reread } from "./store.js";

export type Undone = { status: "undone"; bubble: YourBubble } | { status: "not_found" } | { status: "too_late" };

export interface UndoStore {
  // Puts a move, call-off or done back as it was, the bonus and catch-ups included, for about 10 s after it and only
  // while nothing later has changed the bubble. Already undone: answered as it is. `now` is the moment.
  undo(userId: string, now: Date, id: string, changeId: string): Promise<Undone>;
}

// What a change row keeps of before (bubble_changes.old): the day and first move, or your answers and the friends'
// last catch-ups.
interface Before {
  day?: string;
  movedAt?: string | null;
  rows?: { friendId: string | null; state: MemberState; doneOn: string | null }[];
  friends?: { id: string; last_caught_up_on: string | null }[];
}

export function undoStore(pool: pg.Pool): UndoStore {
  return {
    undo(userId, now, id, changeId) {
      return inTransaction(pool, async (db) => {
        const bubble = await lockYours(db, userId, id);
        if (bubble === null || !isBubbleId(changeId)) return { status: "not_found" };
        const found = await db.query<{
          kind: string;
          old: Before;
          created_at: Date;
          undone_at: Date | null;
          later: boolean;
        }>(
          `select kind, old, created_at, undone_at,
                  exists (select 1 from bubble_changes l where l.bubble_id = c.bubble_id and l.id <> c.id
                          and l.undone_at is null and l.created_at > c.created_at) as later
           from bubble_changes c where c.id = $1 and c.bubble_id = $2 and c.user_id = $3`,
          [changeId, bubble.id, userId],
        );
        const change = found.rows[0];
        if (change === undefined) return { status: "not_found" };
        if (change.undone_at !== null) return { status: "undone", bubble };
        if (!canUndo(change.created_at, now, !change.later)) return { status: "too_late" };
        const before = change.old;
        if (change.kind === "moved") {
          await db.query("update bubbles set day = $2, moved_at = $3 where id = $1", [bubble.id, before.day, before.movedAt]);
        }
        for (const row of before.rows ?? []) {
          await db.query(
            `update bubble_members set state = $4, done_on = $5
             where bubble_id = $1 and user_id = $2 and friend_id is not distinct from $3::uuid`,
            [bubble.id, userId, row.friendId, row.state, row.doneOn],
          );
        }
        // A friend's last catch-up goes back to what it was, unless something else kept with them since is later
        // (another promise kept with Sam the same day keeps him caught up that day).
        for (const friend of before.friends ?? []) {
          await db.query(
            `update friends set last_caught_up_on = greatest($3::date,
               (select max(p.done_on) from bubble_members p where p.user_id = $1 and p.friend_id = $2 and p.state = 'done'))
             where user_id = $1 and id = $2`,
            [userId, friend.id, friend.last_caught_up_on],
          );
        }
        await db.query("update bubble_changes set undone_at = $2 where id = $1", [changeId, now]);
        return { status: "undone", bubble: await reread(db, userId, bubble.id) };
      });
    },
  };
}
