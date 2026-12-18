import pg from "pg";
import { afterAll, beforeAll, describe, expect, it } from "vitest";
import { testAccounts, type TestAccounts } from "../support/accounts.js";
import { promiseHelpers } from "../support/promises.js";

// POST /v1/devices (specs/012-reminders, plan.md "Routes"): the phone that gets your pings, on the real database.
const pool = new pg.Pool({ connectionString: process.env.DATABASE_URL, max: 2 });
let accounts: TestAccounts;
const { call, signedUp } = promiseHelpers(() => accounts);

beforeAll(async () => {
  accounts = await testAccounts(pool);
});
afterAll(async () => {
  await accounts.app.close();
  await pool.end();
});

const owners = async (token: string) =>
  (await pool.query<{ userId: string; environment: string }>("select user_id as \"userId\", environment from devices where token = $1", [token])).rows;

describe("POST /v1/devices", () => {
  // Plan.md: upserted by token, so a phone signed in to another account since gets only that account's pings, and a
  // phone sending on every open stays one row. iOS hands the token as hex in either case; the table keeps lower case.
  // Break: a plain insert (a second row, or a 500 on the unique token), or the old owner kept.
  it("saves the phone once, for whoever signed in last", async () => {
    const a = await signedUp("America/New_York");
    const b = await signedUp("Europe/Paris");
    const token = "AB".repeat(32);
    const sent = await call(a, "POST", "/v1/devices", { token, environment: "sandbox" });
    await call(a, "POST", "/v1/devices", { token, environment: "sandbox" });
    expect([sent.statusCode, await owners("ab".repeat(32))]).toEqual([204, [{ userId: a.id, environment: "sandbox" }]]);
    await call(b, "POST", "/v1/devices", { token, environment: "production" });
    expect(await owners("ab".repeat(32))).toEqual([{ userId: b.id, environment: "production" }]);
  });

  // Break: anything taken as a token (the table's check answers 500) or an environment APNs doesn't have.
  it("refuses what isn't an APNs token", async () => {
    const a = await signedUp("America/New_York");
    const bad = await call(a, "POST", "/v1/devices", { token: "not a token", environment: "sandbox" });
    const env = await call(a, "POST", "/v1/devices", { token: "cd".repeat(32), environment: "staging" });
    expect([bad.statusCode, env.statusCode]).toEqual([400, 400]);
  });

  // Break: a device saved for a sign-in with no account row yet (the foreign key answers 500).
  it("is 404 before your account is made", async () => {
    const fresh = await accounts.account();
    expect((await call(fresh, "POST", "/v1/devices", { token: "ef".repeat(32), environment: "sandbox" })).statusCode).toBe(404);
  });
});
