import type pg from "pg";

export interface Birthday {
  month: number;
  day: number;
  // Optional, only to say how old they turn.
  year: number | null;
}

export interface Friend {
  id: string;
  name: string;
  // null is rhythm None: never overdue.
  rhythmDays: number | null;
  birthday: Birthday | null;
  pips: number;
  // Your local date (YYYY-MM-DD), or null before the first catch-up (F4).
  lastCaughtUpOn: string | null;
}

// A friend as stored, with the local date you added them (in your time zone now), which a rhythm counts from until
// the first catch-up.
export interface StoredFriend extends Friend {
  addedOn: string;
}

export interface NewFriend {
  name: string;
  rhythmDays: number | null;
  birthday: Birthday | null;
}

// Your friends (specs/003-friends). Every query is by your own user id as well as the friend's, so one account can
// never reach another's friend: someone else's id simply isn't found. timeZone is your account's, for addedOn.
export interface FriendStore {
  // Adds a friend at 3 pips, with the "new friend" row of their pips history. null when you have no account yet
  // (the app makes it with PUT /v1/me on opening).
  add(userId: string, timeZone: string, friend: NewFriend): Promise<StoredFriend | null>;
  find(userId: string, timeZone: string, id: string): Promise<StoredFriend | null>;
  list(userId: string, timeZone: string): Promise<StoredFriend[]>;
}

interface Row {
  id: string;
  name: string;
  rhythm_days: number | null;
  birthday_month: number | null;
  birthday_day: number | null;
  birthday_year: number | null;
  pips: number;
  last_caught_up_on: string | null;
  added_on: string;
}

// Dates as text (YYYY-MM-DD): pg would otherwise turn them into a Date at midnight in the server's time zone. $2 is
// your time zone.
const columns = `id, name, rhythm_days, birthday_month, birthday_day, birthday_year, pips,
  last_caught_up_on::text as last_caught_up_on, (created_at at time zone $2)::date::text as added_on`;

export function friendFrom(row: Row): StoredFriend {
  return {
    id: row.id,
    name: row.name,
    rhythmDays: row.rhythm_days,
    // The database holds month and day together or neither (friends_birthday check).
    birthday:
      row.birthday_month === null || row.birthday_day === null
        ? null
        : { month: row.birthday_month, day: row.birthday_day, year: row.birthday_year },
    pips: row.pips,
    lastCaughtUpOn: row.last_caught_up_on,
    addedOn: row.added_on,
  };
}

// Friend ids are UUIDs; anything else can't be one of yours, and Postgres would refuse to compare it.
const uuid = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
export const isFriendId = (id: string): boolean => uuid.test(id);

export function createFriendStore(pool: pg.Pool): FriendStore {
  return {
    async add(userId, timeZone, friend) {
      // One statement, so the friend and their first pips row are made together or not at all. Selecting from
      // users makes nothing when the account doesn't exist.
      const result = await pool.query<Row>(
        `with friend as (
           insert into friends (user_id, name, rhythm_days, birthday_month, birthday_day, birthday_year)
           select id, $3, $4, $5, $6, $7 from users where id = $1
           returning *
         ), first_pips as (
           insert into pip_changes (user_id, friend_id, from_pips, to_pips, reason)
           select user_id, id, null, pips, 'new_friend' from friend
         )
         select ${columns} from friend`,
        [
          userId,
          timeZone,
          friend.name,
          friend.rhythmDays,
          friend.birthday?.month ?? null,
          friend.birthday?.day ?? null,
          friend.birthday?.year ?? null,
        ],
      );
      const row = result.rows[0];
      return row === undefined ? null : friendFrom(row);
    },
    async find(userId, timeZone, id) {
      if (!isFriendId(id)) return null;
      const result = await pool.query<Row>(`select ${columns} from friends where user_id = $1 and id = $3`, [
        userId,
        timeZone,
        id,
      ]);
      const row = result.rows[0];
      return row === undefined ? null : friendFrom(row);
    },
    async list(userId, timeZone) {
      const result = await pool.query<Row>(`select ${columns} from friends where user_id = $1`, [userId, timeZone]);
      return result.rows.map(friendFrom);
    },
  };
}
