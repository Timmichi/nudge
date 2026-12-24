import { nextRhythmNudge, type NextRhythmNudge, type RhythmFriend } from "../../rules/rhythm.js";
import type { Db } from "../promises/read.js";

// When this friend's next rhythm nudge comes, for the chat to say, from what's saved now: the last day whose nudges are
// made, their open rhythm nudge (as renew.ts finds it) and your open promises with them.
export async function rhythmNudgeComing(db: Db, userId: string, friend: RhythmFriend & { id: string }, today: string): Promise<NextRhythmNudge> {
  const found = await db.query<{ madeFor: string | null; openOn: string | null; openDueOn: string | null; promised: string[] }>(
    `select u.nudges_made_for::text as "madeFor",
            max(b.day) filter (where b.kind = 'nudge' and p.nudge_key = 'rhythm:' || p.friend_id)::text as "openOn",
            max(b.due_on) filter (where b.kind = 'nudge' and p.nudge_key = 'rhythm:' || p.friend_id)::text as "openDueOn",
            coalesce(array_agg(b.day::text) filter (where b.kind = 'promise' and b.deleted_at is null and b.day is not null), '{}') as promised
     from users u left join (bubble_members p join bubbles b on b.id = p.bubble_id)
       on p.user_id = u.id and p.friend_id = $2 and p.state = 'open'
     where u.id = $1 group by u.id`,
    [userId, friend.id],
  );
  return nextRhythmNudge(friend, today, found.rows[0] ?? { madeFor: null, openOn: null, openDueOn: null, promised: [] });
}
