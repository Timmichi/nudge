// Each friend's pips when a day settles (nudge-rebuild-spec F7 "Pips"; rules/pips.ts): up one for every 3 separate
// days you did something for them, down for a broken promise, a rhythm running out or overdue, and back for a make-up.
// Runs inside settleDay's transaction. Every query is by your own account id.
import { daySql } from "../../rules/day.js";
import { dayEndsAt } from "../../rules/checkin.js";
import { pipsForDay, rhythmLoss, type FriendDay } from "../../rules/pips.js";
import { addDays } from "../../rules/today.js";
import type { Db } from "../promises/read.js";
import { rhythmFriends } from "../nudges/renew.js";
import type { DaySettled, You } from "./settle.js";

// Your friends something was done for on `from` to `to` (a done, "We caught up", "I went anyway"), with the days.
export async function doneFor(db: Db, you: You, from: string, to: string): Promise<Map<string, Set<string>>> {
  const rows = await db.query<{ friend_id: string; done_on: string }>(
    `select distinct p.friend_id, p.done_on::text as done_on from bubble_members p join bubbles b on b.id = p.bubble_id
     where p.user_id = $1 and p.friend_id is not null and p.done_on between $2 and $3
       and p.state in ('done', 'friend_cancelled') and b.deleted_at is null`,
    [you.id, from, to],
  );
  const days = new Map<string, Set<string>>();
  for (const r of rows.rows) days.set(r.friend_id, (days.get(r.friend_id) ?? new Set()).add(r.done_on));
  return days;
}

// Each friend's pips for the day (rules/pips.ts), written with their history. A change counts on the day things
// happened: its `at` is the last moment of that day.
export async function settlePips(
  db: Db,
  you: You,
  day: string,
  broken: { bubble_id: string; friend_id: string }[],
  did: Map<string, Set<string>>,
): Promise<DaySettled["pips"]> {
  // last_change: the last change that used up progress (a make-up's pip back isn't a gain), or the day before the
  // friend was added when there's none.
  const friends = await db.query<{ id: string; pips: number; last_change: string }>(
    `select f.id, f.pips,
       coalesce((select max(${daySql("c.at", "$2")}) from pip_changes c where c.friend_id = f.id and c.reason <> 'made_up'),
                ${daySql("f.created_at", "$2")} - 1)::text as last_change
     from friends f where f.user_id = $1 and f.deleted_at is null order by f.id`,
    [you.id, you.timeZone],
  );
  const ids = friends.rows.map((f) => f.id);
  const rhythms = await rhythmFriends(db, you.id, ids);
  const at = new Date(dayEndsAt(you.timeZone, day).getTime() - 1000);
  const written: DaySettled["pips"] = [];
  for (const friend of friends.rows) {
    const rhythm = rhythms.get(friend.id);
    const losses: FriendDay["losses"] = broken
      .filter((b) => b.friend_id === friend.id)
      .map((b) => ({ reason: "broken_promise", bubbleId: b.bubble_id }));
    if (rhythm !== undefined) {
      const asOf = { ...rhythm, lastCaughtUpOn: await caughtUpBy(db, you, friend.id, rhythm.lastCaughtUpOn, day), cancelledOn: rhythm.cancelledOn.filter((d) => d <= day) };
      const reason = rhythmLoss(asOf, day, await promiseDays(db, you, friend.id, day));
      if (reason !== null) losses.push({ reason, bubbleId: null });
    }
    const since = friend.last_change;
    const earlier = await doneFor(db, you, addDays(since, 1), addDays(day, -1));
    const brokenDays = await brokenDaysWith(db, you, friend.id);
    const progress = [...(earlier.get(friend.id) ?? [])].filter((d) => !brokenDays.has(d)).length;
    const { changes } = pipsForDay({
      pips: friend.pips,
      losses,
      didSomething: did.has(friend.id),
      progress,
      madeUp: await madeUpOn(db, you, friend.id, day),
    });
    for (const change of changes) {
      await db.query(
        `insert into pip_changes (user_id, friend_id, from_pips, to_pips, reason, bubble_id, at)
         values ($1, $2, $3, $4, $5, $6, $7)`,
        [you.id, friend.id, change.from, change.to, change.reason, change.bubbleId, at],
      );
      written.push({ ...change, friendId: friend.id });
    }
    const last = changes.at(-1);
    if (last !== undefined) await db.query("update friends set pips = $3 where user_id = $1 and id = $2", [you.id, friend.id, last.to]);
  }
  return written;
}

// Their last catch-up on or before `day`: the friend row's, or, when a later one has moved it since, the latest done
// with them by then.
async function caughtUpBy(db: Db, you: You, friendId: string, last: string | null, day: string): Promise<string | null> {
  if (last === null || last <= day) return last;
  const found = await db.query<{ d: string | null }>(
    `select max(p.done_on)::text as d from bubble_members p join bubbles b on b.id = p.bubble_id
     where p.user_id = $1 and p.friend_id = $2 and p.state = 'done' and p.done_on <= $3 and b.deleted_at is null`,
    [you.id, friendId, day],
  );
  return found.rows[0]?.d ?? null;
}

// The days of their promises with you that were open when `day` ended: made by then, and still open, kept after it, or
// broken on a later day. One made since never covers a day that has passed.
async function promiseDays(db: Db, you: You, friendId: string, day: string): Promise<string[]> {
  const found = await db.query<{ day: string }>(
    `select b.day::text as day from bubble_members p join bubbles b on b.id = p.bubble_id
     where p.user_id = $1 and p.friend_id = $2 and b.kind = 'promise' and b.deleted_at is null and b.created_at < $4
       and (p.state = 'open' or p.done_on > $3::date or (p.state = 'missed' and b.day >= $3::date))`,
    [you.id, friendId, day, dayEndsAt(you.timeZone, day)],
  );
  return found.rows.map((r) => r.day);
}

// The days a promise with them broke: those days don't count toward their next pip (Q34 e).
async function brokenDaysWith(db: Db, you: You, friendId: string): Promise<Set<string>> {
  const found = await db.query<{ day: string }>(
    `select distinct b.day::text as day from bubble_members p join bubbles b on b.id = p.bubble_id
     where p.user_id = $1 and p.friend_id = $2 and p.state = 'missed' and b.kind = 'promise'`,
    [you.id, friendId],
  );
  return new Set(found.rows.map((r) => r.day));
}

// Broken promises with them made up on `day`: a promise from Pick a new day kept with them that day, within 7 days of
// being made, for a break that took a pip and hasn't given it back yet.
async function madeUpOn(db: Db, you: You, friendId: string, day: string): Promise<string[]> {
  const found = await db.query<{ id: string }>(
    `select distinct broken.id from bubbles m
     join bubble_members p on p.bubble_id = m.id and p.user_id = $1 and p.friend_id = $2
     join bubbles broken on broken.id = m.makes_up_for_bubble_id
     where p.state = 'done' and p.done_on = $3 and p.done_on <= ${daySql("m.created_at", "$4")} + 7
       and exists (select 1 from pip_changes c where c.user_id = $1 and c.friend_id = $2 and c.bubble_id = broken.id
                   and c.reason = 'broken_promise')
       and not exists (select 1 from pip_changes c where c.user_id = $1 and c.friend_id = $2 and c.bubble_id = broken.id
                       and c.reason = 'made_up')
     order by broken.id`,
    [you.id, friendId, day, you.timeZone],
  );
  return found.rows.map((r) => r.id);
}
