// What a change to a friend's birthday nudges does to the ones already made (specs/006-nudges "Birthday"). Each runs
// inside the friend change's transaction, after your 'keep:' lock.
import type { Db } from "../promises/read.js";
import { birthdayIn, type Birthday } from "../../rules/nudges.js";

// Your open birthday nudges about this friend, with the year their key names (birthday:<friend>:<year>:<part>); null
// for one with no key (a staging sample).
async function openBirthdayNudges(db: Db, userId: string, friendId: string): Promise<{ id: string; year: number | null }[]> {
  const result = await db.query<{ id: string; key: string | null }>(
    `select p.id, p.nudge_key as key from bubble_members p join bubbles b on b.id = p.bubble_id
     where p.user_id = $1 and p.friend_id = $2 and p.state = 'open' and b.kind = 'nudge' and b.nudge_type = 'birthday'`,
    [userId, friendId],
  );
  return result.rows.map((r) => ({ id: r.id, year: r.key === null ? null : Number(r.key.split(":")[2]) }));
}

// Switched on again (5e): a birthday nudge whose birthday has passed ends `not_needed`, so it never comes back late
// (when the switch went off isn't kept, so one already past then ends too), and all of them when the friend has no
// birthday any more; the rest are back on Today as they were.
export async function endPassedBirthdayNudges(
  db: Db,
  userId: string,
  friend: { id: string; birthday: Birthday | null },
  today: string,
): Promise<void> {
  const { birthday } = friend;
  const passed = (await openBirthdayNudges(db, userId, friend.id)).filter(
    (n) => birthday === null || (n.year !== null && birthdayIn(birthday, n.year) < today),
  );
  if (passed.length === 0) return;
  await db.query("update bubble_members set state = 'not_needed' where user_id = $1 and id = any($2::uuid[])", [
    userId,
    passed.map((n) => n.id),
  ]);
}
