// The star ledger (specs/008-stars-streak, "The tables"): what every done row was worth and paid, read for the limits
// and the total. Every write of a row's stars_earned writes that row's star_events too, in the same transaction, so a
// rollback to task 1 (which reads stars_earned) sees the same total.
import { addDays } from "../../rules/today.js";
import { award, earlierFor, FIRST_FRIEND_STARS, repay, weekOf, type Award, type CountsAs, type NoneBecause, type Part, type Stars } from "../../rules/stars.js";
import type { Db } from "./read.js";

// One of your rows on a bubble: the friend it's for (null: a promise to yourself, from before
// every promise was for a friend).
interface Row {
  userId: string;
  bubbleId: string;
  friendId: string | null;
}

// A part of the ledger as it was read: its bubble (null once wiped) and when it was first written, for done order.
export interface Stored extends Part {
  bubbleId: string | null;
  key: string;
  // Its bubble or its row was wiped (Delete now, a friend deleted for good), so there's no stars_earned left to write,
  // or it's from a promise to yourself, which is never read any more: Undo leaves what it paid as it is.
  stays: boolean;
}

// The parts of your ledger in `day`'s week, in done order (first written first). A part is a bubble's kind and Kept
// your word rows for one friend; once the bubble is wiped, the two rows still share their friend, day and created_at.
export async function weekParts(db: Db, userId: string, day: string): Promise<Stored[]> {
  const monday = weekOf(day);
  const rows = await db.query<{
    id: string;
    bubble_id: string | null;
    friend_id: string | null;
    reason: "kind" | "kept_your_word";
    worth: number;
    amount: number;
    day: string;
    created_at: string;
    stays: boolean;
  }>(
    `select e.id, e.bubble_id, e.friend_id, e.reason, e.worth, e.amount, e.day::text as day,
            e.created_at::text as created_at, m.user_id is null or e.friend_id is null as stays
     from star_events e
       left join bubble_members m on m.bubble_id = e.bubble_id and m.user_id = e.user_id and m.friend_id is not distinct from e.friend_id
     where e.user_id = $1 and e.day between $2::date and $3::date
     order by e.created_at, e.id`,
    [userId, monday, addDays(monday, 6)],
  );
  const parts = new Map<string, Stored>();
  for (const r of rows.rows) {
    const key = r.bubble_id === null ? `wiped ${r.friend_id ?? ""} ${r.day} ${r.created_at}` : `${r.bubble_id} ${r.friend_id ?? ""}`;
    const part = parts.get(key) ?? {
      key,
      bubbleId: r.bubble_id,
      friendId: r.friend_id,
      day: r.day,
      worth: { kind: 0, keptYourWord: 0 },
      paid: { kind: 0, keptYourWord: 0 },
      stays: r.stays,
    };
    const field = r.reason === "kind" ? "kind" : "keptYourWord";
    part.worth[field] += r.worth;
    part.paid[field] += r.amount;
    parts.set(key, part);
  }
  return [...parts.values()];
}

// Pays a row done on `day` (worth: what it's worth before any limit) within the limits, given the week's parts so
// far, which it joins. Writes its ledger rows and its stars_earned.
export async function payStars(
  db: Db,
  row: Row,
  done: { worth: Stars; kind: CountsAs; day: string },
  week: Stored[],
): Promise<Award> {
  const paid = award(done.worth, earlierFor(row.friendId, done.day, week));
  week.push({ key: `${row.bubbleId} ${row.friendId ?? ""}`, bubbleId: row.bubbleId, friendId: row.friendId, day: done.day, worth: done.worth, paid: paid.paid, stays: false });
  await recordStars(db, row, { ...done, paid: paid.paid });
  return paid;
}

// A row's ledger rows and stars_earned: its kind row always (so the ledger has every done row), its Kept your word row
// when there's a bonus to earn. One created_at for both (one part, even once wiped), in done order: the clock (keeps
// take turns, the keep lock), at least 1 ms after your last row so one keep's rows never tie; kept on a resend.
export async function recordStars(db: Db, row: Row, done: { worth: Stars; paid: Stars; kind: CountsAs; day: string }): Promise<void> {
  if (done.worth.keptYourWord === 0) {
    await db.query(
      `delete from star_events where user_id = $1 and bubble_id = $2 and friend_id is not distinct from $3::uuid
         and reason = 'kept_your_word'`,
      [row.userId, row.bubbleId, row.friendId],
    );
  }
  await db.query(
    `with now as materialized (
       select greatest(clock_timestamp()::timestamptz(3), (select max(created_at) from star_events where user_id = $1) + interval '1 millisecond') as at
     )
     insert into star_events (user_id, bubble_id, friend_id, reason, worth, amount, kind, source, day, created_at)
     select $1, $2, $3, r.reason, r.worth, r.amount, $8, 'bubble', $9, now.at
     from (values ('kind', $4::int, $5::int), ('kept_your_word', $6::int, $7::int)) as r (reason, worth, amount), now
     where r.reason = 'kind' or r.worth > 0
     on conflict (user_id, bubble_id, friend_id, reason) where bubble_id is not null
     do update set worth = excluded.worth, amount = excluded.amount, kind = excluded.kind, day = excluded.day`,
    [row.userId, row.bubbleId, row.friendId, done.worth.kind, done.paid.kind, done.worth.keptYourWord, done.paid.keptYourWord, done.kind, done.day],
  );
  await db.query(
    "update bubble_members set stars_earned = $4 where bubble_id = $1 and user_id = $2 and friend_id is not distinct from $3::uuid",
    [row.bubbleId, row.userId, row.friendId, done.paid.kind + done.paid.keptYourWord],
  );
}

// The stars for your first friend, in the transaction that adds a friend. The ledger holds one such row per account and it
// is never taken back, so a later friend, or the same one deleted and added again, pays nothing.
export async function payFirstFriend(db: Db, userId: string): Promise<void> {
  await db.query(
    `insert into star_events (user_id, reason, worth, amount, source) values ($1, 'first_friend', $2, $2, 'first_friend')
     on conflict (user_id) where reason = 'first_friend' do nothing`,
    [userId, FIRST_FRIEND_STARS],
  );
}

// That row's stars taken back (Undo): its rows leave the ledger.
export async function forgetStars(db: Db, row: Row): Promise<void> {
  await db.query("delete from star_events where user_id = $1 and bubble_id = $2 and friend_id is not distinct from $3::uuid", [
    row.userId,
    row.bubbleId,
    row.friendId,
  ]);
}

// After Undo took the `undone` parts (keys) out of the week's ledger, each part done after them pays again from what's
// left (rules/stars.ts repay); its ledger rows and stars_earned take the new amounts. A wiped part stays as it was
// paid (it has no stars_earned to write), and still counts toward the limits.
export async function repayAfterUndo(db: Db, userId: string, week: Stored[], undone: string[]): Promise<void> {
  let parts = week;
  for (const key of undone) {
    const at = parts.findIndex((p) => p.key === key);
    if (at !== -1) parts = repay(parts, at, (p) => p.stays);
  }
  for (const part of parts) {
    const was = week.find((p) => p.key === part.key);
    if (part.stays || was === undefined) continue;
    if (was.paid.kind === part.paid.kind && was.paid.keptYourWord === part.paid.keptYourWord) continue;
    for (const [reason, amount] of [["kind", part.paid.kind], ["kept_your_word", part.paid.keptYourWord]] as const) {
      await db.query(
        `update star_events set amount = $5
         where user_id = $1 and bubble_id = $2 and friend_id is not distinct from $3::uuid and reason = $4`,
        [userId, part.bubbleId, part.friendId, reason, amount],
      );
    }
    await db.query(
      "update bubble_members set stars_earned = $4 where bubble_id = $1 and user_id = $2 and friend_id is not distinct from $3::uuid",
      [part.bubbleId, userId, part.friendId, part.paid.kind + part.paid.keptYourWord],
    );
  }
}

// What a keep's rows paid in all, for the done answer: the stars, why none were added when none were (the week's 400
// first, as the pill says "Full week of stars"), and whether one of them reached the 400.
export interface Paid extends Stars {
  noneBecause: NoneBecause | null;
  weekFull: boolean;
}
export function paidInAll(awards: Award[]): Paid {
  const kind = awards.reduce((total, a) => total + a.paid.kind, 0);
  const keptYourWord = awards.reduce((total, a) => total + a.paid.keptYourWord, 0);
  const why = awards.map((a) => a.noneBecause);
  const noneBecause = kind + keptYourWord > 0 ? null : why.includes("week_full") ? "week_full" : (why[0] ?? null);
  return { kind, keptYourWord, noneBecause, weekFull: awards.some((a) => a.weekFull) };
}
