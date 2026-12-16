// Your reminders (specs/012-reminders, plan.md "Routes"). Every query is by your own user_id, so someone else's reminder reads as not found. Pings are worked out by rules/reminders.ts.
import type pg from "pg";
import { inTransaction } from "../../db.js";
import { allToCome, defaultReminderPings, reminderDay, type Ping } from "../../rules/reminders.js";
import { isFriendId } from "../friends/friends.js";
import { allYourFriends } from "../promises/store.js";

type Db = Pick<pg.PoolClient, "query">;

export interface SavedPing extends Ping {
  sent: boolean;
}

export interface Reminder {
  id: string;
  // null = Just me.
  friendId: string | null;
  what: string;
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
  done: boolean;
}

export interface NewReminder {
  actionId: string;
  friendId: string | null;
  what: string;
  details: string;
  happensOn: string | null;
  // null: the default.
  pings: Ping[] | null;
}


// past_ping: a ping not in the future; no_ping: a day (WHEN IT HAPPENS) but no ping.
type Refused = { status: "not_found" | "past_ping" | "no_ping" };
export type Made = { status: "made" | "resent"; reminder: Reminder } | Refused;


export interface ReminderStore {
  make(userId: string, timeZone: string, now: Date, reminder: NewReminder): Promise<Made>;
}

const columns = `r.id, r.friend_id as "friendId", r.what, r.details, r.happens_on::text as "happensOn", r.day::text as day,
  r.promise_id as "promiseId", r.switched_off_at is null as on, r.done_at is not null as done,
  coalesce((select json_agg(json_build_object('day', p.day::text, 'time', to_char(p.time, 'HH24:MI'),
                                              'sent', p.sent_at is not null) order by p.day, p.time)
            from reminder_pings p where p.reminder_id = r.id), '[]') as pings`;

// Your reminder with this id, deleted or not (`deleted` says which).
async function read(db: Db, userId: string, id: string): Promise<(Reminder & { deleted: boolean }) | null> {
  if (!isFriendId(id)) return null;
  const found = await db.query<Reminder & { deleted: boolean }>(
    `select ${columns}, r.deleted_at is not null as deleted from reminders r where r.user_id = $1 and r.id = $2
`,
    [userId, id],
  );
  return found.rows[0] ?? null;
}

const shown = (row: Reminder & { deleted: boolean }): Reminder => {
  const { id, friendId, what, details, happensOn, day, pings, promiseId, on, done } = row;
  return { id, friendId, what, details, happensOn, day, pings, promiseId, on, done };
};

// Each ping once, in order.
const unique = (pings: Ping[]): Ping[] =>
  [...new Map(pings.map((p) => [`${p.day} ${p.time}`, p])).values()].sort((a, b) =>
    `${a.day} ${a.time}` < `${b.day} ${b.time}` ? -1 : 1,
  );

async function addPings(db: Db, reminderId: string, pings: Ping[]): Promise<void> {
  if (pings.length === 0) return;
  await db.query(
    `insert into reminder_pings (reminder_id, day, time)
     select $1, p.day, p.time from unnest($2::date[], $3::time[]) as p(day, time)
     on conflict (reminder_id, day, time) do nothing`,
    [reminderId, pings.map((p) => p.day), pings.map((p) => p.time)],
  );
}

export function createReminderStore(pool: pg.Pool): ReminderStore {
  return {
    make(userId, timeZone, now, made) {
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
        if (!(await allYourFriends(db, userId, made.friendId === null ? [] : [made.friendId]))) return { status: "not_found" };
        const pings = unique(made.pings ?? defaultReminderPings(timeZone, now, { happensOn: made.happensOn ?? undefined }));
        if (pings.length === 0 && made.happensOn !== null) return { status: "no_ping" };
        if (!allToCome(timeZone, pings, now)) return { status: "past_ping" };
        const inserted = await db.query<{ id: string }>(
          `insert into reminders (user_id, friend_id, what, details, happens_on, day, action_id)
           values ($1, $2, $3, $4, $5, $6, $7)
           on conflict (user_id, action_id) do nothing returning id`,
          [userId, made.friendId, made.what, made.details, made.happensOn, reminderDay(made.happensOn, pings), made.actionId],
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
        await addPings(db, id, pings);
        const reminder = await read(db, userId, id);
        if (reminder === null) throw new Error("a reminder just made can't be read");
        return { status: "made", reminder: shown(reminder) };
      });
    },

  };
}
