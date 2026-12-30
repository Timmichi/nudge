import type pg from "pg";
import { lockedOnItsDay, promisedKindAfter } from "../../rules/promises.js";
import { dueBubbleAgain } from "../nudges/due-bubble.js";
import { endIdeas } from "../nudges/ideas.js";
import type { CountsAs } from "../../rules/stars.js";
import { sameTiming, timingAfter, type PartOfDay } from "../../rules/part-of-day.js";
import { answerable, fingerprint, isBubbleId, isMakeUp, readBubble, type Db, type YourBubble } from "./read.js";
import { placeAllowed, placeFits } from "./routes.js";
import { inTransaction } from "../../db.js";
import { addRows, allYourFriends, reread } from "./store.js";
import { isAnothersDay } from "../regulars/same-day.js";
import { defaultChoice, movePromiseReminder, promiseReminderOf, savePromiseReminder } from "../reminders/promise-reminder.js";
import { NO_DRAFT } from "../show-up/no-draft.js";

// A change to a promise (PATCH /v1/bubbles/:id): only the fields given change; time, partOfDay or place null removes
// it. Setting the time empties the part of the day, and the other way round (rules/part-of-day.ts timingAfter).
// (`| undefined`: a field left out of a request reads as undefined.)
export interface PromiseChanges {
  text?: string | undefined;
  details?: string | undefined;
  countsAs?: CountsAs | undefined;
  day?: string | undefined;
  time?: string | null | undefined;
  partOfDay?: PartOfDay | null | undefined;
  place?: string | null | undefined;
  // Everyone on it after the change, at least one; the route refuses none.
  friendIds?: string[] | undefined;
  // The app's id for this action; a move needs one, and a resend with it changes nothing.
  actionId?: string | undefined;
  // "Move your reminder too?" when the day or time changes: move (left out too) shifts its pings by as much, keep
  // leaves them (specs/012-reminders, spec 7).
  reminder?: "move" | "keep" | undefined;
}

// What promising a nudge may set: its day, and any of the card's fields (not who's on it); actionId: the app's id
// for this tap, so a resend answers the same change (installed apps send none: the server makes one).
export type NudgePromised = Pick<PromiseChanges, "text" | "details" | "countsAs" | "time" | "partOfDay" | "place" | "actionId"> & {
  day: string;
};

// The answer to a change, or why there's none. changeId: the move, for Undo.
export type Changed =
  | { status: "changed"; bubble: YourBubble; changeId: string | null }
  | { status: "not_found" | "not_open" | "locked_on_its_day" | "past_day" | "same_rule_day" | "bad_place" | "bad_request" };

// Turning a nudge into a promise (POST /v1/bubbles/:id/promise): its day, and anything else that changes.
// changeId: the promise, for Undo; null for one made before Undo could take it back, or already undone.
export type Promised =
  | { status: "promised"; bubble: YourBubble; changeId: string | null }
  | { status: "not_found" | "not_open" | "past_day" | "bad_place" };

// One of your bubbles, locked with its friends until the transaction ends, so two changes at once take turns; null
// when it isn't yours or is in Recently deleted.
export async function lockYours(db: Db, userId: string, id: string): Promise<YourBubble | null> {
  if (!isBubbleId(id)) return null;
  await lockWithFriends(db, userId, id);
  const bubble = await readBubble(db, userId, id);
  return bubble === null || bubble.deletedAt !== null ? null : bubble;
}

// Locks one of your bubbles (an id already checked), deleted or not: its friends first (in id order, so two changes
// sharing friends take them in the same order), then the bubble: the order deleting a friend takes them in (the
// friend, then its bubbles), so neither can deadlock the other. "No key update" makes a friend's delete wait, but not
// an edit that only checks a friend is there ("key share").
export async function lockWithFriends(db: Db, userId: string, id: string): Promise<void> {
  await db.query(
    `select 1 from friends f join bubble_members p on p.friend_id = f.id and p.user_id = f.user_id
     where p.bubble_id = $2 and p.user_id = $1 order by f.id for no key update of f`,
    [userId, id],
  );
  await db.query(
    "select 1 from bubbles b join bubble_members p on p.bubble_id = b.id where b.id = $2 and p.user_id = $1 for update of b",
    [userId, id],
  );
}

// A place stays only on Help and Meet up: changing the kind to another one empties it; sending one with another
// kind is refused.
export function placeAfter(
  bubble: Pick<YourBubble, "countsAs" | "place">,
  changes: Pick<PromiseChanges, "countsAs" | "place">,
): { place: string | null } | null {
  const countsAs = changes.countsAs ?? bubble.countsAs;
  if (!placeFits(countsAs, changes.place ?? null)) return null;
  return { place: placeAllowed(countsAs) ? (changes.place === undefined ? bubble.place : changes.place) : null };
}

// What moving a promise to another day writes: moving back to its first day is as if it never moved (Tim, 2026-12-16),
// except on a make-up. Whether the bonus goes with the move is factsOf's (read.ts).
export function movedTo(bubble: YourBubble, day: string, now: Date): { day: string; moved_at: Date | null } {
  const back = day === bubble.firstDay && !isMakeUp(bubble);
  return { day, moved_at: back ? null : (bubble.movedAt ?? now) };
}

// Writes the bubble's own fields (column names from this code only, values as parameters).
export async function writeBubble(db: Db, id: string, fields: Record<string, unknown>): Promise<void> {
  const columns = Object.keys(fields);
  if (columns.length === 0) return;
  const sets = columns.map((column, i) => `${column} = $${String(i + 2)}`).join(", ");
  await db.query(`update bubbles set ${sets} where id = $1`, [id, ...Object.values(fields)]);
}

// Everyone on it becomes `friendIds`: new rows first, so the bubble is never left with nobody in it (the
// delete_empty_bubble trigger), then their order, so a friend taken off and put back is in their old place again, then
// the rows of those taken off. A friend in Recently deleted keeps their hidden row, so restoring them brings their part
// back, in its place too.
export async function setFriends(db: Db, userId: string, bubble: YourBubble, friendIds: string[], today: string): Promise<void> {
  await addRows(db, userId, bubble.id, friendIds, today);
  // They're read in created_at's order (addRows). A row already later than those before it keeps its time, so a hidden
  // one stays between the same friends; the others move to a millisecond after the one before.
  await db.query(
    `update bubble_members p set created_at = placed.at
     from (select m.id, max(m.created_at - n * interval '1 millisecond') over (order by n) + n * interval '1 millisecond' as at
           from unnest($3::uuid[]) with ordinality as given(friend, n)
           join bubble_members m on m.bubble_id = $1 and m.user_id = $2 and m.friend_id = given.friend) placed
     where p.id = placed.id and p.created_at <> placed.at`,
    [bubble.id, userId, friendIds],
  );
  await db.query(
    `delete from bubble_members p where bubble_id = $1 and user_id = $2
     and not (friend_id = any($3::uuid[]))
     and not exists (select 1 from friends f where f.id = p.friend_id and f.user_id = p.user_id and f.deleted_at is not null)`,
    [bubble.id, userId, friendIds],
  );
}

// Changing your promises, and promising a nudge (specs/005-promises, "Editing"). `today` is your local date.
export interface ChangeStore {
  // Before its day anything changes; on its day not the day, and nobody is taken off. A move is kept in
  // bubble_changes, for Undo and the promise's history; `now` is the moment, for Undo's window.
  // tappedOn: the day it was tapped, however long ago (rules/late.ts Tap). Left out, today.
  change(userId: string, today: string, now: Date, id: string, changes: PromiseChanges, tappedOn?: string): Promise<Changed>;
  // The nudge becomes a promise, kept in bubble_changes for Undo; one already a promise is answered as it is.
  // `now` is the moment, for Undo's window. A nudge that ended with its day can be, tapped on that day (`today`).
  promise(userId: string, today: string, now: Date, id: string, changes: NudgePromised, tappedOn?: string): Promise<Promised>;
}

export function changeStore(pool: pg.Pool): ChangeStore {
  return {
    change(userId, today, now, id, changes, tappedOn = today) {
      return inTransaction(pool, async (db) => {
        // One action at a time for you, so a resend that arrives while the first is still saving waits and finds it.
        await db.query("select pg_advisory_xact_lock(hashtext('keep:' || $1))", [userId]);
        // A resend of a move already made: nothing new, the same change.
        const known = changes.actionId === undefined ? null : await knownAction(db, userId, changes.actionId);
        if (known !== null) {
          if (known.kind !== "moved" || known.bubbleId !== id.toLowerCase()) return { status: "bad_request" };
          const again = await readBubble(db, userId, known.bubbleId);
          return again === null || again.deletedAt !== null ? { status: "not_found" } : { status: "changed", bubble: again, changeId: known.id };
        }
        const bubble = await lockYours(db, userId, id);
        if (bubble === null) return { status: "not_found" };
        if (bubble.kind === "nudge") return changeNudge(db, userId, bubble, changes);
        if (bubble.kind !== "promise" || bubble.state !== "open" || bubble.day === null) return { status: "not_open" };
        const moves = changes.day !== undefined && changes.day !== bubble.day;
        if (moves && changes.actionId === undefined) return { status: "bad_request" };
        if (changes.friendIds !== undefined && !(await allYourFriends(db, userId, changes.friendIds))) {
          return { status: "not_found" };
        }
        const after = changes.friendIds;
        const removed = after === undefined ? [] : bubble.rows.filter((r) => !after.includes(r.friend?.id ?? ""));
        const removesFriend = removed.length > 0;
        const addsFriend = after !== undefined && after.some((friendId) => bubble.rows.every((r) => r.friend?.id !== friendId));
        // Only someone whose part is still open can be taken off: a part kept or called off stays, stars and all.
        if (removed.some((r) => r.state !== "open")) return { status: "not_open" };
        if (lockedOnItsDay(bubble.day, today, { ...(changes.day ? { day: changes.day } : {}), removesFriend, addsFriend })) {
          return { status: "locked_on_its_day" };
        }
        if (moves && changes.day !== undefined && changes.day < today) return { status: "past_day" };
        if (moves && changes.day !== undefined && (await isAnothersDay(db, userId, bubble.id, changes.day))) return { status: "same_rule_day" };
        const place = placeAfter(bubble, changes);
        if (place === null) return { status: "bad_place" };
        const fields: Record<string, unknown> = { ...place };
        if (changes.text !== undefined) fields.text = changes.text;
        if (changes.details !== undefined) fields.details = changes.details;
        const timing = timingAfter(bubble, changes);
        if (changes.time !== undefined || changes.partOfDay !== undefined) {
          Object.assign(fields, { time: timing.time, part_of_day: timing.partOfDay });
        }
        if (changes.countsAs !== undefined && bubble.promisedCountsAs !== null) {
          fields.counts_as = changes.countsAs;
          fields.promised_counts_as = promisedKindAfter({ day: bubble.day, promisedCountsAs: bubble.promisedCountsAs }, changes.countsAs, today);
        }
        if (moves && changes.day !== undefined) Object.assign(fields, movedTo(bubble, changes.day, now));
        await writeBubble(db, bubble.id, fields);
        const retimed = moves || !sameTiming(timing, bubble);
        const from = { day: bubble.day, time: bubble.time, partOfDay: bubble.partOfDay };
        const to = { day: changes.day ?? bubble.day, ...timing };
        const pingsBefore =
          retimed && changes.reminder !== "keep"
            ? await movePromiseReminder(db, userId, now, bubble.id, from, to, tappedOn)
            : null;
        if (after !== undefined) {
          await setFriends(db, userId, bubble, after, today);
          // Who's on it changing is an edit too: the bubble's last-changed time moves (the trigger sets it to now()), so
          // a one-tap promise's Undo sees it even when the same friends come back later (specs/011-one-tap-promise).
          const before = new Set(bubble.rows.map((r) => r.friend?.id ?? ""));
          const same = after.length === before.size && after.every((friendId) => before.has(friendId));
          if (!same) await db.query("update bubbles set updated_at = now() where id = $1", [bubble.id]);
        }
        const changed = await reread(db, userId, bubble.id);
        if (!moves) return { status: "changed", bubble: changed, changeId: null };
        // A move is kept, with every value this change touched before and after, so Undo can put all of it back.
        const before = valuesOf(bubble);
        const old: Record<string, unknown> = Object.fromEntries(Object.keys(fields).map((column) => [column, before[column]]));
        const done: Record<string, unknown> = { ...fields, after: fingerprint(changed) };
        // Its reminder's pings as they were, so Undo puts them back.
        if (pingsBefore !== null) old.reminder = pingsBefore;
        if (changes.friendIds !== undefined) {
          old.friendIds = bubble.rows.flatMap((r) => (r.friend === null ? [] : [r.friend.id]));
          // When each was promised, so Undo brings someone taken off back as they were (bonus included).
          old.promisedOn = Object.fromEntries(bubble.rows.map((r) => [r.friend?.id ?? "", r.promisedOn]));
          done.friendIds = changes.friendIds;
        }
        const change = await db.query<{ id: string }>(
          `insert into bubble_changes (user_id, bubble_id, kind, action_id, old, new, created_at)
           values ($1, $2, 'moved', $3, $4, $5, $6) returning id`,
          [userId, bubble.id, changes.actionId, old, done, now],
        );
        return { status: "changed", bubble: changed, changeId: insertedId(change.rows) };
      });
    },
    promise(userId, today, now, id, changes, tappedOn = today) {
      return inTransaction(pool, async (db) => {
        // One action at a time for you, so a resend that arrives while the first is still saving waits and finds it.
        await db.query("select pg_advisory_xact_lock(hashtext('keep:' || $1))", [userId]);
        // A resend of this tap: the same change; undone since, the nudge as it is now, not promised again.
        const known = changes.actionId === undefined ? null : await knownAction(db, userId, changes.actionId);
        if (known !== null) {
          if (known.kind !== "promised" || known.bubbleId !== id.toLowerCase()) return { status: "not_found" };
          const again = await lockYours(db, userId, known.bubbleId);
          if (again === null) return { status: "not_found" };
          // Undone, then promised again by another tap: that promise isn't this tap's.
          return { status: "promised", bubble: again, changeId: again.kind === "promise" && !known.undone ? known.id : null };
        }
        const bubble = await lockYours(db, userId, id);
        if (bubble === null) return { status: "not_found" };
        // Already a promise (a resend from an app that sends no actionId): its promise's change, if it still stands.
        if (bubble.kind === "promise") return { status: "promised", bubble, changeId: await promisedChange(db, bubble.id) };
        if (!bubble.rows.some((r) => answerable(bubble, r, tappedOn))) return { status: "not_open" };
        if (changes.day < today) return { status: "past_day" };
        const place = placeAfter(bubble, changes);
        if (place === null) return { status: "bad_place" };
        const countsAs = changes.countsAs ?? bubble.countsAs;
        const timing = timingAfter(bubble, changes);
        const nudgeBefore = await nudgeColumns(db, bubble.id);
        // The nudge becomes the promise (it isn't copied): its day as first set, its kind as promised, each friend
        // promised today. A promise has no due day and no rerolls (specs/006-nudges, the bubbles_due_on check), and isn't
        // moved: the nudge's Move to today (F7) doesn't cost the new promise its Kept your word.
        await writeBubble(db, bubble.id, {
          kind: "promise",
          due_on: null,
          rerolls_left: null,
          moved_at: null,
          day: changes.day,
          first_day: changes.day,
          counts_as: countsAs,
          promised_counts_as: countsAs,
          ...place,
          ...(changes.text === undefined ? {} : { text: changes.text }),
          ...(changes.details === undefined ? {} : { details: changes.details }),
          time: timing.time,
          part_of_day: timing.partOfDay,
        });
        await db.query("update bubble_members set promised_on = $3, state = 'open' where bubble_id = $1 and user_id = $2 and state in ('open', 'expired')", [
          bubble.id,
          userId,
          today,
        ]);
        // Its reminder at the default, as for every promise: on with a time or a part of the day, off with neither
        // (specs/012-reminders, spec 7).
        const reminder = await promiseReminderOf(db, userId, now, { day: changes.day, ...timing }, defaultChoice(timing));
        if (reminder !== null) await savePromiseReminder(db, userId, now, { id: bubble.id, text: changes.text ?? bubble.text }, reminder);
        const promised = await reread(db, userId, bubble.id);
        const friendId = bubble.rows.find((r) => r.friend !== null)?.friend?.id;
        let dueBubble: string | null = null;
        let ideas: string[] = [];
        if (bubble.nudgeType === "rhythm" && bubble.day !== null && friendId !== undefined) {
          await db.query("update bubble_members set nudge_key = null where bubble_id = $1 and user_id = $2", [bubble.id, userId]);
          ideas = await endIdeas(db, userId, friendId, today);
          dueBubble = await dueBubbleAgain(db, userId, friendId, { day: bubble.day, dueOn: bubble.dueOn ?? null });
        }
        // Kept for Undo (specs/011-one-tap-promise): the nudge as it was, and each friend's rhythm as it stood, so a
        // catch-up since (which renews it) ends Undo; after it, the promise's fingerprint and last-changed time, so
        // any edit since, even one changed back, ends it too.
        const after = await db.query<{ updated_at: string }>("select updated_at::text from bubbles where id = $1", [bubble.id]);
        const change = await db.query<{ id: string }>(
          `insert into bubble_changes (user_id, bubble_id, kind, action_id, old, new, created_at)
           values ($1, $2, 'promised', coalesce($3::uuid, gen_random_uuid()), $4, $5, $6) returning id`,
          [
            userId,
            bubble.id,
            changes.actionId ?? null,
            { nudge: nudgeBefore, promisedOn: promisedOnOf(bubble), friends: await friendRhythms(db, userId, bubble), dueBubble, ideas },
            { after: fingerprint(promised), updatedAt: after.rows[0]?.updated_at ?? null },
            now,
          ],
        );
        return { status: "promised", bubble: promised, changeId: insertedId(change.rows) };
      });
    },
  };
}

// An open nudge changes only its words and kind, in place (specs/006-nudges, "The API": PATCH on a nudge takes text,
// details and countsAs): it stays a nudge. A new title is your words (written_by: whose words the title is), so a
// later catch-up asks "Still want to do this?". Its day, time, place and friends are Nudge's; asking to change them
// is refused. Nothing sent changes nothing, as on a promise. No Undo (2c).
async function changeNudge(db: Db, userId: string, bubble: YourBubble, changes: PromiseChanges): Promise<Changed> {
  if (bubble.state !== "open") return { status: "not_open" };
  const { text, details, countsAs } = changes;
  const others = [changes.day, changes.time, changes.partOfDay, changes.place, changes.friendIds].some((value) => value !== undefined);
  if (others) return { status: "bad_request" };
  await writeBubble(db, bubble.id, {
    ...(text === undefined || text === bubble.text ? {} : { text, written_by: "you" }),
    ...(details === undefined ? {} : { details }),
    ...(countsAs === undefined ? {} : { counts_as: countsAs }),
  });
  // A Text draft was about the words it had.
  if ((text ?? bubble.text) !== bubble.text || (details ?? bubble.details) !== bubble.details) {
    await db.query(`update bubbles set ${NO_DRAFT} where id = $1`, [bubble.id]);
  }
  return { status: "changed", bubble: await reread(db, userId, bubble.id), changeId: null };
}

// The columns promising a nudge writes, as they were: Undo writes them all back (undo.ts), so the same nudge returns.
export const PROMISED_COLUMNS = [
  "kind", "due_on", "rerolls_left", "moved_at", "day", "first_day", "counts_as", "promised_counts_as", "text", "details",
  "time", "part_of_day", "place",
] as const;

async function nudgeColumns(db: Db, id: string): Promise<Record<string, unknown>> {
  const found = await db.query<{ old: Record<string, unknown> }>(
    `select jsonb_build_object(${PROMISED_COLUMNS.map((c) => `'${c}', ${c}`).join(", ")}) as old from bubbles where id = $1`,
    [id],
  );
  return found.rows[0]?.old ?? {};
}

// When each of your rows was promised (none yet, on a nudge), by friend ("" for you alone).
const promisedOnOf = (bubble: YourBubble): Record<string, string | null> =>
  Object.fromEntries(bubble.rows.map((r) => [r.friend?.id ?? "", r.promisedOn]));

// Each friend on it: their last catch-up and rhythm due day, which a catch-up since changes.
export async function friendRhythms(db: Db, userId: string, bubble: YourBubble): Promise<string> {
  const ids = bubble.rows.flatMap((r) => (r.friend === null ? [] : [r.friend.id]));
  const found = await db.query<{ now: string }>(
    `select coalesce(jsonb_agg(jsonb_build_array(id, last_caught_up_on, rhythm_due_on) order by id), '[]')::text as now
     from friends where user_id = $1 and id = any($2::uuid[])`,
    [userId, ids],
  );
  return found.rows[0]?.now ?? "[]";
}

// The latest promise change of a nudge still standing, for a resent tap; null when there's none (a promise made as
// one keeps a row too, with no nudge for Undo to give back: take-back.ts).
async function promisedChange(db: Db, bubbleId: string): Promise<string | null> {
  const found = await db.query<{ id: string }>(
    `select id from bubble_changes where bubble_id = $1 and kind = 'promised' and undone_at is null and old ? 'nudge'
     order by created_at desc limit 1`,
    [bubbleId],
  );
  return found.rows[0]?.id ?? null;
}

// A bubble's own values, by column, as a change row keeps them.
export const valuesOf = (b: YourBubble): Record<string, unknown> => ({
  text: b.text,
  details: b.details,
  counts_as: b.countsAs,
  promised_counts_as: b.promisedCountsAs,
  day: b.day,
  time: b.time,
  part_of_day: b.partOfDay,
  place: b.place,
  moved_at: b.movedAt,
});

// The change an action of yours made, if it was already done (bubble_changes.action_id is unique per account).
export async function knownAction(
  db: Db,
  userId: string,
  actionId: string,
): Promise<{ id: string; bubbleId: string; kind: string; undone: boolean } | null> {
  if (!isBubbleId(actionId)) return null;
  const found = await db.query<{ id: string; bubble_id: string; kind: string; undone: boolean }>(
    "select id, bubble_id, kind, undone_at is not null as undone from bubble_changes where user_id = $1 and action_id = $2",
    [userId, actionId],
  );
  const row = found.rows[0];
  return row === undefined ? null : { id: row.id, bubbleId: row.bubble_id, kind: row.kind, undone: row.undone };
}

// The id of a row just inserted with `returning id`.
export function insertedId(rows: { id: string }[]): string {
  const id = rows[0]?.id;
  if (id === undefined) throw new Error("an insert returned no id");
  return id;
}
