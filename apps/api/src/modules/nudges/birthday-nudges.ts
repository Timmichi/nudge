// What a change to a friend's birthday or birthday nudges does to their birthday nudges (specs/006-nudges "Birthday"),
// and saving one nudge Nudge made. Each runs inside the caller's transaction, after your 'keep:' lock.
import type { Db } from "../promises/read.js";
import { birthdayIn, birthdayNudges, birthdayNudgesToCome, nextBirthday, WEEK_BEFORE, type Birthday, type BirthdayNudgeToCome, type Wanted } from "../../rules/nudges.js";
import { onBreakOn } from "../../rules/rhythm.js";
import type { CountsAs } from "../../rules/stars.js";
import { addDays, dayNumber } from "../../rules/today.js";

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

// "Catch up with Mom" after a promise you let go of: a rhythm nudge with no due day (let-go-bubble.ts).
export interface LetGoWanted {
  nudgeType: "rhythm";
  key: string;
  day: string;
  dueOn: null;
}

// Saves one nudge Nudge made, in Nudge's words, keyed so it's never made twice, with the note line it came from. Its
// details stay empty for you to fill in (specs/006-nudges). `order` puts nudges saved in one
// transaction a millisecond apart, in the pick order: one transaction has one now(), and Today breaks ties by arrival.
export async function insertNudge(
  db: Db,
  userId: string,
  friendId: string,
  wanted: Wanted | LetGoWanted,
  words: { text: string; countsAs: CountsAs },
  order: number,
): Promise<string> {
  const row = await db.query<{ bubble_id: string }>(
    `with bubble as (
       insert into bubbles (kind, nudge_type, text, details, counts_as, day, due_on, rerolls_left, written_by,
                            created_at, from_line)
       values ('nudge', $1, $2, $3, $4, $5, $6,
               case when $1 = 'rhythm' and exists (select 1 from friends where id = $8 and rhythm_days is not null) then 3 end,
               'nudge', now() + make_interval(secs => $10::int / 1000.0), $11)
       returning id)
     insert into bubble_members (bubble_id, user_id, friend_id, nudge_key)
     select id, $7, $8, $9 from bubble returning bubble_id`,
    [
      wanted.nudgeType,
      words.text,
      "",
      words.countsAs,
      wanted.day,
      wanted.nudgeType === "rhythm" ? wanted.dueOn : null,
      userId,
      friendId,
      wanted.key,
      order,
      wanted.nudgeType === "just_in_time" ? wanted.lineId : null,
    ],
  );
  const bubbleId = row.rows[0]?.bubble_id;
  if (bubbleId === undefined) throw new Error("saving a nudge returned no row");
  return bubbleId;
}

// A friend as the birthday rules need them.
export interface BirthdayFriend {
  id: string;
  birthday: Birthday | null;
  birthdayNudges: boolean;
  breakStartedOn: string | null;
  breakUntil: string | null;
}

// Their birthday nudge's new day once the birthday is `birthday` (that year's), or null when it has passed: the day's
// own nudge on the birthday; the week-before one 7 days before, or today if that has gone and the birthday is still 2 or
// more days away (5c).
function newDay(part: string, birthday: string, today: string): string | null {
  if (part === "day") return birthday >= today ? birthday : null;
  const weekBefore = addDays(birthday, -WEEK_BEFORE);
  if (weekBefore >= today) return weekBefore;
  return dayNumber(birthday) - dayNumber(today) >= 2 ? today : null;
}

// A birthday changed or cleared (specs/006-nudges "One set of rules"): each of this friend's birthday nudges not yet
// answered whose date moved follows it. Its new day passed, or the birthday cleared, an open one ends `not_needed`;
// a day still to come re-dates that same row and reopens it, so its key never brings back one you answered. One whose
// birthday is no longer the next (moved across New Year: a January birthday's row, now in December) ends too, for the
// night to make the right year's. A change to the year alone moves nothing.
export async function followBirthday(
  db: Db,
  userId: string,
  friendId: string,
  was: Birthday | null,
  now: Birthday | null,
  today: string,
): Promise<void> {
  const rows = await db.query<{ id: string; bubble_id: string; key: string; state: string }>(
    `select p.id, p.bubble_id, p.nudge_key as key, p.state from bubble_members p join bubbles b on b.id = p.bubble_id
     where p.user_id = $1 and p.friend_id = $2 and p.state in ('open', 'not_needed') and b.kind = 'nudge'
       and b.nudge_type = 'birthday' and p.nudge_key like 'birthday:%'`,
    [userId, friendId],
  );
  for (const row of rows.rows) {
    const [, , year, part] = row.key.split(":");
    if (year === undefined || part === undefined) continue;
    if (was !== null && now !== null && birthdayIn(was, Number(year)) === birthdayIn(now, Number(year))) continue;
    const birthday = now === null ? null : birthdayIn(now, Number(year));
    const next = now === null ? null : nextBirthday(now, today);
    const day = birthday === null || next === null || birthday > next ? null : newDay(part, birthday, today);
    if (day === null) {
      if (row.state === "open") await db.query("update bubble_members set state = 'not_needed' where id = $1", [row.id]);
      continue;
    }
    await db.query("update bubbles set day = $2 where id = $1", [row.bubble_id, day]);
    await db.query("update bubble_members set state = 'open' where id = $1", [row.id]);
  }
}

// The nudges still to come for this friend's next birthday (birthdayNudgesToCome), for the chat to say.
export async function birthdayNudgesComing(db: Db, userId: string, friend: BirthdayFriend, today: string): Promise<BirthdayNudgeToCome[]> {
  const found = await db.query<{ made_for: string | null; key: string | null; open_on: string | null }>(
    `select u.nudges_made_for::text as made_for, p.nudge_key as key, case when p.state = 'open' then b.day::text end as open_on
     from users u left join (bubble_members p join bubbles b on b.id = p.bubble_id)
       on p.user_id = u.id and p.friend_id = $2 and p.nudge_key like 'birthday:%'
     where u.id = $1`,
    [userId, friend.id],
  );
  const made = found.rows.flatMap(({ key, open_on }) => (key === null ? [] : [{ key, openOn: open_on }]));
  return birthdayNudgesToCome(friend, today, found.rows[0]?.made_for ?? null, made);
}

// Saving a birthday that falls today, or on a coming day already prepared, makes that day's "Text happy birthday" at
// once, so one saved on the day (or at 2:30 AM) isn't skipped; switching birthday nudges on does the same. The
// week-before nudge keeps the next-night rule (5c). By the night's rules: none during a break, or with the switch off.
export async function birthdayNudgeNow(db: Db, userId: string, friend: BirthdayFriend, today: string): Promise<void> {
  if (friend.birthday === null) return;
  const day = nextBirthday(friend.birthday, today);
  const you = await db.query<{ made_for: string | null }>(
    "select nudges_made_for::text as made_for from users where id = $1",
    [userId],
  );
  const madeFor = you.rows[0]?.made_for ?? null;
  if (day !== today && (madeFor === null || day > madeFor)) return;
  if (onBreakOn(friend, day)) return;
  const keys = await db.query<{ key: string }>(
    "select nudge_key as key from bubble_members where user_id = $1 and friend_id = $2 and nudge_key like 'birthday:%'",
    [userId, friend.id],
  );
  const wanted = birthdayNudges(friend, day, new Set(keys.rows.map((k) => k.key))).filter((w) => w.onTheDay);
  for (const [order, w] of wanted.entries()) await insertNudge(db, userId, friend.id, w, w, order);
}
