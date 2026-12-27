// "Catch up with Mom" after Let it go (specs/008-stars-streak "The bubbles"): while a missed promise you let go of keeps
// a friend Drifting, Today asks you to catch up with them, with no due day, as none of theirs has passed. It's a rhythm
// nudge like the one a due day makes, so a friend has one of them at most and everything that answers one answers this.
import { onBreakOn, stretchOf } from "../../rules/rhythm.js";
import { letGoStands } from "../../rules/tag.js";
import type { Db } from "../promises/read.js";
import { lastCountedOf, type CountedFriend } from "../streak/count.js";
import { dueBubbleAgain } from "./due-bubble.js";
import { rhythmFriends } from "./renew.js";

interface OpenBubble {
  friend_id: string;
  id: string;
  due_on: string | null;
}

// Makes each friend's bubble what it should be today, from how the flame's count found them. So letting go, its Undo, a
// catch-up on an earlier day and a due day that comes need nothing of their own, and running it twice changes nothing.
// The caller's transaction holds your 'keep:' lock.
export async function syncLetGoBubbles(db: Db, userId: string, friends: CountedFriend[], today: string): Promise<void> {
  const open = await db.query<OpenBubble>(
    `select p.friend_id, b.id, b.due_on::text as due_on from bubble_members p join bubbles b on b.id = p.bubble_id
     where p.user_id = $1 and p.state = 'open' and p.nudge_key = 'rhythm:' || p.friend_id and b.kind = 'nudge' and b.deleted_at is null`,
    [userId],
  );
  const bubbleOf = new Map(open.rows.map((b) => [b.friend_id, b]));
  const drifting = new Set(friends.filter((f) => letGoStands(f.misses, lastCountedOf(f))).map((f) => f.friendId));
  const toCheck = friends.filter((f) => f.removedOn === null && (drifting.has(f.friendId) || bubbleOf.get(f.friendId)?.due_on === null));
  const rhythms = await rhythmFriends(
    db,
    userId,
    toCheck.map((f) => f.friendId),
  );
  for (const [friendId, rhythm] of rhythms) {
    // Hidden during a break, and as it was when they're back.
    if (onBreakOn(rhythm, today)) continue;
    const bubble = bubbleOf.get(friendId);
    const dueOn = stretchOf(rhythm, today)?.dueOn ?? null;
    if (dueOn !== null && dueOn <= today) {
      // Their due day came: the same bubble is about that now. With none open, the nightly job makes it.
      if (bubble?.due_on === null) {
        await db.query("update bubbles set due_on = $2::date, day = $2::date, rerolls_left = coalesce(rerolls_left, 3) where id = $1", [bubble.id, dueOn]);
      }
    } else if (!drifting.has(friendId)) {
      if (bubble?.due_on === null) {
        await db.query("update bubble_members set state = 'not_needed' where bubble_id = $1 and user_id = $2", [bubble.id, userId]);
      }
    } else if (bubble === undefined) {
      await dueBubbleAgain(db, userId, friendId, { day: today, dueOn: null });
    } else if (bubble.due_on !== null) {
      // Made for a due day still ahead: it's needed now.
      await db.query("update bubbles set due_on = null, day = $2 where id = $1", [bubble.id, today]);
    }
  }
}
