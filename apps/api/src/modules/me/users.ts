import type pg from "pg";

export interface Account {
  id: string;
  timeZone: string;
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

export function createUserStore(pool: pg.Pool): UserStore {
  return {
    async find(id) {
      const result = await pool.query<Account>('select id, time_zone as "timeZone" from users where id = $1', [id]);
      return result.rows[0] ?? null;
    },
    async saveTimeZone(id, timeZone) {
      const result = await pool.query<Account>(
        `insert into users (id, time_zone) values ($1, $2)
         on conflict (id) do update set time_zone = excluded.time_zone,
           updated_at = case when users.time_zone is distinct from excluded.time_zone then now() else users.updated_at end
         returning id, time_zone as "timeZone"`,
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
