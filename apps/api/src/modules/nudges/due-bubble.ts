// "Catch up with Leo" (the rhythm nudge) beside Leo's other bubbles (specs/008-stars-streak "The bubbles").
import { fallbackFor } from "../../rules/fallbacks.js";
import { dueBubbleShows } from "../../rules/rhythm.js";
import { isOnBoard } from "../../rules/today.js";
import { nudgeHidden } from "../../rules/nudges.js";
import type { Db, YourBubble } from "../promises/read.js";
import { insertNudge } from "./birthday-nudges.js";
import { withIdea } from "./ideas.js";

const openWith = (bubble: YourBubble) => bubble.rows.flatMap((r) => (r.state === "open" && r.friend !== null ? [r.friend] : []));

export const isDueBubble = (b: YourBubble): boolean => b.kind === "nudge" && b.nudgeType === "rhythm";
// Nudge's own idea, still a nudge: promised, the bubble keeps its nudgeType but is a promise.
export const isIdea = (b: YourBubble): boolean => b.kind === "nudge" && b.nudgeType === "just_in_time";

// Your open bubbles on today's board, out of `mine`: all your open bubbles up to today, or more. An idea of Nudge's for a
// friend who's due or late is never a bubble of its own: it gives "Catch up with Leo" its words, unless you typed your own.
export function openToday(mine: YourBubble[], today: string): YourBubble[] {
  const board = mine.filter((b) => {
    const friend = openWith(b)[0];
    return b.state === "open" && isOnBoard(b, today, today, friend !== undefined && nudgeHidden(friend, b.nudgeType, today));
  });
  // One without a due day is there because you let go of a promise (let-go-bubble.ts), so it always waits for you.
  const isDue = (b: YourBubble): boolean => isDueBubble(b) && (b.dueOn == null || b.dueOn <= today);
  const isMissed = (b: YourBubble): boolean => b.kind === "promise" && b.day !== null && b.day < today;
  const waiting = new Set(board.filter((b) => isDue(b) || isMissed(b)).flatMap((b) => openWith(b).map((f) => f.id)));
  const ideas = board.filter((b) => isIdea(b) && openWith(b).some((f) => waiting.has(f.id)));
  return board.flatMap((bubble) => {
    if (ideas.includes(bubble)) return [];
    const friend = openWith(bubble)[0];
    const dueOn = bubble.dueOn;
    if (!isDueBubble(bubble) || friend === undefined) return [bubble];
    const his = (b: YourBubble): boolean => openWith(b).some((f) => f.id === friend.id);
    if (dueOn != null && !dueBubbleShows(dueOn, today, board.some((b) => b.kind === "promise" && b.day === dueOn && his(b)))) return [];
    return [withIdea(bubble, ideas.filter(his), today)];
  });
}

// Promising "Catch up with Leo" makes that bubble the promise, and a promise never moves the due day: so another one
// takes its place, with the next idea from the hand-written list, for when the promise doesn't stand in for it.
// Returns its id. Letting go of a promise makes one the same way (let-go-bubble.ts).
export async function dueBubbleAgain(db: Db, userId: string, friendId: string, was: { day: string; dueOn: string | null }): Promise<string> {
  const recent = await db.query<{ text: string }>(
    `select b.text from bubble_members p join bubbles b on b.id = p.bubble_id
     where p.user_id = $1 and p.friend_id = $2 and b.deleted_at is null order by b.created_at desc, b.id desc limit 10`,
    [userId, friendId],
  );
  const idea = fallbackFor(recent.rows.map((r) => r.text));
  const wanted = { nudgeType: "rhythm" as const, key: `rhythm:${friendId}`, ...was };
  return insertNudge(db, userId, friendId, wanted, { ...idea, details: "" }, 0);
}
