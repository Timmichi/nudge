// Nudge's ideas for a friend who's due (just-in-time nudges from your notes): the suggestion on "Catch up with Leo", never
// bubbles of their own (specs/008-stars-streak "The bubbles"; due-bubble.ts shows them). They run inside the caller's transaction.
import { boardOrder } from "../../rules/today.js";
import { readBubbles, type Db, type YourBubble } from "../promises/read.js";

// The idea whose words "Catch up with Leo" has: the longest waiting of Leo's, unless you typed your own.
export const ideaShown = (dueBubble: YourBubble, ideas: YourBubble[], today: string): YourBubble | undefined =>
  dueBubble.writtenBy === "you" ? undefined : boardOrder(ideas, today)[0];

// "Catch up with Leo" as Today shows it.
export function withIdea(dueBubble: YourBubble, ideas: YourBubble[], today: string): YourBubble {
  const idea = ideaShown(dueBubble, ideas, today);
  if (idea === undefined) return dueBubble;
  const { text, details, countsAs, writtenBy } = idea;
  return { ...dueBubble, text, details, countsAs, writtenBy };
}

// A friend's ideas on today's board.
export const openIdeas = (db: Db, userId: string, friendId: string, today: string): Promise<YourBubble[]> =>
  readBubbles(db, userId, "p.state = 'open' and p.friend_id = $2 and b.kind = 'nudge' and b.nudge_type = 'just_in_time' and b.day = $3", [
    friendId,
    today,
  ]);

// Ends a friend's open ideas up to `today` (not_needed: nothing earned or lost), once their due bubble has been answered or
// has newer words. Returns their bubbles, for Undo.
export async function endIdeas(db: Db, userId: string, friendId: string, today: string): Promise<string[]> {
  const ended = await db.query<{ bubble_id: string }>(
    `update bubble_members p set state = 'not_needed' from bubbles b
     where b.id = p.bubble_id and p.user_id = $1 and p.friend_id = $2 and p.state = 'open'
       and b.kind = 'nudge' and b.nudge_type = 'just_in_time' and b.day <= $3::date
     returning p.bubble_id`,
    [userId, friendId, today],
  );
  return ended.rows.map((r) => r.bubble_id);
}

export async function reopenIdeas(db: Db, userId: string, bubbleIds: string[]): Promise<void> {
  await db.query("update bubble_members set state = 'open' where user_id = $1 and bubble_id = any($2::uuid[]) and state = 'not_needed'", [
    userId,
    bubbleIds,
  ]);
}
