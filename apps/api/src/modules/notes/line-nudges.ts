// Ending a nudge from your note (specs/015-notes, "How you see and fix what Nudge used"): deleting its page, removing
// its tag or fixing its date ends the open nudge (not_needed: nothing earned or lost, and the day can still clear).
// Deleting the line itself does the same in migration 0033's trigger, however the line goes. Runs in the caller's
// transaction.
import type { Db } from "./pages.js";

// Ends your open nudges from these lines (a promise you made from one stays): only `friendId`'s when given, and only those from the date `on` when given
// (their key's last part, note:<friend>:<line>:<date>).
export async function endLineNudges(db: Db, userId: string, lineIds: string[], only: { friendIds?: string[]; on?: string } = {}): Promise<void> {
  await db.query(
    `update bubble_members m set state = 'not_needed'
     from bubbles b
     where b.id = m.bubble_id and m.user_id = $1 and m.state = 'open' and b.kind = 'nudge' and b.from_line = any($2::uuid[])
       and m.nudge_key like 'note:%'
       and ($3::uuid[] is null or m.friend_id = any($3::uuid[])) and ($4::text is null or split_part(m.nudge_key, ':', 4) = $4)`,
    [userId, lineIds, only.friendIds ?? null, only.on ?? null],
  );
}
