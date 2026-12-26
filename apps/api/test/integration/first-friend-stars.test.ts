import { randomUUID } from "node:crypto";
import { readFile } from "node:fs/promises";
import pg from "pg";
import { afterAll, beforeAll, beforeEach, describe, expect, it } from "vitest";
import { testAccounts, type TestAccounts } from "../support/accounts.js";
import { promiseHelpers, type Signed } from "../support/promises.js";

// 100 stars, once per account, for the first friend you add (specs/008-stars-streak, "Stars"): in your total, and in
// no week's 400.
const pool = new pg.Pool({ connectionString: process.env.DATABASE_URL, max: 4 });
let accounts: TestAccounts;
const { call, signedUp, friend } = promiseHelpers(() => accounts);
const starsOf = async (who: Signed) => (await call(who, "GET", "/v1/stars")).json<{ total: number; week: number }>();

let a: Signed;

beforeAll(async () => {
  accounts = await testAccounts(pool);
});

beforeEach(async () => {
  // Thursday 10 December 2026, 10 am in Paris.
  accounts.clock.now = new Date("2026-12-10T09:00:00Z");
  a = await signedUp("Europe/Paris");
});

afterAll(async () => {
  await accounts.app.close();
  await pool.end();
});

describe("your first friend", () => {
  // Break: the 100 missing, paid for every friend, counted in the week, or paid to someone else's account.
  it("gives you 100 stars once, outside the week", async () => {
    const b = await signedUp("Europe/Paris");
    expect(await starsOf(a)).toMatchObject({ total: 0, week: 0 });
    await friend(a, "Leo");
    expect(await starsOf(a)).toMatchObject({ total: 100, week: 0, weekLimit: 400 });
    await friend(a, "Mia");
    expect(await starsOf(a)).toMatchObject({ total: 100, week: 0 });
    expect(await starsOf(b)).toMatchObject({ total: 0, week: 0 });
  });

  // Break: the 100 tied to having no friends, so deleting everyone and adding again pays each time.
  it("never pays again after deleting and adding friends", async () => {
    const leo = await friend(a, "Leo");
    await call(a, "DELETE", `/v1/friends/${leo}`);
    await call(a, "DELETE", `/v1/recently-deleted/friends/${leo}`);
    expect((await call(a, "GET", "/v1/friends")).body).not.toContain(leo);
    await friend(a, "Leo");
    expect(await starsOf(a)).toMatchObject({ total: 100, week: 0 });
  });

  // Break: "do they have it yet?" read before writing, so two friends added at once pay twice or one add fails.
  it("pays once when two friends are added at the same moment", async () => {
    const added = await Promise.all(
      ["Leo", "Mia"].map((firstName) => call(a, "POST", "/v1/friends", { firstName, rhythmDays: 14 })),
    );
    expect(added.map((res) => res.statusCode)).toEqual([201, 201]);
    expect(await starsOf(a)).toMatchObject({ total: 100, week: 0 });
  });
});

describe("the first friend migration (0045)", () => {
  // Break: an account that already has friends left without its 100 (so its next friend pays it), paid once per
  // friend, one whose only friend is in Recently deleted missed, or one with no friends paid.
  it("pays every account that already has a friend once, and changes no earlier star", async () => {
    const migration = await readFile(new URL("../../prisma/migrations/0045_first_friend_stars/migration.sql", import.meta.url), "utf8");
    const client = await pool.connect();
    try {
      await client.query("begin");
      await client.query("create schema first_friend");
      await client.query("set local search_path to first_friend, public");
      for (const table of ["friends", "star_events"]) {
        await client.query(`create table first_friend.${table} (like public.${table} including defaults including constraints)`);
      }
      const [two, deleted, none] = [randomUUID(), randomUUID(), randomUUID()];
      await client.query(
        "insert into friends (user_id, name, deleted_at) values ($1, 'Leo', null), ($1, 'Mia', null), ($2, 'Noah', now())",
        [two, deleted],
      );
      // A meet-up from when it was worth 80.
      await client.query(
        `insert into star_events (user_id, reason, worth, amount, kind, source, day) values
           ($1, 'kind', 80, 80, 'meet_up', 'bubble', '2026-12-10'), ($2, 'kind', 80, 80, 'meet_up', 'bubble', '2026-12-10')`,
        [two, none],
      );
      // CREATE INDEX CONCURRENTLY can't run inside a transaction, and this test needs one to undo itself.
      await client.query(migration.replaceAll("CONCURRENTLY ", ""));
      const rows = await client.query("select user_id, reason, amount, day::text from star_events order by amount, reason, user_id");
      const kept = [two, none].sort().map((user_id) => ({ user_id, reason: "kind", amount: 80, day: "2026-12-10" }));
      const paid = [two, deleted].sort().map((user_id) => ({ user_id, reason: "first_friend", amount: 100, day: null }));
      expect(rows.rows).toEqual([...kept, ...paid]);
    } finally {
      await client.query("rollback");
      client.release();
    }
  });
});
