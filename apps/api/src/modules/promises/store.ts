import type pg from "pg";
import { inTransaction } from "../../db.js";
import type { PartOfDay } from "../../rules/part-of-day.js";
import type { CountsAs } from "../../rules/stars.js";
import { isFriendId } from "../friends/friends.js";
import { readBubble, type Db, type YourBubble } from "./read.js";
import { promiseReminderOf, savePromiseReminder, type ReminderChoice } from "../reminders/promise-reminder.js";
import { hideReminder, read } from "../reminders/store.js";
import { rememberMade } from "./take-back.js";

// A new promise (POST /v1/bubbles). Dates are your local dates; time is clock time (HH:MM).
export interface NewPromise {
  // The app's own id, so a resend after a dropped connection makes one promise (decision 6).
  id: string;
  text: string;
  details: string;
  countsAs: CountsAs;
  day: string;
  time: string | null;
  partOfDay: PartOfDay | null;
  place: string | null;
  // 1 to 5; the route refuses none.
  friendIds: string[];
  // Its Remind me row (specs/012-reminders).
  reminder: ReminderChoice;
  // The reminder it replaces, which goes to Recently deleted; null when it replaces none.
  fromReminderId: string | null;
}

export type Made =
  | { made: "new" | "again"; bubble: YourBubble }
  // past_ping: a reminder ping sent that isn't still to come.
  | { made: "past_day" | "not_your_friend" | "not_your_reminder" | "id_taken" | "deleted" | "past_ping" };

// Your promises (specs/005-promises, "The API"). Every write starts from your own rows or your own friends, so one
// account can never reach another's.
export interface PromiseStore {
  // Makes a promise, promised `today` for every friend on it, with its reminder. Again with the same id: the promise
  // already made, even after its day has passed. `now` is the moment, for the reminder's pings.
  // `today` is the day you tapped it and `tappedAt` the moment, for one sent later.
  make(userId: string, today: string, now: Date, promise: NewPromise, tappedAt?: Date): Promise<Made>;
}

// Which of these ids are your friends, none in Recently deleted. Locked (in id order, as lockWithFriends locks them)
// until the transaction ends, so a friend deleted meanwhile waits instead of hiding the rows written next.
export async function yourFriends(db: Db, userId: string, friendIds: string[]): Promise<string[]> {
  const found = await db.query<{ id: string }>(
    "select id from friends where user_id = $1 and id = any($2::uuid[]) and deleted_at is null order by id for share",
    [userId, friendIds.filter(isFriendId)],
  );
  return found.rows.map((friend) => friend.id);
}

// Whether every id is one of them.
export const allYourFriends = async (db: Db, userId: string, friendIds: string[]): Promise<boolean> =>
  (await yourFriends(db, userId, friendIds)).length === new Set(friendIds).size;

// Puts friends on a promise, each promised `today`, a millisecond apart in the order given (one transaction has one
// now(), and reads list friends in the order they were put on). A friend already on it is left as they are.
export async function addRows(db: Db, userId: string, bubbleId: string, friendIds: string[], today: string): Promise<void> {
  await db.query(
    `insert into bubble_members (bubble_id, user_id, friend_id, promised_on, created_at)
     select $1, $2, friend, $4, now() + make_interval(secs => n / 1000.0)
     from unnest($3::uuid[]) with ordinality as given(friend, n)
     on conflict (bubble_id, user_id, friend_id) do nothing`,
    [bubbleId, userId, friendIds, today],
  );
}

// The bubble just written; it's yours, so it's there (if not, the transaction rolls back).
export async function reread(db: Db, userId: string, id: string): Promise<YourBubble> {
  const bubble = await readBubble(db, userId, id);
  if (bubble === null) throw new Error(`bubble ${id} vanished inside its own transaction`);
  return bubble;
}

export function createPromiseStore(pool: pg.Pool): PromiseStore {
  return {
    make(userId, today, now, p, tappedAt = now) {
      return inTransaction(pool, async (db) => {
        // One swap or take-back at a time for you, so two promises can't both replace the same reminder.
        if (p.fromReminderId !== null) await db.query("select pg_advisory_xact_lock(hashtext('keep:' || $1))", [userId]);
        // A resend of this promise; any other bubble of yours with that id (a nudge) isn't one.
        const already = await readBubble(db, userId, p.id);
        if (already?.deletedAt) return { made: "deleted" };
        if (already !== null) return already.kind === "promise" ? { made: "again", bubble: already } : { made: "id_taken" };
        if (p.day < today) return { made: "past_day" };
        if (!(await allYourFriends(db, userId, p.friendIds))) return { made: "not_your_friend" };
        // Locked after the friends, the order deleting a friend takes them in.
        const replaced = p.fromReminderId === null ? null : await read(db, userId, p.fromReminderId, true);
        // A promise's own reminder isn't one to replace: it goes with its promise.
        if (p.fromReminderId !== null && (replaced === null || replaced.deleted || replaced.promiseId !== null)) {
          return { made: "not_your_reminder" };
        }
        const reminder = await promiseReminderOf(db, userId, now, p, p.reminder, tappedAt);
        if (reminder === null) return { made: "past_ping" };
        // A promise's day as first set and what it was promised as start as its day and kind.
        const inserted = await db.query(
          `insert into bubbles (id, kind, text, details, counts_as, day, time, place, first_day, promised_counts_as, part_of_day)
           values ($1, 'promise', $2, $3, $4, $5, $6, $7, $5, $4, $8)
           on conflict (id) do nothing`,
          [p.id, p.text, p.details, p.countsAs, p.day, p.time, p.place, p.partOfDay],
        );
        if (inserted.rowCount === 0) {
          // Someone's bubble has that id: a resend of yours that arrived at the same moment, or not yours at all.
          const raced = await readBubble(db, userId, p.id);
          return raced?.kind === "promise" ? { made: "again", bubble: raced } : { made: "id_taken" };
        }
        await addRows(db, userId, p.id, p.friendIds, today);
        await savePromiseReminder(db, userId, now, p, reminder);
        if (replaced !== null) await hideReminder(db, userId, replaced.id, now);
        const bubble = await reread(db, userId, p.id);
        await rememberMade(db, userId, now, bubble, replaced?.id ?? null);
        return { made: "new", bubble };
      });
    },
  };
}
