import type pg from "pg";
import { inTransaction } from "../../db.js";
import { wipedOn } from "../../rules/recently-deleted.js";
import { dayAt, daySql } from "../../rules/day.js";
import { onBreakOn } from "../../rules/rhythm.js";
import { birthdayNudgeNow, endPassedBirthdayNudges, followBirthday } from "../nudges/birthday-nudges.js";
import { changeRhythmOf, redateAfterBreaks } from "../nudges/renew.js";
import type { makeDates } from "../regulars/dates.js";
import { payFirstFriend } from "../promises/star-events.js";
import { countStreak } from "../streak/count.js";

export interface Birthday {
  month: number;
  day: number;
  // Optional, only to say how old they turn.
  year: number | null;
}

// A friend's pronouns (specs/003-friends, "Pronouns"): She/her, He/him or They/them on screen, only for counting.
export const pronounChoices = ["she", "he", "they"] as const;
export type Pronouns = (typeof pronounChoices)[number];

// "What would you like with Leo?" in the first setup (specs/019-first-setup, "What gets saved").
export const friendHopeChoices = ["closer", "steady", "back", "gentle"] as const;
export type FriendHope = (typeof friendHopeChoices)[number];

// A friend's name in parts (specs/003-friends, "Names and contact photo"): only the first name is needed.
export interface Names {
  firstName: string;
  middleName: string | null;
  lastName: string | null;
}

export interface Friend extends Names {
  id: string;
  // What the app shows nearly everywhere: the first name, or "Sam K." when it needs telling apart (shortNameOf).
  shortName: string;
  // The phone's Contacts identifier, so the app reads the photo on the phone; null when not linked to a contact.
  contactId: string | null;
  // null is rhythm None: never overdue.
  rhythmDays: number | null;
  birthday: Birthday | null;
  // null when not set, which is fine: nothing guesses it.
  pronouns: Pronouns | null;
  // Empty when never asked.
  hopes: FriendHope[];
  pips: number;
  // Your local date (YYYY-MM-DD), or null before the first catch-up (F4).
  lastCaughtUpOn: string | null;
  // "Nudges about Noah a day" (1, 2 or 3) and whether Nudge makes birthday nudges for them (specs/006-nudges, 7).
  nudgesADay: number;
  birthdayNudges: boolean;
}

// A friend as stored, with the local date you added them (in your time zone now), which a rhythm counts from until
// the first catch-up.
export interface StoredFriend extends Friend {
  addedOn: string;
  // The rest of the rhythm (rules/rhythm.ts RhythmFriend): a "more often" due day, a waiting "less often" rhythm, and
  // the days they cancelled on you ("Sam cancelled").
  rhythmDueOn: string | null;
  nextRhythmDays: number | null;
  cancelledOn: string[];
  // The latest break (specs/003-friends, "Taking a break"): local dates, or null. breakUntil is the day they're back;
  // null with breakStartedOn set is "Until I'm ready". Kept after the break, so the rhythm counts from breakUntil.
  breakStartedOn: string | null;
  breakUntil: string | null;
}

export interface NewFriend extends Names {
  contactId: string | null;
  rhythmDays: number | null;
  birthday: Birthday | null;
  pronouns: Pronouns | null;
  hopes: FriendHope[];
}

// A friend in Recently deleted, with the local day they were deleted.
export interface DeletedFriend {
  friend: StoredFriend;
  deletedAt: Date;
  deletedOn: string;
}

// A change to a friend: only the fields given change. middleName, lastName, contactId, birthday or pronouns null removes it;
// rhythmDays null is rhythm None.
// onBreak starts a break until that day (null: until you're ready), or ends one today when null.
export type FriendChanges = Partial<NewFriend> & {
  onBreak?: { until: string | null } | null;
  nudgesADay?: number;
  birthdayNudges?: boolean;
};

// On a break today: the rule lives with the rest of the rhythm (rules/rhythm.ts).
export { onBreakOn };

// Your friends (specs/003-friends). Every query is by your own user id as well as the friend's, so one account can
// never reach another's friend: someone else's id simply isn't found. timeZone is your account's, for addedOn.
export interface FriendStore {
  // Adds a friend at 3 pips, with the "new friend" row of their pips history, and their birthday's nudge if it falls
  // today or on a coming day already prepared (birthdayNudgeNow). today is your local date. null when you have no
  // account yet (the app makes it with PUT /v1/me on opening).
  add(userId: string, timeZone: string, today: string, friend: NewFriend): Promise<StoredFriend | null>;
  find(userId: string, timeZone: string, id: string): Promise<StoredFriend | null>;
  // In the order you added them.
  list(userId: string, timeZone: string): Promise<StoredFriend[]>;
  // Changes a friend; a rhythm that really changes, and a break starting or ending, also write a friend_changes row, in
  // the same transaction, so the friend's history keeps it. today is your local date. null when they aren't your
  // friend.
  change(userId: string, timeZone: string, today: string, id: string, changes: FriendChanges): Promise<StoredFriend | null>;
  // Moves a friend to Recently deleted at `now` (question H): hidden everywhere with their part of every bubble, history
  // kept. Already there: "deleted" again. "not_found" when they aren't your friend.
  // today: the Nudge day it counts on, as with a break (specs/008-stars-streak: deleting a late friend puts the flame out).
  remove(userId: string, today: string, now: Date, id: string): Promise<"deleted" | "not_found">;
  // Brings a friend back from Recently deleted with everything of theirs; a part of a promise whose day passed while
  // they were hidden comes back called off, so restoring never breaks a promise. Not deleted: answered as they are.
  // null when they aren't your friend or their wipe day (in `timeZone`) has come, counted in real days (`realToday`,
  // no Next days) as the wipe counts them; `today` is the day the promises' days are compared with.
  restore(userId: string, timeZone: string, today: string, realToday: string, now: Date, id: string): Promise<StoredFriend | null>;
  // Your friends in Recently deleted, newest first, with the day each was deleted in `timeZone`; none past their wipe
  // day (by `realToday`, as restore), whether or not the job has run yet.
  recentlyDeleted(userId: string, timeZone: string, realToday: string): Promise<DeletedFriend[]>;
  // Gone for good ("Delete now"), their stars kept (wipeFriend); false when they aren't yours or aren't in Recently
  // deleted.
  deleteNow(userId: string, id: string): Promise<boolean>;
}

interface Row {
  id: string;
  deleted_at: Date | null;
  first_name: string;
  middle_name: string | null;
  last_name: string | null;
  // Another of your friends has the same first name (shortNameOf).
  first_name_shared: boolean;
  contact_id: string | null;
  rhythm_days: number | null;
  rhythm_due_on: string | null;
  next_rhythm_days: number | null;
  cancelled_on: string[];
  birthday_month: number | null;
  birthday_day: number | null;
  birthday_year: number | null;
  birthday_nudges: boolean;
  pronouns: Pronouns | null;
  hopes: FriendHope[];
  nudges_a_day: number;
  pips: number;
  last_caught_up_on: string | null;
  added_on: string;
  break_started_on: string | null;
  break_until: string | null;
}

// SQL: the days a friends row named `row` cancelled a promise with you on its day ("Sam cancelled", F4), any order.
// A function declaration, like firstNameShared, so renew.ts can use it while the two modules load each other.
export function cancelledOnSql(row: string): string {
  return `array(select b.day::text from bubble_members p join bubbles b on b.id = p.bubble_id
                where p.user_id = ${row}.user_id and p.friend_id = ${row}.id and p.state = 'friend_cancelled'
                  and b.deleted_at is null and b.day is not null)`;
}

// Dates as text (YYYY-MM-DD): pg would otherwise turn them into a Date at midnight in the server's time zone. $2 is
// your time zone. Read from a friends row named f. Every read of your friends adds `f.deleted_at is null`: one in
// Recently deleted is hidden everywhere.
const columns = `id, deleted_at, first_name, middle_name, last_name, contact_id, ${firstNameShared("f")} as first_name_shared,
  rhythm_days, rhythm_due_on::text as rhythm_due_on, next_rhythm_days, ${cancelledOnSql("f")} as cancelled_on,
  birthday_month, birthday_day, birthday_year, birthday_nudges, pronouns, hopes, nudges_a_day, pips,
  last_caught_up_on::text as last_caught_up_on, ${daySql("created_at", "$2")}::text as added_on,
  break_started_on::text as break_started_on, break_until::text as break_until`;

// The old single name column, kept filled while the release before the names can still run (expand, then contract;
// migration 0006): the parts joined with spaces, cut to its 60 characters.
export function joinedName(names: Names): string {
  const whole = [names.firstName, names.middleName, names.lastName].filter((part) => part !== null).join(" ");
  // Cut by characters, as the column's check counts them, never through the middle of one.
  return Array.from(whole).slice(0, 60).join("").trimEnd();
}

// SQL: whether another of the same user's friends has this friend's first name (shortNameOf), for a friends row
// named by `row`. Two first names are the same whatever their case or the spaces around them.
export function firstNameShared(row: string): string {
  return `exists (select 1 from friends other where other.user_id = ${row}.user_id and other.id <> ${row}.id
          and other.deleted_at is null and lower(btrim(other.first_name)) = lower(btrim(${row}.first_name)))`;
}

// Splits text into letters as a reader sees them (a whole accented letter, never half of one).
const letters = new Intl.Segmenter();

// The name the app shows nearly everywhere (specs/003-friends, "Same first name"): the first name, but when another of
// your friends (not in Recently deleted) has the same first name and this one has a last name, its first letter too ("Sam K."). With no last
// name to tell them apart it stays "Sam". Worked out on every read, so a second Sam changes the first one's too.
export function shortNameOf(names: { firstName: string; lastName: string | null }, firstNameShared: boolean): string {
  const initial = names.lastName === null ? undefined : Array.from(letters.segment(names.lastName))[0]?.segment;
  return firstNameShared && initial !== undefined ? `${names.firstName} ${initial.toUpperCase()}.` : names.firstName;
}

export function friendFrom(row: Row): StoredFriend {
  const names = { firstName: row.first_name, lastName: row.last_name };
  return {
    id: row.id,
    firstName: row.first_name,
    middleName: row.middle_name,
    lastName: row.last_name,
    shortName: shortNameOf(names, row.first_name_shared),
    contactId: row.contact_id,
    rhythmDays: row.rhythm_days,
    // The database holds month and day together or neither (friends_birthday check).
    birthday:
      row.birthday_month === null || row.birthday_day === null
        ? null
        : { month: row.birthday_month, day: row.birthday_day, year: row.birthday_year },
    pronouns: row.pronouns,
    hopes: row.hopes,
    pips: row.pips,
    lastCaughtUpOn: row.last_caught_up_on,
    nudgesADay: row.nudges_a_day,
    birthdayNudges: row.birthday_nudges,
    addedOn: row.added_on,
    rhythmDueOn: row.rhythm_due_on,
    nextRhythmDays: row.next_rhythm_days,
    cancelledOn: row.cancelled_on,
    breakStartedOn: row.break_started_on,
    breakUntil: row.break_until,
  };
}

// Wipes a friend in Recently deleted for good, inside the caller's transaction: what their rows earned is added to
// users.stars_from_wiped first (kept for a rollback to F7 task 1; the star ledger keeps their rows, so the total never
// drops); then the friend goes, with their history and their
// rows (cascade), and any bubble left with nobody on it (the delete_empty_bubble trigger). The friend is locked first,
// as every change to their bubbles locks them (promises/change.ts lockWithFriends), then their bubbles in id order, so
// two wipes sharing bubbles take them in the same order instead of the trigger's. One action at a time for you first
// (as keeping and "Delete now" for a promise take it), so two wipes of yours never cross through a make-up link. false
// when they aren't yours or aren't in Recently deleted.
export async function wipeFriend(db: pg.ClientBase, userId: string, id: string): Promise<boolean> {
  await db.query("select pg_advisory_xact_lock(hashtext('keep:' || $1))", [userId]);
  const found = await db.query("select 1 from friends where user_id = $1 and id = $2 and deleted_at is not null for update", [
    userId,
    id,
  ]);
  if (found.rowCount === 0) return false;
  await db.query(
    `select 1 from bubbles b join bubble_members p on p.bubble_id = b.id
     where p.user_id = $1 and p.friend_id = $2 order by b.id for update of b`,
    [userId, id],
  );
  await db.query(
    `update users set stars_from_wiped = stars_from_wiped
       + (select coalesce(sum(stars_earned), 0) from bubble_members where user_id = $1 and friend_id = $2)
     where id = $1`,
    [userId, id],
  );
  // A repeat goes with the last friend on it: left with nobody, a reminder would read as Just me and go on, and a promise
  // needs a friend. One also with someone else goes on for them.
  await db.query(
    `delete from regulars g using regular_friends f
     where f.regular_id = g.id and f.friend_id = $2 and g.user_id = $1
       and not exists (select 1 from regular_friends other where other.regular_id = g.id and other.friend_id <> $2)`,
    [userId, id],
  );
  // The flame's days while they were here stay as counted (streak/count.ts): without them those can't be counted again.
  await db.query(
    `update streak_days s set fixed = true from friends f
     where s.user_id = $1 and f.id = $2
       and (s.day < f.deleted_on or (s.day = f.deleted_on and (s.change = 'out' or (s.change = 'paused' and s.saved))))`,
    [userId, id],
  );
  await db.query("delete from friends where user_id = $1 and id = $2", [userId, id]);
  return true;
}

// Friend ids are UUIDs; anything else can't be one of yours, and Postgres would refuse to compare it.
const uuid = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
export const isFriendId = (id: string): boolean => uuid.test(id);

// Your friends, oldest first, none in Recently deleted. `db` is the pool, or a client inside a transaction.
export async function readFriends(db: Pick<pg.Pool, "query">, userId: string, timeZone: string): Promise<StoredFriend[]> {
  const result = await db.query<Row>(`select ${columns} from friends f where user_id = $1 and deleted_at is null order by f.created_at, f.id`, [userId, timeZone]);
  return result.rows.map(friendFrom);
}

// `goOn` makes the dates of a restored friend's repeats. Handed in, as its file loads this one.
export function createFriendStore(pool: pg.Pool, goOn: typeof makeDates): FriendStore {
  return {
    add(userId, timeZone, today, friend) {
      return inTransaction(pool, async (db) => {
        // One action at a time for you, as answering and the nightly job take it, for the birthday's nudge.
        if (friend.birthday !== null) await db.query("select pg_advisory_xact_lock(hashtext('keep:' || $1))", [userId]);
        // One statement, so the friend and their first pips row are made together or not at all. Selecting from
        // users makes nothing when the account doesn't exist.
        const result = await db.query<Row>(
          `with friend as (
             insert into friends (user_id, name, first_name, middle_name, last_name, contact_id, rhythm_days,
                                  birthday_month, birthday_day, birthday_year, pronouns, hopes)
             select id, $11, $3, $4, $5, $6, $7, $8, $9, $10, $12, $13 from users where id = $1
             returning *
           ), first_pips as (
             insert into pip_changes (user_id, friend_id, from_pips, to_pips, reason)
             select user_id, id, null, pips, 'new_friend' from friend
           )
           select ${columns} from friend f`,
          [
            userId,
            timeZone,
            friend.firstName,
            friend.middleName,
            friend.lastName,
            friend.contactId,
            friend.rhythmDays,
            friend.birthday?.month ?? null,
            friend.birthday?.day ?? null,
            friend.birthday?.year ?? null,
            joinedName(friend),
            friend.pronouns,
            friend.hopes,
          ],
        );
        const row = result.rows[0];
        if (row === undefined) return null;
        const added = friendFrom(row);
        await payFirstFriend(db, userId);
        await birthdayNudgeNow(db, userId, added, today);
        return added;
      });
    },
    async find(userId, timeZone, id) {
      if (!isFriendId(id)) return null;
      const result = await pool.query<Row>(
        `select ${columns} from friends f where user_id = $1 and id = $3 and deleted_at is null`,
        [userId, timeZone, id],
      );
      const row = result.rows[0];
      return row === undefined ? null : friendFrom(row);
    },
    list(userId, timeZone) {
      return readFriends(pool, userId, timeZone);
    },
    async change(userId, timeZone, today, id, changes) {
      if (!isFriendId(id)) return null;
      const client = await pool.connect();
      try {
        await client.query("begin");
        // A change that touches birthday nudges or the rhythm takes your one-answer-at-a-time lock first, as answering
        // and the nightly job do, so neither crosses it halfway.
        const touchesNudges = changes.birthdayNudges !== undefined || changes.birthday !== undefined;
        if (touchesNudges || changes.onBreak === null || changes.rhythmDays !== undefined) {
          await client.query("select pg_advisory_xact_lock(hashtext('keep:' || $1))", [userId]);
        }
        // Locked, so two changes at once each log the rhythm it really changed from.
        const before = await client.query<{
          first_name: string;
          middle_name: string | null;
          last_name: string | null;
          rhythm_days: number | null;
          break_started_on: string | null;
          break_until: string | null;
          next_rhythm_days: number | null;
          birthday_nudges: boolean;
          birthday_month: number | null;
          birthday_day: number | null;
          birthday_year: number | null;
        }>(
          `select first_name, middle_name, last_name, rhythm_days, next_rhythm_days, birthday_nudges, birthday_month,
                  birthday_day, birthday_year, break_started_on::text as break_started_on, break_until::text as break_until
           from friends where user_id = $1 and id = $2 and deleted_at is null for update`,
          [userId, id],
        );
        const old = before.rows[0];
        if (old === undefined) {
          await client.query("rollback");
          return null;
        }
        // Column names come only from this code; values are always parameters.
        const values: unknown[] = [userId, id];
        // updated_at is the set_updated_at trigger's job.
        const sets: string[] = [];
        const set = (column: string, value: unknown): void => {
          values.push(value);
          sets.push(`${column} = $${String(values.length)}`);
        };
        if (changes.firstName !== undefined || changes.middleName !== undefined || changes.lastName !== undefined) {
          // The parts after this change, so the old single name can be kept to match.
          const names: Names = {
            firstName: changes.firstName ?? old.first_name,
            middleName: changes.middleName === undefined ? old.middle_name : changes.middleName,
            lastName: changes.lastName === undefined ? old.last_name : changes.lastName,
          };
          set("first_name", names.firstName);
          set("middle_name", names.middleName);
          set("last_name", names.lastName);
          set("name", joinedName(names));
        }
        if (changes.contactId !== undefined) set("contact_id", changes.contactId);
        if (changes.pronouns !== undefined) set("pronouns", changes.pronouns);
        if (changes.hopes !== undefined) set("hopes", changes.hopes);
        if (changes.nudgesADay !== undefined) set("nudges_a_day", changes.nudgesADay);
        if (changes.birthdayNudges !== undefined) set("birthday_nudges", changes.birthdayNudges);
        if (changes.birthday !== undefined) {
          set("birthday_month", changes.birthday?.month ?? null);
          set("birthday_day", changes.birthday?.day ?? null);
          set("birthday_year", changes.birthday?.year ?? null);
        }
        const wasOnBreak = onBreakOn({ breakStartedOn: old.break_started_on, breakUntil: old.break_until }, today);
        // After a move to a time zone up to two days behind, today can be before the day a break started. Changing
        // that break then moves its start to today, so its end (always today or later) is never before its start.
        const startsLater = wasOnBreak && old.break_started_on !== null && today < old.break_started_on;
        // A break starting, moving its end, or ending, for the history, so it can always tell when a break ended.
        let breakChange: { kind: string; from: string | null; to: string | null } | null = null;
        if (changes.onBreak !== undefined && changes.onBreak !== null) {
          if (!wasOnBreak) {
            set("break_started_on", today);
            breakChange = { kind: "break_started", from: null, to: changes.onBreak.until };
          } else if (changes.onBreak.until !== old.break_until) {
            if (startsLater) set("break_started_on", today);
            breakChange = { kind: "break_moved", from: old.break_until, to: changes.onBreak.until };
          }
          set("break_until", changes.onBreak.until);
        } else if (changes.onBreak === null && wasOnBreak) {
          // Ends today: the rhythm counts again from today.
          if (startsLater) set("break_started_on", today);
          set("break_until", today);
          breakChange = { kind: "break_ended", from: null, to: today };
        }
        if (sets.length > 0) {
          await client.query(`update friends set ${sets.join(", ")} where user_id = $1 and id = $2`, values);
        }
        if (breakChange?.kind === "break_ended") await redateAfterBreaks(client, userId, today);
        // The rhythm by 5a (more often now, less often after the next catch-up), after any break change above.
        if (changes.rhythmDays !== undefined) await changeRhythmOf(client, userId, id, changes.rhythmDays, today);
        // The history keeps the rhythm you chose: one waiting for the next catch-up counts, so choosing it again logs
        // nothing and going back to the running one logs dropping it.
        const chosen = old.next_rhythm_days ?? old.rhythm_days;
        if (changes.rhythmDays !== undefined && changes.rhythmDays !== chosen) {
          await client.query(
            `insert into friend_changes (user_id, friend_id, kind, from_value, to_value, day)
             values ($1, $2, 'rhythm', $3, $4, $5)`,
            [userId, id, chosen?.toString() ?? null, changes.rhythmDays?.toString() ?? null, today],
          );
        }
        if (breakChange !== null) {
          await client.query(
            `insert into friend_changes (user_id, friend_id, kind, from_value, to_value, day)
             values ($1, $2, $3, $4, $5, $6)`,
            [userId, id, breakChange.kind, breakChange.from, breakChange.to, today],
          );
        }
        const after = await client.query<Row>(`select ${columns} from friends f where user_id = $1 and id = $3`, [
          userId,
          timeZone,
          id,
        ]);
        const changed = after.rows[0] === undefined ? null : friendFrom(after.rows[0]);
        const switchedOn = changes.birthdayNudges === true && !old.birthday_nudges;
        if (changed !== null && changes.birthday !== undefined) {
          const was =
            old.birthday_month === null || old.birthday_day === null
              ? null
              : { month: old.birthday_month, day: old.birthday_day, year: old.birthday_year };
          await followBirthday(client, userId, id, was, changed.birthday, today);
        }
        if (changed !== null && switchedOn) await endPassedBirthdayNudges(client, userId, changed, today);
        // A break ending on the birthday too: the night skipped them, and won't prepare that day again.
        if (changed !== null && (changes.birthday !== undefined || switchedOn || breakChange?.kind === "break_ended")) {
          await birthdayNudgeNow(client, userId, changed, today);
        }
        await client.query("commit");
        return changed;
      } catch (error) {
        await client.query("rollback");
        throw error;
      } finally {
        client.release();
      }
    },
    async recentlyDeleted(userId, timeZone, realToday) {
      const result = await pool.query<Row>(
        `select ${columns} from friends f where user_id = $1 and deleted_at is not null order by deleted_at desc, id`,
        [userId, timeZone],
      );
      return result.rows
        .flatMap((row) => (row.deleted_at === null ? [] : [{ friend: friendFrom(row), deletedAt: row.deleted_at }]))
        .map(({ friend, deletedAt }) => ({ friend, deletedAt, deletedOn: dayAt(timeZone, deletedAt).date }))
        .filter(({ deletedOn }) => wipedOn(deletedOn) > realToday);
    },
    async deleteNow(userId, id) {
      if (!isFriendId(id)) return false;
      return inTransaction(pool, (db) => wipeFriend(db, userId, id));
    },
    async remove(userId, today, now, id) {
      if (!isFriendId(id)) return "not_found";
      // Their bubbles' rows stay as they are, hidden with them (promises/read.ts). Their reminders go to Recently
      // deleted with them, at the same moment, so restoring them brings back those and no others (specs/012-reminders).
      return inTransaction(pool, async (db) => {
        await db.query("select pg_advisory_xact_lock(hashtext('keep:' || $1))", [userId]);
        const result = await db.query<{ deleted_at: Date }>(
          `update friends set deleted_on = case when deleted_at is null then $4::date else deleted_on end,
             deleted_at = coalesce(deleted_at, $3) where user_id = $1 and id = $2 returning deleted_at`,
          [userId, id, now, today],
        );
        const deletedAt = result.rows[0]?.deleted_at;
        if (deletedAt === undefined) return "not_found";
        await db.query(
          "update reminders set deleted_at = $3 where user_id = $1 and friend_id = $2 and deleted_at is null",
          [userId, id, deletedAt],
        );
        // Counted while they can still be read: "Delete now" may come next.
        await countStreak(db, userId, today);
        return "deleted";
      });
    },
    restore(userId, timeZone, today, realToday, now, id) {
      if (!isFriendId(id)) return Promise.resolve(null);
      return inTransaction(pool, async (db) => {
        // Your one-answer-at-a-time lock first, as in change: their rhythm nudge may get new dates below.
        await db.query("select pg_advisory_xact_lock(hashtext('keep:' || $1))", [userId]);
        // Locked, so the wipe or "Delete now" at the same moment either finds them back or wipes them first.
        const found = await db.query<{ deleted_at: Date | null }>(
          "select deleted_at from friends where user_id = $1 and id = $2 for update",
          [userId, id],
        );
        const deletedAt = found.rows[0]?.deleted_at;
        // From their wipe day on they're gone, whether or not the job has run yet.
        if (deletedAt === undefined || (deletedAt !== null && realToday >= wipedOn(dayAt(timeZone, deletedAt).date))) {
          return null;
        }
        if (deletedAt !== null) {
          await db.query("update friends set deleted_at = null, deleted_on = null where user_id = $1 and id = $2", [userId, id]);
          await db.query("update reminders set deleted_at = null where user_id = $1 and friend_id = $2 and deleted_at = $3", [
            userId,
            id,
            deletedAt,
          ]);
          // Their open part of a promise comes back called off, so restoring never breaks a promise or reopens one:
          // when its day passed while they were hidden, the day they were deleted included (rules/promises.ts
          // restoredState; one already overdue when they were deleted waits for the check-in), or when your other
          // parts were all answered meanwhile (Lunch called off or kept with Leo while Sam was away).
          await db.query(
            `update bubble_members p set state = 'cancelled' from bubbles b
             where b.id = p.bubble_id and p.user_id = $1 and p.friend_id = $2 and p.state = 'open' and b.kind = 'promise'
               and ((b.day >= $5 and b.day < $3)
                 or (not exists (select 1 from bubble_members o left join friends other on other.id = o.friend_id
                                 where o.bubble_id = b.id and o.user_id = $1 and o.id <> p.id and o.state = 'open'
                                   and other.deleted_at is null)
                     and exists (select 1 from bubble_changes c where c.bubble_id = b.id and c.user_id = $1
                                 and c.kind in ('done', 'cancelled') and c.undone_at is null and c.created_at >= $4)))`,
            [userId, id, today, deletedAt, dayAt(timeZone, deletedAt).date],
          );
          // A break that ran out while they were hidden: the nightly job passed them by.
          await redateAfterBreaks(db, userId, today);
          // Their repeats go on from today, now: the next hour's run could be after today's ping.
          await goOn(db, { id: userId, timeZone }, today, now);
        }
        const after = await db.query<Row>(`select ${columns} from friends f where user_id = $1 and id = $3`, [
          userId,
          timeZone,
          id,
        ]);
        const row = after.rows[0];
        return row === undefined ? null : friendFrom(row);
      });
    },
  };
}
