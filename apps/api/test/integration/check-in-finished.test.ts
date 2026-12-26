import { randomUUID } from "node:crypto";
import pg from "pg";
import { afterAll, beforeAll, expect, it } from "vitest";
import { testAccounts, type TestAccounts } from "../support/accounts.js";
import { promiseHelpers } from "../support/promises.js";

// The finishing moment ("Monday cleared · 42") is gone with cleared days (specs/008-stars-streak). App builds from before
// still ask for it and say when they showed it.
const pool = new pg.Pool({ connectionString: process.env.DATABASE_URL, max: 2 });
let accounts: TestAccounts;
const { call, signedUp, friend, make } = promiseHelpers(() => accounts);

beforeAll(async () => {
  accounts = await testAccounts(pool);
});

afterAll(async () => {
  await accounts.app.close();
  await pool.end();
});

// Break: an older app build told a day was cleared, or its "I showed it" failing.
it("tells an older app build there is nothing to show, and still takes its answer", async () => {
  accounts.clock.now = new Date("2026-12-12T09:00:00Z");
  const a = await signedUp("Europe/Paris");
  const sam = await friend(a, "Sam");
  const day = "2026-12-12";
  const bubbleId = (await make(a, { day, friendIds: [sam] })).json<{ id: string }>().id;
  accounts.clock.now = new Date("2026-12-13T09:00:00Z");
  await call(a, "POST", "/v1/check-in/answers", { bubbleId, friendId: sam, day, answer: "yes", actionId: randomUUID() });
  accounts.clock.now = new Date("2026-12-13T09:00:11Z");
  expect((await call(a, "GET", "/v1/today")).json()).toMatchObject({ finished: null });
  expect((await call(a, "POST", "/v1/check-in/finished/seen", { day })).statusCode).toBe(204);
});
