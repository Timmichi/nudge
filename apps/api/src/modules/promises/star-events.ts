// The star ledger (specs/008-stars-streak, "The tables"). Until task 2 switches the total to it, every write of a row's
// stars_earned writes that row's star_events too, in the same transaction, so the two never disagree.
import type { Stars } from "../../rules/promises.js";
import type { CountsAs } from "../../rules/stars.js";
import type { Db } from "./read.js";

// One of your rows on a bubble: the friend it's for, or null for a promise to yourself.
interface Part {
  userId: string;
  bubbleId: string;
  friendId: string | null;
}

// What that row earned when done: its kind's stars and Kept your word, on the day it was done. Worth and amount are
// both what it earned (the limits come with task 2). A row that earned nothing still gets its kind row, at 0, so the
// ledger has every done row; the bonus row only when there is a bonus. A row already in the ledger keeps its own (and
// its created_at, its place in done order) with the new amounts.
export async function recordStars(db: Db, part: Part, earned: { stars: Stars; kind: CountsAs; day: string }): Promise<void> {
  const reasons: ["kind" | "kept_your_word", number][] = [
    ["kind", earned.stars.kind],
    ["kept_your_word", earned.stars.keptYourWord],
  ];
  for (const [reason, amount] of reasons) {
    if (reason === "kept_your_word" && amount === 0) {
      await db.query(
        `delete from star_events where user_id = $1 and bubble_id = $2 and friend_id is not distinct from $3::uuid
           and reason = 'kept_your_word'`,
        [part.userId, part.bubbleId, part.friendId],
      );
      continue;
    }
    await db.query(
      `insert into star_events (user_id, bubble_id, friend_id, reason, worth, amount, kind, source, day)
       values ($1, $2, $3, $4, $5, $5, $6, 'bubble', $7)
       on conflict (user_id, bubble_id, friend_id, reason) where bubble_id is not null
       do update set worth = excluded.worth, amount = excluded.amount, kind = excluded.kind, day = excluded.day`,
      [part.userId, part.bubbleId, part.friendId, reason, amount, earned.kind, earned.day],
    );
  }
}

// That row's stars taken back (Undo): its rows leave the ledger.
export async function forgetStars(db: Db, part: Part): Promise<void> {
  await db.query("delete from star_events where user_id = $1 and bubble_id = $2 and friend_id is not distinct from $3::uuid", [
    part.userId,
    part.bubbleId,
    part.friendId,
  ]);
}
