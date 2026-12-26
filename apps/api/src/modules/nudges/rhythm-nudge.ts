import { nextRhythmNudge, type NextRhythmNudge, type RhythmFriend, type RhythmNudgeNow } from "../../rules/rhythm.js";
import { readBubbles, type Db, type YourBubble } from "../promises/read.js";
import { openToday } from "./due-bubble.js";

// When this friend's next rhythm nudge comes, for the chat to say, from what's saved now: the last day whose nudges are
// made, their open rhythm nudge (as renew.ts finds it), your open promises with them, and what Today shows for them.
export async function rhythmNudgeComing(db: Db, userId: string, friend: RhythmFriend & { id: string }, today: string): Promise<NextRhythmNudge> {
  const found = await db.query<Omit<RhythmNudgeNow, "behindAnother">>(
    `select u.nudges_made_for::text as "madeFor",
            max(b.day) filter (where b.kind = 'nudge' and p.nudge_key = 'rhythm:' || p.friend_id)::text as "openOn",
            max(b.due_on) filter (where b.kind = 'nudge' and p.nudge_key = 'rhythm:' || p.friend_id)::text as "openDueOn",
            coalesce(array_agg(b.day::text) filter (where b.kind = 'promise' and b.deleted_at is null and b.day is not null), '{}') as promised
     from users u left join (bubble_members p join bubbles b on b.id = p.bubble_id)
       on p.user_id = u.id and p.friend_id = $2 and p.state = 'open'
     where u.id = $1 group by u.id`,
    [userId, friend.id],
  );
  const now = found.rows[0] ?? { madeFor: null, openOn: null, openDueOn: null, promised: [] };
  const mine = await readBubbles(db, userId, "p.state = 'open' and p.friend_id = $2 and b.deleted_at is null and b.day <= $3", [friend.id, today]);
  const board = openToday(mine, today);
  const due = (b: YourBubble): boolean => b.nudgeType === "rhythm" && b.kind === "nudge" && b.dueOn != null && b.dueOn <= today;
  return nextRhythmNudge(friend, today, { ...now, behindAnother: board.length > 0 && mine.some(due) && !board.some(due) });
}
