import type pg from "pg";
import { canUndo, sameWords, starsOf, type MemberState, type Stars } from "../../rules/promises.js";
import { lockYours, setFriends, writeBubble } from "./change.js";
import { factsOf, fingerprint, isBubbleId, readBubbles, type Db, type YourBubble } from "./read.js";
import { inTransaction, reread } from "./store.js";

export type Undone = { status: "undone"; bubble: YourBubble } | { status: "not_found" } | { status: "too_late" };

export interface UndoStore {
  // Puts a move, call-off or done back as it was, the bonus, stars and catch-ups included, for about 10 s after it and
  // only while nothing has changed the bubble since. Already undone: answered as it is. `now` is the moment.
  undo(userId: string, now: Date, id: string, changeId: string): Promise<Undone>;
}

// What a change row keeps (bubble_changes.old and new): every bubble value it touched by column, who was on it, your
// rows' answers before; after it, the friends it caught up and the bubble's fingerprint.
interface Before extends Record<string, unknown> {
  friendIds?: string[];
  rows?: { friendId: string | null; state: MemberState; doneOn: string | null; starsEarned: number | null }[];
}
interface After {
  after?: string;
  caughtUp?: string[];
  stars?: Stars;
}

// A friend's last catch-up, worked out again from the done rows left, so Undo never erases a later catch-up.
async function recatchUp(db: Db, userId: string, friendIds: string[]): Promise<void> {
  await db.query(
    `update friends f set last_caught_up_on = (select max(p.done_on) from bubble_members p
       where p.user_id = f.user_id and p.friend_id = f.id and p.state = 'done')
     where f.user_id = $1 and f.id = any($2::uuid[])`,
    [userId, friendIds],
  );
}

// When a promise to yourself that was paid is undone, the next one with the same words kept that day (paid nothing)
// gets its own award, bonus only if it earned one.
async function passOnAward(db: Db, userId: string, undone: YourBubble, doneOn: string): Promise<void> {
  const others = await readBubbles(
    db,
    userId,
    "p.friend_id is null and p.done_on = $2 and p.stars_earned = 0 and b.id <> $3",
    [doneOn, undone.id],
  );
  const next = others
    .filter((b) => sameWords(b.text) === sameWords(undone.text))
    .sort((a, b) => a.createdAt.getTime() - b.createdAt.getTime())[0];
  const row = next?.rows[0];
  if (next === undefined || row === undefined) return;
  const earned = starsOf(factsOf(next), row);
  await db.query("update bubble_members set stars_earned = $3 where bubble_id = $1 and user_id = $2", [
    next.id,
    userId,
    earned.kind + earned.keptYourWord,
  ]);
}

export function undoStore(pool: pg.Pool): UndoStore {
  return {
    undo(userId, now, id, changeId) {
      return inTransaction(pool, async (db) => {
        const bubble = await lockYours(db, userId, id);
        if (bubble === null || !isBubbleId(changeId)) return { status: "not_found" };
        const found = await db.query<{ kind: string; old: Before; new: After; created_at: Date; undone_at: Date | null }>(
          "select kind, old, new, created_at, undone_at from bubble_changes where id = $1 and bubble_id = $2 and user_id = $3",
          [changeId, bubble.id, userId],
        );
        const change = found.rows[0];
        if (change === undefined) return { status: "not_found" };
        if (change.undone_at !== null) return { status: "undone", bubble };
        // Too late after about 10 s, or once anything (an edit, another answer) has changed the bubble since.
        const unchanged = change.new.after === fingerprint(bubble);
        if (!canUndo(change.created_at, now, unchanged)) return { status: "too_late" };
        const { rows, friendIds, ...columns } = change.old;
        await writeBubble(db, bubble.id, columns);
        // Anyone the move took off comes back, promised on its first day (their part earns no bonus).
        if (friendIds !== undefined && bubble.firstDay !== null) await setFriends(db, userId, bubble, friendIds, bubble.firstDay);
        for (const row of rows ?? []) {
          await db.query(
            `update bubble_members set state = $4, done_on = $5, stars_earned = $6
             where bubble_id = $1 and user_id = $2 and friend_id is not distinct from $3::uuid`,
            [bubble.id, userId, row.friendId, row.state, row.doneOn, row.starsEarned],
          );
        }
        await recatchUp(db, userId, change.new.caughtUp ?? []);
        // A paid promise to yourself undone: the next one with its words that day gets its award.
        const self = bubble.rows.find((r) => r.friend === null && r.doneOn !== null);
        const wasPaid = (change.new.stars?.kind ?? 0) + (change.new.stars?.keptYourWord ?? 0) > 0;
        if (change.kind === "done" && wasPaid && self?.doneOn) await passOnAward(db, userId, bubble, self.doneOn);
        await db.query("update bubble_changes set undone_at = $2 where id = $1", [changeId, now]);
        return { status: "undone", bubble: await reread(db, userId, bubble.id) };
      });
    },
  };
}
