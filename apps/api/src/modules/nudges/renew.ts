// What a catch-up, or a "Sam cancelled", does to each friend's rhythm and their open rhythm nudge (specs/006-nudges
// "Any catch-up"; rules/rhythm.ts renew): a "less often" change waiting for it starts, a "more often" due day is done
// with, and the open rhythm nudge floats off (not_needed) or is re-dated. Runs inside the caller's transaction, before
// the catch-up itself is written, so it reads each friend as they were; Undo puts back what it changed (restore).
import { daySql } from "../../rules/day.js";
import { afterBreak, changeRhythm, renew, stretchOf, type RhythmFriend } from "../../rules/rhythm.js";
import { cancelledOnSql, firstNameShared, shortNameOf } from "../friends/friends.js";
import type { Db } from "../promises/read.js";
import { endIdeas, reopenIdeas } from "./ideas.js";
import { NO_DRAFT } from "../show-up/no-draft.js";

// A friend's rhythm and their open rhythm nudge as they were before, kept on the change row for Undo.
export interface RhythmBefore {
  friendId: string;
  rhythmDays: number | null;
  rhythmDueOn: string | null;
  nextRhythmDays: number | null;
  // What renew did to it: closed it (not_needed), or re-dated it (still open; `day` and `dueOn` as they were).
  nudge: { bubbleId: string; dueOn: string | null; day?: string | null; did: "closed" | "redated" } | null;
  // Nudge's ideas for them it ended with the due bubble they were the suggestion on (ideas.ts).
  ideas?: string[];
  // How many rhythm-sheet changes (friend_changes, kind rhythm) the friend had when the catch-up renewed them, so Undo
  // can tell one made since. A count, not the newest row: rows are only ever added, and a count doesn't depend on
  // which transaction's clock stamped them. Change rows saved before it was kept are past Undo's 10 seconds.
  rhythmChanges?: number;
}

// A rhythm nudge another catch-up made unnecessary: it floats off, and the done answer says whose rhythm renewed.
export interface Floated {
  friendId: string;
  shortName: string;
  // The new stretch's due day.
  nextDueOn: string | null;
  // False with rhythm None, which only "Catch up with Mom" after a promise you let go of comes with: nothing renewed.
  hasRhythm: boolean;
  bubbleId: string;
  text: string;
  writtenBy: "nudge" | "you";
}

interface Row {
  id: string;
  first_name: string;
  last_name: string | null;
  first_name_shared: boolean;
  rhythm_days: number | null;
  rhythm_due_on: string | null;
  next_rhythm_days: number | null;
  added_on: string;
  last_caught_up_on: string | null;
  break_started_on: string | null;
  break_until: string | null;
  cancelled_on: string[];
  nudge_id: string | null;
  nudge_day: string | null;
  nudge_due_on: string | null;
  nudge_text: string | null;
  nudge_written_by: "nudge" | "you" | null;
}

// Your friends among $2 (none in Recently deleted) with what the rhythm rules need, and their open rhythm nudge (one
// at most: the partial unique index on nudge_key). "Sam cancelled" days as the nightly job reads them (night.ts).
const FRIENDS = `
  select f.id, f.first_name, f.last_name, ${firstNameShared("f")} as first_name_shared,
    f.rhythm_days, f.rhythm_due_on::text as rhythm_due_on, f.next_rhythm_days,
    ${daySql("f.created_at", "u.time_zone")}::text as added_on, f.last_caught_up_on::text as last_caught_up_on,
    f.break_started_on::text as break_started_on, f.break_until::text as break_until,
    ${cancelledOnSql("f")} as cancelled_on,
    n.id as nudge_id, n.day::text as nudge_day, n.due_on::text as nudge_due_on, n.text as nudge_text, n.written_by as nudge_written_by
  from friends f join users u on u.id = f.user_id
  left join lateral (select b.id, b.day, b.due_on, b.text, b.written_by from bubble_members p join bubbles b on b.id = p.bubble_id
                     where p.user_id = f.user_id and p.nudge_key = 'rhythm:' || f.id and p.state = 'open'
                       and b.kind = 'nudge') n on true
  where f.user_id = $1 and f.id = any($2::uuid[]) and f.deleted_at is null
  order by f.id`;

const rhythmFriend = (row: Row): RhythmFriend => ({
  rhythmDays: row.rhythm_days,
  rhythmDueOn: row.rhythm_due_on,
  nextRhythmDays: row.next_rhythm_days,
  addedOn: row.added_on,
  lastCaughtUpOn: row.last_caught_up_on,
  cancelledOn: row.cancelled_on,
  breakStartedOn: row.break_started_on,
  breakUntil: row.break_until,
});

// Each of `friendIds` (yours, none in Recently deleted) with what the rhythm rules need, by id.
export async function rhythmFriends(db: Db, userId: string, friendIds: string[]): Promise<Map<string, RhythmFriend>> {
  if (friendIds.length === 0) return new Map();
  const rows = (await db.query<Row>(FRIENDS, [userId, friendIds])).rows;
  return new Map(rows.map((row) => [row.id, rhythmFriend(row)]));
}

// A catch-up (or a "Sam cancelled") dated `on` with each of `friendIds`. Takes your 'keep:' lock, as the nightly job
// does when it makes a rhythm nudge, so neither can miss the other's. heldIdeas: what you kept was
// holding Nudge's ideas for them back: a missed promise, or the bubble left by one you let go of. `tapped`: the day you
// said so, when that got here later: ideas since then stay.
export async function renewRhythms(
  db: Db,
  userId: string,
  friendIds: string[],
  on: string,
  kind: "catch_up" | "cancelled",
  today: string,
  heldIdeas = false,
  tapped = today,
): Promise<{ before: RhythmBefore[]; floated: Floated[] }> {
  const before: RhythmBefore[] = [];
  const floated: Floated[] = [];
  if (friendIds.length === 0) return { before, floated };
  await db.query("select pg_advisory_xact_lock(hashtext('keep:' || $1))", [userId]);
  const rows = (await db.query<Row>(FRIENDS, [userId, friendIds])).rows;
  for (const row of rows) {
    const { friend, nudge } = renew(rhythmFriend(row), on, kind, today);
    const kept: RhythmBefore = {
      friendId: row.id,
      rhythmDays: row.rhythm_days,
      rhythmDueOn: row.rhythm_due_on,
      nextRhythmDays: row.next_rhythm_days,
      nudge: null,
      rhythmChanges: await rhythmChangesOf(db, userId, row.id),
    };
    before.push(kept);
    // last_caught_up_on is the caller's to write (it already did before F5); the rest of the rhythm is written here.
    await db.query(
      "update friends set rhythm_days = $3, rhythm_due_on = $4, next_rhythm_days = $5 where user_id = $1 and id = $2",
      [userId, row.id, friend.rhythmDays, friend.rhythmDueOn, friend.nextRhythmDays],
    );
    const next = stretchOf(friend, today);
    const was = stretchOf(rhythmFriend(row), today);
    // Being due, that promise, or a bubble left by one you let go of (it has no due day) held Nudge's ideas for them
    // back (due-bubble.ts), and this answers those too. Them cancelling something else leaves that bubble, idea and all.
    const afterLetGo = kind === "catch_up" && row.nudge_id !== null && row.nudge_due_on === null;
    const waited = heldIdeas || afterLetGo || (was !== null && was.dueOn <= tapped);
    if (waited && (next === null || next.dueOn > today)) {
      kept.ideas = await endIdeas(db, userId, row.id, tapped);
    }
    if (row.nudge_id === null || row.nudge_text === null || row.nudge_written_by === null) continue;
    // A backdated catch-up that doesn't move the clock still starts a waiting "less often" change; if that puts the due
    // day after today, the nudge closes too.
    if (nudge === "close" || (nudge === "redate" && next !== null && next.dueOn > today)) {
      kept.nudge = { bubbleId: row.nudge_id, dueOn: row.nudge_due_on, did: "closed" };
      await db.query("update bubble_members set state = 'not_needed' where bubble_id = $1 and user_id = $2", [
        row.nudge_id,
        userId,
      ]);
      // Its Text draft is answered too: Undo brings the nudge back without it.
      await db.query(`update bubbles set ${NO_DRAFT} where id = $1`, [row.nudge_id]);
      const shortName = shortNameOf({ firstName: row.first_name, lastName: row.last_name }, row.first_name_shared);
      floated.push({
        friendId: row.id,
        shortName,
        nextDueOn: next?.dueOn ?? null,
        hasRhythm: friend.rhythmDays !== null,
        bubbleId: row.nudge_id,
        text: row.nudge_text,
        writtenBy: row.nudge_written_by,
      });
    } else if (nudge === "redate" && next !== null) {
      // A backdated catch-up that moves the clock less: the same nudge, due on the new due day.
      kept.nudge = { bubbleId: row.nudge_id, dueOn: row.nudge_due_on, day: row.nudge_day, did: "redated" };
      await db.query("update bubbles set due_on = $2, day = $2 where id = $1", [row.nudge_id, next.dueOn]);
    }
  }
  return { before, floated };
}

// How many rhythm-sheet changes a friend has. Only the rhythm sheet writes these rows (a catch-up renewing the rhythm
// doesn't), so one more marks a change you made.
async function rhythmChangesOf(db: Db, userId: string, friendId: string): Promise<number> {
  const found = await db.query<{ n: number }>(
    "select count(*)::int as n from friend_changes where user_id = $1 and friend_id = $2 and kind = 'rhythm'",
    [userId, friendId],
  );
  return found.rows[0]?.n ?? 0;
}

// Whether you changed any of these friends' rhythm on the rhythm sheet since the catch-up renewed it (within Undo's
// 10 seconds): then Undo is too late, like any later change, rather than putting the old rhythm back over yours or
// leaving half the catch-up undone. A later catch-up writes no such row, so it never blocks Undo.
export async function rhythmChangedSince(db: Db, userId: string, before: RhythmBefore[]): Promise<boolean> {
  for (const b of before) {
    if (b.rhythmChanges === undefined) continue;
    if ((await rhythmChangesOf(db, userId, b.friendId)) > b.rhythmChanges) return true;
  }
  return false;
}

// Undo of a catch-up: each friend's rhythm back as it was, and their rhythm nudge reopened (or its due day put back),
// unless the nudge has been answered or replaced since. With another catch-up logged after it still standing, the
// rhythm stays as that one left it, and undoing that one too puts back what this one kept.
export async function restoreRhythms(
  db: Db,
  userId: string,
  change: { id: string; created_at: Date },
  before: RhythmBefore[],
): Promise<void> {
  for (const b of before) {
    if (await handedOn(db, userId, change, b)) continue;
    await db.query("update friends set rhythm_days = $3, rhythm_due_on = $4, next_rhythm_days = $5 where user_id = $1 and id = $2", [
      userId,
      b.friendId,
      b.rhythmDays,
      b.rhythmDueOn,
      b.nextRhythmDays,
    ]);
    await reopenIdeas(db, userId, b.ideas ?? []);
    if (b.nudge === null) continue;
    // Only what renew left: a closed one still not_needed, a re-dated one still open; and no other open rhythm nudge
    // for them (the partial unique index on nudge_key).
    const reopened = await db.query(
      `update bubble_members p set state = 'open' where p.bubble_id = $1 and p.user_id = $2
         and p.state = case when $3 = 'closed' then 'not_needed' else 'open' end
         and not exists (select 1 from bubble_members o where o.user_id = p.user_id and o.nudge_key = p.nudge_key
                         and o.state = 'open' and o.bubble_id <> p.bubble_id)`,
      [b.nudge.bubbleId, userId, b.nudge.did],
    );
    if (reopened.rowCount === 0) continue;
    const { bubbleId, dueOn, day } = b.nudge;
    await db.query("update bubbles set due_on = $2, day = coalesce($3::date, day) where id = $1", [bubbleId, dueOn, day ?? null]);
  }
}

// Gives `before` to the first catch-up with that friend logged after `change` and still standing, as how they were before
// that one. False when there is none.
async function handedOn(db: Db, userId: string, change: { id: string; created_at: Date }, before: RhythmBefore): Promise<boolean> {
  const found = await db.query<{ id: string; rhythm: RhythmBefore[] }>(
    `select id, old->'rhythm' as rhythm from bubble_changes
     where user_id = $1 and id <> $2 and created_at > $3 and undone_at is null
       and old->'rhythm' @> jsonb_build_array(jsonb_build_object('friendId', $4::text))
     order by created_at, id limit 1`,
    [userId, change.id, change.created_at, before.friendId],
  );
  const later = found.rows[0];
  if (later === undefined) return false;
  const rhythm = later.rhythm.map((r) => {
    if (r.friendId !== before.friendId) return r;
    const { rhythmDays, rhythmDueOn, nextRhythmDays } = before;
    return { ...r, rhythmDays, rhythmDueOn, nextRhythmDays, nudge: bothDid(before.nudge, r.nudge), ideas: [...(before.ideas ?? []), ...(r.ideas ?? [])] };
  });
  await db.query("update bubble_changes set old = old || jsonb_build_object('rhythm', $2::jsonb) where id = $1", [
    later.id,
    JSON.stringify(rhythm),
  ]);
  return true;
}

// The nudge as it was before the first of two catch-ups, and what the second left of it.
function bothDid(first: RhythmBefore["nudge"], second: RhythmBefore["nudge"]): RhythmBefore["nudge"] {
  if (first === null || second === null) return first ?? second;
  return first.bubbleId === second.bubbleId ? { ...first, did: second.did } : second;
}

// Every friend of yours back from a break by `today`: their rhythm nudge still open from before it gets the new
// stretch's dates (rules/rhythm.ts afterBreak). For when a break is ended by hand, the nightly job (one that ran to
// its day), and a friend restored after it. Runs inside the caller's transaction.
export async function redateAfterBreaks(db: Db, userId: string, today: string): Promise<void> {
  await db.query("select pg_advisory_xact_lock(hashtext('keep:' || $1))", [userId]);
  const back = await db.query<{ id: string }>("select id from friends where user_id = $1 and break_until <= $2::date", [
    userId,
    today,
  ]);
  const rows = (await db.query<Row>(FRIENDS, [userId, back.rows.map((r) => r.id)])).rows;
  for (const row of rows) {
    if (row.nudge_id === null || row.nudge_day === null || row.nudge_due_on === null) continue;
    const nudge = { day: row.nudge_day, dueOn: row.nudge_due_on };
    const dates = afterBreak(rhythmFriend(row), nudge, today);
    if (dates === null) continue;
    await db.query("update bubbles set day = $2, due_on = $3, moved_at = now() where id = $1", [row.nudge_id, dates.day, dates.dueOn]);
  }
}

// A rhythm change from the rhythm sheet (5a, rules/rhythm.ts changeRhythm): more often applies now, less often waits
// for the next catch-up, None applies now. The open rhythm nudge follows: None ends it (not_needed); one that waits for
// its due day after a break comes on the new due day.
// Takes your 'keep:' lock, as the nightly job and a catch-up do. Runs inside the caller's transaction.
export async function changeRhythmOf(
  db: Db,
  userId: string,
  friendId: string,
  rhythmDays: number | null,
  today: string,
): Promise<void> {
  await db.query("select pg_advisory_xact_lock(hashtext('keep:' || $1))", [userId]);
  const row = (await db.query<Row>(FRIENDS, [userId, [friendId]])).rows[0];
  if (row === undefined) return;
  const setting = changeRhythm(rhythmFriend(row), today, rhythmDays);
  await db.query(
    "update friends set rhythm_days = $3, rhythm_due_on = $4, next_rhythm_days = $5 where user_id = $1 and id = $2",
    [userId, friendId, setting.rhythmDays, setting.rhythmDueOn, setting.nextRhythmDays],
  );
  if (row.nudge_id === null) return;
  const next = stretchOf({ ...rhythmFriend(row), ...setting }, today);
  if (setting.rhythmDays === null) {
    await db.query("update bubble_members set state = 'not_needed' where bubble_id = $1 and user_id = $2", [
      row.nudge_id,
      userId,
    ]);
  } else if (row.nudge_due_on !== null && next !== null && next.dueOn !== row.nudge_due_on) {
    await db.query("update bubbles set due_on = $2, day = $2 where id = $1", [row.nudge_id, next.dueOn]);
  }
}

// What the done answer says: whose rhythm renewed (a rhythm nudge floated off, "Rhythm with Noah renewed · next due
// Dec 16"), and the first floated one in your own words, for "Still want to do this?" (Nudge's own words just go).
export function renewedAnswer(floated: Floated[]): {
  rhythmRenewed: { friendId: string; shortName: string; nextDueOn: string | null }[];
  stillWant: { bubbleId: string; friendId: string; text: string } | null;
} {
  const yours = floated.find((f) => f.writtenBy === "you");
  return {
    rhythmRenewed: floated.filter((f) => f.hasRhythm).map(({ friendId, shortName, nextDueOn }) => ({ friendId, shortName, nextDueOn })),
    stillWant: yours === undefined ? null : { bubbleId: yours.bubbleId, friendId: yours.friendId, text: yours.text },
  };
}
