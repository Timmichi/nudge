// "Catch up with Leo" (the rhythm nudge) beside Leo's other bubbles (specs/008-stars-streak "The bubbles").
import { fallbackFor } from "../../rules/fallbacks.js";
import { dueBubbleShows } from "../../rules/rhythm.js";
import { isOnBoard } from "../../rules/today.js";
import { nudgeHidden } from "../../rules/nudges.js";
import type { Db, YourBubble } from "../promises/read.js";
import { insertNudge } from "./birthday-nudges.js";

const openWith = (bubble: YourBubble) => bubble.rows.flatMap((r) => (r.state === "open" && r.friend !== null ? [r.friend] : []));

// Your open bubbles on today's board, out of `mine`: all your open bubbles up to today, or more.
export function openToday(mine: YourBubble[], today: string): YourBubble[] {
  const board = mine.filter((b) => {
    const friend = openWith(b)[0];
    return b.state === "open" && isOnBoard(b, today, today, friend !== undefined && nudgeHidden(friend, b.nudgeType, today));
  });
  const isDueBubble = (b: YourBubble): boolean => b.kind === "nudge" && b.nudgeType === "rhythm";
  return board.filter((bubble) => {
    const friend = openWith(bubble)[0];
    const dueOn = bubble.dueOn;
    if (!isDueBubble(bubble) || friend === undefined || dueOn == null) return true;
    const others = board.filter((b) => !isDueBubble(b) && openWith(b).some((f) => f.id === friend.id));
    return dueBubbleShows(dueOn, today, {
      otherBubbleToday: others.length > 0,
      promisedForDueDay: others.some((b) => b.kind === "promise" && b.day === dueOn),
    });
  });
}

// Promising "Catch up with Leo" makes that bubble the promise, and a promise never moves the due day: so another one
// takes its place, with the next idea from the hand-written list, for when the promise doesn't stand in for it.
// Returns its id.
export async function dueBubbleAgain(db: Db, userId: string, friendId: string, was: { day: string; dueOn: string }): Promise<string> {
  const recent = await db.query<{ text: string }>(
    `select b.text from bubble_members p join bubbles b on b.id = p.bubble_id
     where p.user_id = $1 and p.friend_id = $2 and b.deleted_at is null order by b.created_at desc, b.id desc limit 10`,
    [userId, friendId],
  );
  const idea = fallbackFor(recent.rows.map((r) => r.text));
  const wanted = { nudgeType: "rhythm" as const, key: `rhythm:${friendId}`, ...was };
  return insertNudge(db, userId, friendId, wanted, { ...idea, details: "" }, 0);
}
