import type pg from "pg";

export interface Account {
  id: string;
  timeZone: string;
  // Next day's pretend days (specs/006-nudges "The rules"); todayFor adds them. Always 0 in production.
  daysAhead: number;
}

// Your account row. Only these routes read or write it, and always by your own id: no query here takes an id
// from the request body or the URL, so one account can never reach another's row.
export interface UserStore {
  find(id: string): Promise<Account | null>;
  // Makes the account the first time, updates its time zone after that.
  saveTimeZone(id: string, timeZone: string): Promise<Account>;
  // Deletes your account row and, through ON DELETE CASCADE, every row of yours. Deleting an account that's
  // already gone is fine.
  remove(id: string): Promise<void>;
}

// pretendDays: staging and the Mac read days_ahead; production never does, so a value there could never move its days.
export function createUserStore(pool: pg.Pool, { pretendDays = false } = {}): UserStore {
  const columns = `id, time_zone as "timeZone", ${pretendDays ? "days_ahead" : "0"} as "daysAhead"`;
  return {
    async find(id) {
      const result = await pool.query<Account>(`select ${columns} from users where id = $1`, [id]);
      return result.rows[0] ?? null;
    },
    async saveTimeZone(id, timeZone) {
      const result = await pool.query<Account>(
        `insert into users (id, time_zone) values ($1, $2)
         on conflict (id) do update set time_zone = excluded.time_zone
         returning ${columns}`,
        [id, timeZone],
      );
      const row = result.rows[0];
      if (row === undefined) throw new Error("saving the account returned no row");
      return row;
    },
    async remove(id) {
      await pool.query("delete from users where id = $1", [id]);
    },
  };
}
