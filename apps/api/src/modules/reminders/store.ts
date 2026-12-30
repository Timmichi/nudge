// Your reminders (specs/012-reminders, plan.md "Routes"): make, change, delete, restore and Delete now. Every query is
// by your own user_id, so someone else's reminder reads as not found. Pings are worked out by rules/reminders.ts.
import type pg from "pg";
import { skipIn } from "../nudges/answers.js";
import { inTransaction } from "../../db.js";
import { daySql } from "../../rules/day.js";
import { tapOf, type Tap } from "../../rules/late.js";
import { wipedOn } from "../../rules/recently-deleted.js";
import { allToCome, daysLate, defaultReminderPings, inTray, movedLater, reminderDay, type Ping } from "../../rules/reminders.js";
import { isFriendId } from "../friends/friends.js";
import { allYourFriends } from "../promises/store.js";
import { defaultsToSwitchOn } from "./promise-reminder.js";
import { reminderColumns, savedNames, shown, type Rule, type StoredName } from "./shape.js";
import { lastUndo, undoOf } from "./undo.js";
import { oneOfEachRepeat } from "../../rules/repeats.js";
import type { Timing } from "../../rules/part-of-day.js";
import type { CountsAs } from "../../rules/stars.js";

export type Db = Pick<pg.PoolClient, "query">;

export interface SavedPing extends Ping {
  sent: boolean;
}

export interface Reminder {
  id: string;
  // null = Just me.
  friendId: string | null;
  what: string;
  // Its line, "Read poems with Ingrid" (shape.ts reminderSentences).
  sentence: string;
  shortSentence: string;
  details: string;
  // WHEN IT HAPPENS.
  happensOn: string | null;
  // Its day; null = No day yet.
  day: string | null;
  pings: SavedPing[];
  // The promise it belongs to (S4); null for one made by hand.
  promiseId: string | null;
  // A promise's Remind me row; always true for one made by hand.
  on: boolean;
  // Which of a promise's own you changed yourself, its times or its switch: a new time of day leaves that one as it is
  // (promise-reminder.ts movePromiseReminder). Left out on one made by hand.
  byHand?: { times: boolean; switch: boolean };
  done: boolean;
  // The repeat it is one date of ("Every day"); left out when it doesn't repeat.
  repeat?: { words: string; regularId: string };
}

// What a promise's `byHand` is worked out from: its switch, and when its default times were made and for what.
export type MadeFor = { switchedByHand: boolean; madeAt: string; timeZone: string; day: string } & Timing;

// A reminder as reminderColumns reads it: the friends and Counts as its line is made from, in place of the line, its
// repeat's rule, in place of the words, and what `byHand` is worked out from.
export type StoredReminder = Omit<Reminder, "sentence" | "shortSentence" | "repeat" | "byHand"> & {
  // null on one made by hand.
  madeFor: MadeFor | null;
  names: StoredName[];
  countsAs: CountsAs | null;
  regular: Rule | null;
  // The date its repeat made it for, also once the repeat is gone; null when it was made by itself.
  regularDay: string | null;
};

export interface NewReminder {
  actionId: string;
  friendId: string | null;
  what: string;
  details: string;
  happensOn: string | null;
  // null: the default.
  pings: Ping[] | null;
  // "Remind me instead" on a just-in-time or birthday nudge: that nudge, Skipped in the same transaction, and your
  // Nudge day for the skip; null when it answers nothing.
  fromBubble: { id: string; today: string } | null;
}

export interface ReminderChange {
  // The app's id for this change, so Undo gives back the day, WHEN IT HAPPENS and pings it replaced; none: no Undo.
  actionId?: string | undefined;
  what?: string | undefined;
  details?: string | undefined;
  // null: Just me.
  friendId?: string | null | undefined;
  // null: no WHEN IT HAPPENS.
  happensOn?: string | null | undefined;
  // Replaces the pings not sent yet.
  pings?: Ping[] | undefined;
  // A promise's Remind me row: false switches it off, keeping its pings; true back on.
  on?: boolean | undefined;
}

// past_ping: a ping not in the future; no_ping: a promise's Remind me row switched on with no ping to come.
type Refused = { status: "not_found" | "past_ping" | "no_ping" };
// not_open, not_skippable: the nudge it answers can't be Skipped (answered already, not on today's board, a rhythm
// nudge or a promise); bad_request: its actionId was used for something else, or its WHEN IT HAPPENS is before today.
export type Made =
  | { status: "made" | "resent"; reminder: Reminder }
  | Refused
  | { status: "not_open" | "not_skippable" | "bad_request" };
// not_a_promise: `on` sent for a reminder made by hand, which has no Remind me row; no_undo: an actionId sent for a
// promise's own reminder, whose Remind me Undo wouldn't switch back; past_day: WHEN IT HAPPENS sent for a day before
// today; one_date: WHEN IT HAPPENS sent for one date of a repeat, which has none.
export type Changed =
  | { status: "changed"; reminder: Reminder }
  | Refused
  | { status: "not_a_promise" | "no_undo" | "past_day" | "one_date" };

// A day before today (your Nudge day): with no ping needed, it would land in the tray days late as it's made.
const beforeToday = (today: string, day: string | null | undefined): boolean => day != null && day < today;

export interface DeletedReminder {
  reminder: Reminder;
  deletedAt: Date;
  // Your local date it was deleted on.
  deletedOn: string;
}

// A row in Today's reminders tray: the reminder, and from the 3rd day after its day how late it is ("Still need it?").
export interface TrayReminder extends Reminder {
  daysLate: number | null;
}

export interface ReminderStore {
  // Today's reminders tray on `today` (a Nudge day), soonest first: from its day (or first ping's day) until it's
  // ticked or deleted, then those with No day yet, every day (Tim, 2026-12-22). Then those ticked during `ticked.today` (your real Nudge day in `ticked.timeZone`),
  // done, soonest first, until that day ends. A promise's own pings show only as the promise's bell, never here
  // (spec, decision 2).
  tray(userId: string, today: string, ticked: { timeZone: string; today: string }): Promise<TrayReminder[]>;
  // What the tray will have from each of these later days' own reminders, as things stand now, every date of a repeat
  // included: for a phone with no connection that day (specs/020-offline). Not what's left from before it.
  trayAhead(userId: string, days: string[]): Promise<Reminder[][]>;
  // Coming up's reminders (spec 6): those after `today` (a Nudge day) by their next ping still to come, and those with
  // No day yet, newest first. Never done or deleted; a promise's own reminder as in the tray. A repeating one is there on
  // its next date, and on any you `moved` by itself.
  comingUp(userId: string, today: string): Promise<{ ahead: { reminder: Reminder; moved: boolean }[]; noDayYet: Reminder[] }>;
  // `tap`: when you tapped it, for one sent later (now if left out). A ping passed since is left out, its day kept.
  make(userId: string, timeZone: string, now: Date, reminder: NewReminder, tap?: Tap): Promise<Made>;
  change(userId: string, timeZone: string, now: Date, id: string, change: ReminderChange, tap?: Tap): Promise<Changed>;
  // Into Recently deleted; false when it isn't yours. Already deleted: true.
  remove(userId: string, id: string, now: Date): Promise<boolean>;
  // Out of Recently deleted; null when it isn't yours. Not deleted: answered as it is.
  restore(userId: string, id: string, today: string): Promise<Reminder | null>;
  // Gone for good; false when it isn't yours or isn't in Recently deleted.
  deleteNow(userId: string, id: string): Promise<boolean>;
  // Your deleted reminders, newest first, leaving out the later dates of a repeat you stopped and any the wipe is due to take (as of `realToday`, your real date).
  recentlyDeleted(userId: string, timeZone: string, realToday: string): Promise<DeletedReminder[]>;
}

// Your reminder with this id, deleted or not (`deleted` says which), locked for the change when `lock`.
export async function read(db: Db, userId: string, id: string, lock = false): Promise<(StoredReminder & { deleted: boolean }) | null> {
  if (!isFriendId(id)) return null;
  const found = await db.query<StoredReminder & { deleted: boolean }>(
    `select ${reminderColumns}, r.deleted_at is not null as deleted from reminders r where r.user_id = $1 and r.id = $2
     ${lock ? "for update of r" : ""}`,
    [userId, id],
  );
  return found.rows[0] ?? null;
}

export { shown };

// Into Recently deleted; false when it isn't yours.
export async function hideReminder(db: Db, userId: string, id: string, now: Date): Promise<boolean> {
  const result = await db.query(
    `update reminders set deleted_at = coalesce(deleted_at, $3), undo = undo || '{"ended": true}'
     where user_id = $1 and id = $2`,
    [userId, id, now],
  );
  return result.rowCount === 1;
}

// Each ping once, in order.
export const unique = (pings: Ping[]): Ping[] =>
  [...new Map(pings.map((p) => [`${p.day} ${p.time}`, p])).values()].sort((a, b) =>
    `${a.day} ${a.time}` < `${b.day} ${b.time}` ? -1 : 1,
  );

export async function addPings(db: Db, reminderId: string, pings: Ping[]): Promise<void> {
  if (pings.length === 0) return;
  await db.query(
    `insert into reminder_pings (reminder_id, day, time)
     select $1, p.day, p.time from unnest($2::date[], $3::time[]) as p(day, time)
     on conflict (reminder_id, day, time) do nothing`,
    [reminderId, pings.map((p) => p.day), pings.map((p) => p.time)],
  );
}

// Soonest first: by its day, then its first ping, then the words, so the order never shuffles between reads.
// No day yet comes after every day.
const soonest = (a: Reminder, b: Reminder): number => {
  const key = (r: Reminder) =>
    `${r.day ?? "9999-12-31"} ${r.pings[0]?.day ?? ""} ${r.pings[0]?.time ?? ""} ${r.what} ${r.id}`;
  return key(a) < key(b) ? -1 : key(a) > key(b) ? 1 : 0;
};

// The repeat a reminder is a date of, for oneOfEachRepeat (rules/repeats.ts).
const repeatId = (reminder: Reminder) => reminder.repeat?.regularId;

// The reminders a list shows (the tray, Coming up), from `reminders r` with your id as $1: not deleted and, by
// default, not done; its friend not deleted. Never a promise's own pings: they are notifications on the promise, shown
// only as its bell (Tim, 2026-12-22).
const listed = (done = "r.done_at is null") => `reminders r left join friends f on f.id = r.friend_id
  where r.user_id = $1 and ${done} and r.deleted_at is null and r.promise_id is null
    and (r.friend_id is null or f.deleted_at is null)`;
const listedReminders = listed();

// Your reminders on these days, done ones too, for the chat's days look-up, each with its own friend. Not one done with
// its promise, which stands for it.
export async function remindersBetween(db: Db, userId: string, from: string, to: string): Promise<(Reminder & { friend: { id: string; shortName: string } | null })[]> {
  const found = await db.query<StoredReminder>(
    `select ${reminderColumns} from ${listed("not coalesce((r.undo ->> 'withPromise')::boolean, false)")} and r.day between $2::date and $3::date`,
    [userId, from, to],
  );
  return found.rows.map((row) => {
    const [name] = savedNames(row.names);
    return { ...shown(row), friend: row.friendId === null || name === undefined ? null : { id: row.friendId, shortName: name } };
  });
}

export function createReminderStore(pool: pg.Pool): ReminderStore {
  return {
    async tray(userId, today, ticked) {
      const found = await pool.query<StoredReminder>(
        // Ticked today, it stays, under the others; not one done with its promise (`withPromise`), which was never in
        // the tray (a promise's own pings never list, above).
        `select ${reminderColumns}
         from ${listed(`(r.done_at is null or (${daySql("r.done_at", "$2")} = $3::date
                         and not coalesce((r.undo ->> 'withPromise')::boolean, false)))`)}`,
        [userId, ticked.timeZone, ticked.today],
      );
      // Only what the tray holds: not one for a later day ticked from Coming up.
      const rows = oneOfEachRepeat(found.rows.filter((r) => inTray(r, today)).map(shown).sort(soonest), repeatId);
      const open = rows.filter((r) => !r.done);
      const done = rows.filter((r) => r.done);
      return [...open, ...done].map((r) => ({ ...r, daysLate: r.done ? null : daysLate(r.day, today) }));
    },

    async trayAhead(userId, days) {
      const found = await pool.query<StoredReminder>(
        `select ${reminderColumns} from ${listedReminders} and r.day >= $2::date`,
        [userId, days[0]],
      );
      return days.map((day) => {
        const rows = found.rows.filter((r) => r.day !== null && r.day >= day && inTray(r, day));
        return oneOfEachRepeat(rows.map(shown).sort(soonest), repeatId);
      });
    },

    async comingUp(userId, today) {
      const found = await pool.query<StoredReminder>(
        `select ${reminderColumns} from ${listedReminders} and (r.day is null or r.day > $2::date)
         order by r.created_at desc, r.id`,
        [userId, today],
      );
      const nextPing = (r: Reminder) => {
        const next = r.pings.find((p) => !p.sent);
        // None left to come: after those with one.
        return next === undefined ? "~" : `${next.day} ${next.time}`;
      };
      const byNextPing = (a: Reminder, b: Reminder) => {
        const key = (r: Reminder) => `${r.day ?? ""} ${nextPing(r)} ${r.what} ${r.id}`;
        return key(a) < key(b) ? -1 : key(a) > key(b) ? 1 : 0;
      };
      const rows = found.rows.map((row) => ({ reminder: shown(row), moved: row.regular !== null && row.day !== row.regularDay }));
      const ahead = rows.filter(({ reminder }) => reminder.day !== null).sort((a, b) => byNextPing(a.reminder, b.reminder));
      return {
        ahead: oneOfEachRepeat(ahead, ({ reminder }) => repeatId(reminder), ({ moved }) => moved),
        noDayYet: rows.flatMap(({ reminder }) => (reminder.day === null ? [reminder] : [])),
      };
    },

    make(userId, timeZone, now, made, tap = tapOf({ timeZone }, undefined, now)) {
      return inTransaction(pool, async (db) => {
        const existing = await db.query<{ id: string }>("select id from reminders where user_id = $1 and action_id = $2", [
          userId,
          made.actionId,
        ]);
        const known = existing.rows[0];
        if (known !== undefined) {
          const reminder = await read(db, userId, known.id);
          // A resend of one since deleted is not found, as a promise's is.
          return reminder === null || reminder.deleted ? { status: "not_found" } : { status: "resent", reminder: shown(reminder) };
        }
        if (beforeToday(tap.today, made.happensOn)) return { status: "bad_request" };
        if (!(await allYourFriends(db, userId, made.friendId === null ? [] : [made.friendId]))) return { status: "not_found" };
        // A day with no time has no ping (Tim, 2026-12-22): it waits in the tray on its day.
        const pings = unique(made.pings ?? defaultReminderPings(timeZone, now, { happensOn: made.happensOn ?? undefined }));
        if (!allToCome(timeZone, pings, tap.at)) return { status: "past_ping" };
        const day = reminderDay(made.happensOn, pings);
        if (beforeToday(tap.today, day)) return { status: "bad_request" };
        if (made.fromBubble !== null) {
          const skipped = await skipIn(db, userId, made.fromBubble.today, now, made.fromBubble.id, made.actionId);
          if (skipped.status !== "answered") return { status: skipped.status };
        }
        const inserted = await db.query<{ id: string }>(
          `insert into reminders (user_id, friend_id, what, details, happens_on, day, action_id)
           values ($1, $2, $3, $4, $5, $6, $7)
           on conflict (user_id, action_id) do nothing returning id`,
          [userId, made.friendId, made.what, made.details, made.happensOn, day, made.actionId],
        );
        const id = inserted.rows[0]?.id;
        // The same actionId saved by a resend that got in first: that one is the reminder.
        if (id === undefined) {
          const first = await db.query<{ id: string }>("select id from reminders where user_id = $1 and action_id = $2", [
            userId,
            made.actionId,
          ]);
          const reminder = await read(db, userId, first.rows[0]?.id ?? "");
          return reminder === null || reminder.deleted ? { status: "not_found" } : { status: "resent", reminder: shown(reminder) };
        }
        await addPings(db, id, pings.filter((ping) => allToCome(timeZone, [ping], now)));
        const reminder = await read(db, userId, id);
        if (reminder === null) throw new Error("a reminder just made can't be read");
        return { status: "made", reminder: shown(reminder) };
      });
    },

    change(userId, timeZone, now, id, sent, tap = tapOf({ timeZone }, undefined, now)) {
      return inTransaction(pool, async (db) => {
        const before = await read(db, userId, id, true);
        if (before === null || before.deleted) return { status: "not_found" };
        const { actionId } = sent;
        const last = actionId === undefined ? null : await lastUndo(db, id);
        // Sent again because its answer never came: answered as it is, also once undone.
        if (last?.undo != null && last.undo.actionId === actionId) return { status: "changed", reminder: shown(before) };
        if (sent.friendId != null && !(await allYourFriends(db, userId, [sent.friendId]))) return { status: "not_found" };
        if (sent.on !== undefined && before.promiseId === null) return { status: "not_a_promise" };
        if (actionId !== undefined && before.promiseId !== null) return { status: "no_undo" };
        if (beforeToday(tap.today, sent.happensOn)) return { status: "past_day" };
        if (before.regularDay !== null && sent.happensOn != null) return { status: "one_date" };
        // A promise's row switched on with its default passed gets the default for now, as new pings.
        const fresh =
          sent.on === true && sent.pings === undefined && before.promiseId !== null
            ? await defaultsToSwitchOn(db, userId, timeZone, now, before.promiseId, tap)
            : null;
        const change = fresh === null ? sent : { ...sent, pings: fresh };
        const happensOn = change.happensOn === undefined ? before.happensOn : change.happensOn;
        const asked = change.pings === undefined ? before.pings.filter((p) => !p.sent) : unique(change.pings);
        const toCome = asked.filter((ping) => allToCome(timeZone, [ping], now));
        // A change ends the last Undo (reminders/undo.ts), so Undo never puts back what it replaced. One sent with an
        // actionId has its own; without one, the last actionId stays, so a resend of that answer is still seen as one.
        // A change to the pings or WHEN IT HAPPENS works the day out again from those still to come (none and no WHEN
        // IT HAPPENS: No day yet). Any other change keeps the day, so No day yet stays. WHEN IT HAPPENS alone, on one
        // that has a day, counts its sent pings too (spec 2: "Send Sam the photos" is in the tray after Friday's ping,
        // and gets Sunday there). A day needs no ping: with none it waits in the tray on its day (Tim, 2026-12-22). One
        // date of a repeat keeps its day whatever its pings.
        const timing = before.regularDay === null && (change.pings !== undefined || change.happensOn !== undefined);
        const dayPings = change.pings === undefined && before.day !== null ? before.pings : asked;
        if (change.pings !== undefined && !allToCome(timeZone, asked, tap.at)) return { status: "past_ping" };
        // A promise's Remind me row on with nothing still to come would show on and never ping.
        if (change.on === true && !asked.some((ping) => allToCome(timeZone, [ping], tap.at))) return { status: "no_ping" };
        // A promise's, each passed between the tap and now: off, as when one is made late.
        const turnsOff = before.promiseId !== null && change.pings !== undefined && asked.length > 0 && toCome.length === 0;
        const on = turnsOff || (change.on === true && toCome.length === 0) ? false : change.on;
        const day = timing ? reminderDay(happensOn, dayPings) : before.day;
        if (timing && change.pings !== undefined && happensOn === null && beforeToday(tap.today, day)) return { status: "past_day" };
        if (change.pings !== undefined) {
          await db.query("delete from reminder_pings where reminder_id = $1 and sent_at is null", [id]);
          await addPings(db, id, toCome);
        }
        // A first WHEN IT HAPPENS on its own, on one with a day, isn't a move: it stays in the tray after its first ping.
        const firstDay = before.day !== null && before.happensOn === null && change.pings === undefined;
        const moved = change.happensOn != null && !firstDay && movedLater(before.day, day);
        const undo =
          actionId === undefined || last === null
            ? null
            : {
                ...undoOf(before, last, actionId, now),
                ...(moved ? { movedAt: now.toISOString() } : {}),
                // Done with its promise, it stays out of the tray.
                ...(last.undo?.withPromise ? { withPromise: true } : {}),
              };
        await db.query(
          `update reminders set what = coalesce($3, what), details = coalesce($4, details),
             undo = case when $12::jsonb is not null then $12
                         when $11::text is null then undo || '{"ended": true}'
                         else coalesce(undo, '{}') || jsonb_build_object('ended', true, 'movedAt', $11::text) end,
             friend_id = case when $5 then $6::uuid else friend_id end, happens_on = $7, day = $8,
             switched_off_at = case when $9::boolean is null then switched_off_at when $9 then null
                                    else coalesce(switched_off_at, $10) end,
             -- Remind me switched by the user, not turned off here: a promise's change of time leaves it as it is from
             -- then on.
             switched_by_hand = switched_by_hand or $13
           where user_id = $1 and id = $2`,
          [
            userId,
            id,
            change.what ?? null,
            change.details ?? null,
            change.friendId !== undefined,
            change.friendId ?? null,
            happensOn,
            day,
            on ?? null,
            now,
            moved ? now.toISOString() : null,
            undo,
            sent.on !== undefined && sent.on === on,
          ],
        );
        const reminder = await read(db, userId, id);
        if (reminder === null) throw new Error("a reminder just changed can't be read");
        return { status: "changed", reminder: shown(reminder) };
      });
    },

    async remove(userId, id, now) {
      if (!isFriendId(id)) return false;
      return hideReminder(pool, userId, id, now);
    },

    async restore(userId, id, today) {
      if (!isFriendId(id)) return null;
      // One of a repeat that has stopped, or whose day has ended, comes back as a reminder that doesn't repeat
      // (specs/016-repeats, 8), so it's in the tray until it's done.
      await pool.query(
        `update reminders r set deleted_at = null,
           (regular_id, regular_day) = (select g.id, r.regular_day from regulars g
             where g.id = r.regular_id and g.ended_at is null and (r.day >= $3::date or r.done_at is not null))
         where r.user_id = $1 and r.id = $2 and r.deleted_at is not null`,
        [userId, id, today],
      );
      const reminder = await read(pool, userId, id);
      return reminder === null ? null : shown(reminder);
    },

    async deleteNow(userId, id) {
      if (!isFriendId(id)) return false;
      const result = await pool.query("delete from reminders where user_id = $1 and id = $2 and deleted_at is not null", [
        userId,
        id,
      ]);
      return result.rowCount === 1;
    },

    async recentlyDeleted(userId, timeZone, realToday) {
      const found = await pool.query<StoredReminder & { deleted: boolean; deletedAt: Date; deletedOn: string }>(
        `select ${reminderColumns}, true as deleted, r.deleted_at as "deletedAt", ${daySql("r.deleted_at", "$2")}::text as "deletedOn"
         from reminders r where r.user_id = $1 and r.deleted_at is not null
           -- Stop repeating deletes a week of them at once: only the one for its day is worth bringing back.
           and not exists (select 1 from regulars g where g.id = r.regular_id and g.ended_at = r.deleted_at
                           and r.day > ${daySql("r.deleted_at", "$2")})
         order by r.deleted_at desc, r.id`,
        [userId, timeZone],
      );
      return found.rows
        .map(({ deletedAt, deletedOn, ...reminder }) => ({ reminder: shown(reminder), deletedAt, deletedOn }))
        .filter(({ deletedOn }) => wipedOn(deletedOn) > realToday);
    },
  };
}
