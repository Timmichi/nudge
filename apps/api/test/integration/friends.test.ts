import pg from "pg";
import { afterAll, beforeAll, describe, expect, it } from "vitest";
import { testAccounts, type TestAccounts } from "../support/accounts.js";

// Adding and reading friends, end to end against the real database. Expected answers come from specs/003-friends
// ("The tables", "The API") and nudge-rebuild-spec F2: only a name is needed, a new friend starts at 3 pips with a
// "new friend" row in their pips history, and someone else's friend id is 404.
const pool = new pg.Pool({ connectionString: process.env.DATABASE_URL, max: 2 });
let accounts: TestAccounts;

beforeAll(async () => {
  accounts = await testAccounts(pool);
});

afterAll(async () => {
  await accounts.app.close();
  await pool.end();
});

// A signed-in account that has made its account row, as the app does on opening.
async function signedUp(): Promise<{ id: string; authorization: string }> {
  const account = await accounts.account();
  const headers = { authorization: account.authorization };
  await accounts.app.inject({ method: "PUT", url: "/v1/me", headers, payload: { timeZone: "Europe/Paris" } });
  return account;
}
const add = (authorization: string, payload: object) =>
  accounts.app.inject({ method: "POST", url: "/v1/friends", headers: { authorization }, payload });
const get = (authorization: string, id: string) =>
  accounts.app.inject({ method: "GET", url: `/v1/friends/${id}`, headers: { authorization } });

describe("adding a friend", () => {
  it("needs only a name, starts at 3 pips with rhythm None, and reads back the same", async () => {
    const a = await signedUp();
    const res = await add(a.authorization, { name: "Sam" });
    expect(res.statusCode).toBe(201);
    const sam = res.json<{ id: string }>();
    expect(sam).toEqual({
      id: sam.id,
      name: "Sam",
      rhythmDays: null,
      birthday: null,
      pips: 3,
      lastCaughtUpOn: null,
      onBreak: null,
      status: "No rhythm",
    });
    expect((await get(a.authorization, sam.id)).json()).toEqual(sam);
  });

  it("keeps a rhythm and a birthday with no year", async () => {
    const a = await signedUp();
    const res = await add(a.authorization, { name: "  Priya ", rhythmDays: 14, birthday: { month: 2, day: 29 } });
    expect(res.statusCode).toBe(201);
    const priya = res.json<{ id: string }>();
    expect(priya).toMatchObject({ name: "Priya", rhythmDays: 14, birthday: { month: 2, day: 29, year: null } });
    expect((await get(a.authorization, priya.id)).json()).toEqual(priya);
  });

  it("starts the friend's pips history with one 'new friend' row", async () => {
    const a = await signedUp();
    const { id } = (await add(a.authorization, { name: "Noah", rhythmDays: 7 })).json<{ id: string }>();
    const history = await pool.query("select from_pips, to_pips, reason from pip_changes where friend_id = $1", [id]);
    expect(history.rows).toEqual([{ from_pips: null, to_pips: 3, reason: "new_friend" }]);
  });

  it.each([
    ["a blank name", { name: "   " }, "bad_request"],
    ["a 61-character name", { name: "a".repeat(61) }, "bad_request"],
    ["a rhythm sent as null (left out means None)", { name: "Sam", rhythmDays: null }, "bad_request"],
    ["a rhythm of 0 days", { name: "Sam", rhythmDays: 0 }, "bad_request"],
    ["a rhythm over a year", { name: "Sam", rhythmDays: 366 }, "bad_request"],
    ["half a day", { name: "Sam", rhythmDays: 1.5 }, "bad_request"],
    ["February 30", { name: "Sam", birthday: { month: 2, day: 30 } }, "bad_birthday"],
    ["Feb 29 in 2023", { name: "Sam", birthday: { month: 2, day: 29, year: 2023 } }, "bad_birthday"],
    ["a year to come", { name: "Sam", birthday: { month: 1, day: 1, year: 9000 } }, "bad_birthday"],
  ])("refuses %s, and adds nothing", async (_case, payload, error) => {
    const a = await signedUp();
    const res = await add(a.authorization, payload);
    expect(res.statusCode).toBe(400);
    expect(res.json()).toEqual({ error });
    const rows = await pool.query("select count(*)::int as n from friends where user_id = $1", [a.id]);
    expect(rows.rows).toEqual([{ n: 0 }]);
  });

  it("is 404 before the account exists, and makes nothing", async () => {
    const a = await accounts.account();
    const res = await add(a.authorization, { name: "Sam" });
    expect(res.statusCode).toBe(404);
    const rows = await pool.query("select count(*)::int as n from friends where user_id = $1", [a.id]);
    expect(rows.rows).toEqual([{ n: 0 }]);
  });

  it("answers 401 without a sign-in", async () => {
    const res = await accounts.app.inject({ method: "POST", url: "/v1/friends", payload: { name: "Sam" } });
    expect(res.statusCode).toBe(401);
  });
});

describe("reading a friend", () => {
  // Break: a query that looks a friend up by id alone would show account A's friend to account B.
  it("is 404 for account B asking for account A's friend", async () => {
    const a = await signedUp();
    const b = await signedUp();
    const { id } = (await add(a.authorization, { name: "Sam", rhythmDays: 14 })).json<{ id: string }>();
    const res = await get(b.authorization, id);
    expect(res.statusCode).toBe(404);
    expect(res.json()).toEqual({ error: "not_found" });
  });

  it("is 404 for an id that isn't a friend id at all", async () => {
    const a = await signedUp();
    expect((await get(a.authorization, "not-a-uuid")).statusCode).toBe(404);
    expect((await get(a.authorization, "00000000-0000-4000-8000-000000000000")).statusCode).toBe(404);
  });
});
