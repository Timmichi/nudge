import type pg from "pg";
import { lockedOnItsDay, promisedKindAfter } from "../../rules/promises.js";
import type { CountsAs } from "../../rules/stars.js";
import { isBubbleId, readBubble, type Db, type YourBubble } from "./read.js";
import { addRows, allYourFriends, inTransaction } from "./store.js";

// A change to a promise (PATCH /v1/bubbles/:id): only the fields given change; time or place null removes it.
// (`| undefined`: a field left out of a request reads as undefined.)
export interface PromiseChanges {
  text?: string | undefined;
  details?: string | undefined;
  countsAs?: CountsAs | undefined;
  day?: string | undefined;
  time?: string | null | undefined;
  place?: string | null | undefined;
  // Everyone on it after the change; [] is just you.
  friendIds?: string[] | undefined;
}

// The answer to a change, or why there's none. changeId: the move, for Undo.
export type Changed =
  | { status: "changed"; bubble: YourBubble; changeId: string | null }
  | { status: "not_found" | "not_open" | "locked_on_its_day" | "past_day" | "bad_place" };

// One of your bubbles, locked until the transaction ends, so two changes at once take turns; null when it isn't yours
// or is in Recently deleted.
export async function lockYours(db: Db, userId: string, id: string): Promise<YourBubble | null> {
  if (!isBubbleId(id)) return null;
  await db.query(
    "select 1 from bubbles b join bubble_members p on p.bubble_id = b.id where b.id = $2 and p.user_id = $1 for update of b",
    [userId, id],
  );
  const bubble = await readBubble(db, userId, id);
  return bubble === null || bubble.deletedAt !== null ? null : bubble;
}

// A place stays only on Help and Meet up: changing the kind to another one empties it; sending one with another
// kind is refused.
function placeAfter(bubble: YourBubble, changes: PromiseChanges): { place: string | null } | null {
  const countsAs = changes.countsAs ?? bubble.countsAs;
  const placeAllowed = countsAs === "help" || countsAs === "meet_up";
  if (changes.place !== undefined && changes.place !== null && !placeAllowed) return null;
  return { place: placeAllowed ? (changes.place === undefined ? bubble.place : changes.place) : null };
}

// Writes the bubble's own fields (column names from this code only, values as parameters).
async function writeBubble(db: Db, id: string, fields: Record<string, unknown>): Promise<void> {
  const columns = Object.keys(fields);
  if (columns.length === 0) return;
  const sets = columns.map((column, i) => `${column} = $${String(i + 2)}`).join(", ");
  await db.query(`update bubbles set ${sets} where id = $1`, [id, ...Object.values(fields)]);
}

// Everyone on it becomes `friendIds` ([] is just you): new rows first, so the bubble is never left with nobody in it
// (the delete_empty_bubble trigger), then the rows of those taken off.
async function setFriends(db: Db, userId: string, bubble: YourBubble, friendIds: string[], today: string): Promise<void> {
  await addRows(db, userId, bubble.id, friendIds, today);
  await db.query(
    `delete from bubble_members where bubble_id = $1 and user_id = $2
     and not (coalesce(friend_id::text, '') = any($3::text[]))`,
    [bubble.id, userId, friendIds.length === 0 ? [""] : friendIds],
  );
}

// Changing your promises (specs/005-promises, "Editing"). `today` is your local date.
export interface ChangeStore {
  // Before its day anything changes; on its day not the day, and nobody is taken off. A move is kept in
  // bubble_changes, for Undo and the promise's history.
  change(userId: string, today: string, id: string, changes: PromiseChanges): Promise<Changed>;
}

export function changeStore(pool: pg.Pool): ChangeStore {
  return {
    change(userId, today, id, changes) {
      return inTransaction(pool, async (db) => {
        const bubble = await lockYours(db, userId, id);
        if (bubble === null) return { status: "not_found" };
        if (bubble.kind !== "promise" || bubble.state !== "open" || bubble.day === null) return { status: "not_open" };
        if (changes.friendIds !== undefined && !(await allYourFriends(db, userId, changes.friendIds))) {
          return { status: "not_found" };
        }
        const onIt = bubble.rows.flatMap((r) => (r.friend === null ? [] : [r.friend.id]));
        const removesFriend = changes.friendIds !== undefined && onIt.some((f) => !changes.friendIds?.includes(f));
        if (lockedOnItsDay(bubble.day, today, { ...(changes.day ? { day: changes.day } : {}), removesFriend })) {
          return { status: "locked_on_its_day" };
        }
        if (changes.day !== undefined && changes.day !== bubble.day && changes.day < today) return { status: "past_day" };
        const place = placeAfter(bubble, changes);
        if (place === null) return { status: "bad_place" };
        const fields: Record<string, unknown> = { ...place };
        if (changes.text !== undefined) fields.text = changes.text;
        if (changes.details !== undefined) fields.details = changes.details;
        if (changes.time !== undefined) fields.time = changes.time;
        if (changes.countsAs !== undefined && bubble.promisedCountsAs !== null) {
          fields.counts_as = changes.countsAs;
          fields.promised_counts_as = promisedKindAfter({ day: bubble.day, promisedCountsAs: bubble.promisedCountsAs }, changes.countsAs, today);
        }
        let changeId: string | null = null;
        if (changes.day !== undefined && changes.day !== bubble.day) {
          // The first move is when the bonus goes; moving back to its first day doesn't bring it back.
          const movedAt = bubble.movedAt ?? new Date();
          Object.assign(fields, { day: changes.day, moved_at: movedAt });
          const change = await db.query<{ id: string }>(
            `insert into bubble_changes (user_id, bubble_id, kind, old, new) values ($1, $2, 'moved', $3, $4) returning id`,
            [userId, bubble.id, { day: bubble.day, movedAt: bubble.movedAt }, { day: changes.day, movedAt }],
          );
          changeId = change.rows[0]?.id ?? null;
        } else if (changes.day !== undefined) {
          changeId = await latestMoveTo(db, bubble.id, changes.day);
        }
        await writeBubble(db, bubble.id, fields);
        if (changes.friendIds !== undefined) await setFriends(db, userId, bubble, changes.friendIds, today);
        const after = await readBubble(db, userId, bubble.id);
        return after === null ? { status: "not_found" } : { status: "changed", bubble: after, changeId };
      });
    },
  };
}

// A resent move finds the day already moved: it answers the same change, so the app can still offer Undo.
async function latestMoveTo(db: Db, bubbleId: string, day: string): Promise<string | null> {
  const latest = await db.query<{ id: string; kind: string; day: string | null }>(
    `select id, kind, new->>'day' as day from bubble_changes where bubble_id = $1 and undone_at is null
     order by created_at desc limit 1`,
    [bubbleId],
  );
  const row = latest.rows[0];
  return row?.kind === "moved" && row.day === day ? row.id : null;
}
