import { randomUUID } from "node:crypto";
import { readFile } from "node:fs/promises";
import pg from "pg";
import { afterAll, describe, expect, it } from "vitest";

// Migration 0038 (specs/005-promises; Tim, 2026-12-22): promises to yourself go, with the stars they earned, and every
// promise then needs a friend. Run on the real tables with the old rule put back, all undone by the rollback.
const pool = new pg.Pool({ connectionString: process.env.DATABASE_URL, max: 2 });

afterAll(async () => {
  await pool.end();
});

const migration = () => readFile(new URL("../../prisma/migrations/0038_promises_need_a_friend/migration.sql", import.meta.url), "utf8");

async function beforeTheRule(run: (db: pg.PoolClient) => Promise<void>): Promise<void> {
  const db = await pool.connect();
  try {
    await db.query("begin");
    // Other tests share these tables and are out of step with the ledger on purpose; only this test's rows may count.
    await db.query("delete from users");
    await db.query("alter table bubble_members alter column friend_id drop not null");
    await run(db);
  } finally {
    await db.query("rollback");
    db.release();
  }
}

interface Row {
  friend: string | null;
  state?: string;
  stars?: number;
}

function seeder(db: pg.PoolClient, you: string) {
  return {
    async promise(text: string, rows: Row[], deletedAt: string | null = null): Promise<string> {
      const id = randomUUID();
      await db.query(
        `insert into bubbles (id, kind, text, details, counts_as, day, first_day, promised_counts_as, deleted_at)
         values ($1, 'promise', $2, 'Bring water', 'meet_up', '2026-12-20', '2026-12-20', 'meet_up', $3)`,
        [id, text, deletedAt],
      );
      for (const { friend, state = "open", stars = null } of rows) {
        await db.query(
          "insert into bubble_members (bubble_id, user_id, friend_id, state, done_on, stars_earned) values ($1, $2, $3, $4, $5, $6)",
          [id, you, friend, state, state === "done" ? "2026-12-20" : null, stars],
        );
        if (stars !== null) await this.stars(id, friend, stars);
      }
      return id;
    },
    stars: (bubbleId: string | null, friend: string | null, amount: number) =>
      db.query(
        `insert into star_events (user_id, bubble_id, friend_id, reason, worth, amount, kind, source, day)
         values ($1, $2, $3, 'kind', $4, $4, 'meet_up', 'bubble', '2026-12-20')`,
        [you, bubbleId, friend, amount],
      ),
    // A promise's own reminder: a ping sent the day before, and one still to come.
    async reminder(promiseId: string, what: string, off = false): Promise<void> {
      const id = randomUUID();
      await db.query(
        `insert into reminders (id, user_id, what, promise_id, switched_off_at, switched_by_hand, day, action_id)
         values ($1, $2, $3, $4, $5, $6, '2026-12-19', gen_random_uuid())`,
        [id, you, what, promiseId, off ? "2026-12-18" : null, off],
      );
      await db.query(
        "insert into reminder_pings (reminder_id, day, time, sent_at) values ($1, '2026-12-19', '09:00', '2026-12-19'), ($1, '2026-12-20', '09:00', null)",
        [id],
      );
    },
  };
}

async function account(db: pg.PoolClient, fromWiped = 0): Promise<{ you: string; sam: string }> {
  const [you, sam] = [randomUUID(), randomUUID()];
  await db.query("insert into users (id, time_zone, stars_from_wiped) values ($1, 'Europe/Paris', $2)", [you, fromWiped]);
  await db.query("insert into friends (id, user_id, name) values ($1, $2, 'Sam')", [sam, you]);
  return { you, sam };
}

const read = async (db: pg.PoolClient, sql: string): Promise<unknown[]> => (await db.query<Record<string, unknown>>(sql)).rows;

describe("promises need a friend", () => {
  // Break: a promise to yourself left behind, its stars kept in either total, or a friend's promise, row or stars
  // deleted with them.
  it("deletes promises to yourself and their stars, and nothing of a friend's", async () => {
    await beforeTheRule(async (db) => {
      // From wiped rows: 40 for Sam before the ledger, and 10 for a run of yours deleted since.
      const { you, sam } = await account(db, 50);
      const seed = seeder(db, you);
      await db.query("insert into star_events (user_id, reason, worth, amount, source) values ($1, 'kind', 40, 40, 'wiped')", [you]);
      await seed.stars(null, null, 10);
      const run = await seed.promise("Go for a run", [{ friend: null, state: "done", stars: 10 }]);
      const undone = await seed.promise("Read a book", [{ friend: null }]);
      const soup = await seed.promise("Bring soup", [{ friend: sam, state: "done", stars: 80 }]);
      const both = await seed.promise("Paint the fence", [{ friend: null, state: "done", stars: 10 }, { friend: sam, state: "done", stars: 20 }]);
      await db.query("insert into bubble_changes (user_id, bubble_id, kind, action_id, old, new) select $1, id, 'done', gen_random_uuid(), '{}', '{}' from bubbles where id = any($2)", [
        you,
        [run, undone, soup],
      ]);
      const soupBefore = await read(db, `select * from bubble_members where bubble_id = '${soup}'`);

      await db.query(await migration());

      expect(await read(db, `select id from bubbles where id in ('${run}', '${undone}')`)).toEqual([]);
      expect(await read(db, `select * from bubble_members where bubble_id = '${soup}'`)).toEqual(soupBefore);
      expect(await read(db, `select friend_id, stars_earned from bubble_members where bubble_id = '${both}'`)).toEqual([
        { friend_id: sam, stars_earned: 20 },
      ]);
      expect(await read(db, "select bubble_id from bubble_changes")).toEqual([{ bubble_id: soup }]);
      // 40 from before the ledger + 80 for the soup + 20 for the fence with Sam. It was 170 with the three tens.
      expect(await read(db, "select sum(amount)::int as total from star_events")).toEqual([{ total: 140 }]);
      expect(await read(db, "select stars_from_wiped from users")).toEqual([{ stars_from_wiped: 40 }]);
    });
  });

  // Break: a reminder deleted with its promise, one still under the name its promise had before a rename, one you'd
  // finished, deleted or switched off turning up or pinging, or a friend's promise losing its reminder.
  it("keeps the reminder of a promise to yourself as an ordinary one", async () => {
    await beforeTheRule(async (db) => {
      const { you, sam } = await account(db);
      const seed = seeder(db, you);
      await seed.reminder(await seed.promise("Dentist", [{ friend: null }]), "Gym");
      await seed.reminder(await seed.promise("Gym", [{ friend: null }]), "Gym", true);
      await seed.reminder(await seed.promise("Haircut", [{ friend: null, state: "cancelled" }]), "Haircut");
      await seed.reminder(await seed.promise("Taxes", [{ friend: null }], "2026-12-19"), "Taxes");
      const long = "Sort out the garage ".repeat(8).trim();
      await seed.reminder(await seed.promise(long, [{ friend: null }]), "Garage");
      const dinner = await seed.promise("Dinner", [{ friend: sam }]);
      await seed.reminder(dinner, "Dinner", true);

      await db.query(await migration());

      const reminders = await read(
        db,
        `select what, promise_id, day::text, details, switched_off_at is not null as off, done_at is not null as done, deleted_at is not null as deleted,
                (select count(*)::int from reminder_pings p where p.reminder_id = r.id and p.sent_at is null) as to_come
         from reminders r order by what`,
      );
      const ordinary = { promise_id: null, day: "2026-12-20", details: "Bring water", off: false, done: false, deleted: false, to_come: 1 };
      expect(reminders).toEqual([
        { ...ordinary, what: "Dentist" },
        { what: "Dinner", promise_id: dinner, day: "2026-12-19", details: "", off: true, done: false, deleted: false, to_come: 1 },
        { ...ordinary, what: "Gym", to_come: 0 },
        { ...ordinary, what: "Haircut", done: true },
        { ...ordinary, what: "Sort out the garage ".repeat(7).trim() },
        { ...ordinary, what: "Taxes", deleted: true },
      ]);
    });
  });
});
