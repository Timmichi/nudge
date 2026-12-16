import pg from "pg";
import { afterAll, beforeAll, describe, expect, it } from "vitest";
import { createUserStore } from "../../src/modules/me/users.js";
import { testAccounts, type TestAccounts } from "../support/accounts.js";

// Your account, end to end against the real database. Expected answers come from specs/002-sign-in-account
// (plan "API"): PUT makes it or updates the time zone; GET is 404 until then; a bad time zone is a 400.
const pool = new pg.Pool({ connectionString: process.env.DATABASE_URL, max: 2 });
let accounts: TestAccounts;

beforeAll(async () => {
  accounts = await testAccounts(pool);
});

afterAll(async () => {
  await accounts.app.close();
  await pool.end();
});

const get = (authorization: string) =>
  accounts.app.inject({ method: "GET", url: "/v1/me", headers: { authorization } });
const put = (authorization: string, timeZone: string) =>
  accounts.app.inject({ method: "PUT", url: "/v1/me", headers: { authorization }, payload: { timeZone } });

describe("your account", () => {
  it("is 404 before the first PUT, then made by it with your time zone", async () => {
    const a = await accounts.account();
    expect((await get(a.authorization)).statusCode).toBe(404);

    const made = await put(a.authorization, "America/Los_Angeles");
    expect(made.statusCode).toBe(200);
    expect(made.json()).toEqual({ id: a.id, timeZone: "America/Los_Angeles", agentConsent: false });

    const read = await get(a.authorization);
    expect(read.statusCode).toBe(200);
    expect(read.json()).toEqual({ id: a.id, timeZone: "America/Los_Angeles", agentConsent: false });
  });

  it("follows the phone to a new time zone", async () => {
    const a = await accounts.account();
    await put(a.authorization, "America/Los_Angeles");
    expect((await put(a.authorization, "Europe/Paris")).statusCode).toBe(200);
    expect((await get(a.authorization)).json()).toEqual({ id: a.id, timeZone: "Europe/Paris", agentConsent: false });
  });

  it("refuses a time zone that doesn't exist, and keeps the one it had", async () => {
    const a = await accounts.account();
    await put(a.authorization, "Asia/Tokyo");
    const bad = await put(a.authorization, "Mars/Olympus_Mons");
    expect(bad.statusCode).toBe(400);
    expect(bad.json()).toEqual({ error: "bad_time_zone" });
    expect((await get(a.authorization)).json()).toEqual({ id: a.id, timeZone: "Asia/Tokyo", agentConsent: false });
  });

  it("never lets account B change account A", async () => {
    const a = await accounts.account();
    const b = await accounts.account();
    await put(a.authorization, "America/Los_Angeles");
    await put(b.authorization, "Europe/Paris");
    expect((await get(a.authorization)).json()).toEqual({ id: a.id, timeZone: "America/Los_Angeles", agentConsent: false });
    expect((await get(b.authorization)).json()).toEqual({ id: b.id, timeZone: "Europe/Paris", agentConsent: false });
  });

  it("answers 401 to PUT without a sign-in, and makes nothing", async () => {
    const before = await pool.query("select count(*)::int as n from users");
    const res = await accounts.app.inject({ method: "PUT", url: "/v1/me", payload: { timeZone: "Europe/Paris" } });
    expect(res.statusCode).toBe(401);
    expect((await pool.query("select count(*)::int as n from users")).rows).toEqual(before.rows);
  });

  it("answers 400 bad_request to a body that isn't JSON", async () => {
    const a = await accounts.account();
    const res = await accounts.app.inject({
      method: "PUT",
      url: "/v1/me",
      headers: { authorization: a.authorization, "content-type": "application/json" },
      payload: '{"timeZone":',
    });
    expect(res.statusCode).toBe(400);
    expect(res.json()).toEqual({ error: "bad_request" });
  });

  it.each([
    ["no body", undefined],
    ["no timeZone", {}],
    ["a timeZone that isn't text", { timeZone: 5 }],
    ["a timeZone over 64 characters", { timeZone: "A".repeat(65) }],
  ])("answers 400 bad_request to %s, and keeps the account as it was", async (_name, payload) => {
    const a = await accounts.account();
    await put(a.authorization, "Asia/Tokyo");
    const res = await accounts.app.inject({
      method: "PUT",
      url: "/v1/me",
      headers: { authorization: a.authorization },
      ...(payload === undefined ? {} : { payload }),
    });
    expect(res.statusCode).toBe(400);
    expect(res.json()).toEqual({ error: "bad_request" });
    expect((await get(a.authorization)).json()).toEqual({ id: a.id, timeZone: "Asia/Tokyo", agentConsent: false });
  });
});

// specs/006-nudges "The rules": days_ahead is read only outside production; production always uses 0.
describe("pretend days", () => {
  // Break: production's store reading days_ahead, so a value left in its database would move someone's days.
  it("are read on staging and never in production", async () => {
    const a = await accounts.account();
    await put(a.authorization, "Europe/Paris");
    await pool.query("update users set days_ahead = 3 where id = $1", [a.id]);
    expect((await createUserStore(pool, { pretendDays: true }).find(a.id))?.daysAhead).toBe(3);
    expect((await createUserStore(pool).find(a.id))?.daysAhead).toBe(0);
  });
});
