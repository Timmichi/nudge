import { randomUUID } from "node:crypto";
import pg from "pg";
import { afterAll, beforeAll, beforeEach, describe, expect, it } from "vitest";
import { testAccounts, type TestAccounts } from "../support/accounts.js";
import { promiseHelpers, type Signed } from "../support/promises.js";

// GET /v1/stars, GET /v1/streak and POST /v1/streak/seen (specs/008-stars-streak "The API"), end to end on the real
// database with the clock faked. Every expected answer is the spec's, worked out by hand: a Meet up is 40 stars; Paris
// days, each ending at 3 AM. Sam is every 2 weeks, caught up with on Thu, Dec 10, so he's due Thu, Dec 24.
const pool = new pg.Pool({ connectionString: process.env.DATABASE_URL, max: 2 });
let accounts: TestAccounts;
const { call, signedUp, friend, make } = promiseHelpers(() => accounts);
const at = (iso: string) => new Date(iso);
const promise = async (who: Signed, day: string, friendIds: string[]) =>
  (await make(who, { day, friendIds })).json<{ id: string }>().id;
const todayOf = async (who: Signed) =>
  (await call(who, "GET", "/v1/today")).json<{ streak: { days: number; wentUp: unknown } }>().streak;

let a: Signed;
let sam: string;

beforeAll(async () => {
  accounts = await testAccounts(pool);
});

beforeEach(async () => {
  accounts.clock.now = at("2026-12-10T09:00:00Z"); // Thursday 10 AM in Paris
  a = await signedUp("Europe/Paris");
  sam = await friend(a, "Sam");
  // The database stamps the friend with its own clock, not the test's.
  await pool.query("update friends set created_at = $2 where id = $1", [sam, accounts.clock.now]);
  await call(a, "POST", `/v1/bubbles/${await promise(a, "2026-12-10", [sam])}/done`, { actionId: randomUUID() });
});

afterAll(async () => {
  await accounts.app.close();
  await pool.end();
});

describe("GET /v1/stars", () => {
  // "At most 400 a week, Monday 3 AM to Monday 3 AM"; the values are the spec's (Text 10 to Meet up 40, yourself 10).
  // The total has Sam's 100 too, your first
  // friend. Break: last week's stars in this week's, the 100 counted in the week, or a value that isn't the spec's.
  it("gives this week's stars against 400, all of them, and what each kind earns", async () => {
    const values = { text: 10, call: 20, think_of_them: 10, play: 20, give: 40, help: 40, meet_up: 40, pray_for_them: 10 };
    expect((await call(a, "GET", "/v1/stars")).json()).toEqual({ total: 140, week: 40, weekLimit: 400, values, yourself: 10 });
    accounts.clock.now = at("2026-12-14T09:00:00Z"); // the next Monday
    expect((await call(a, "GET", "/v1/stars")).json()).toMatchObject({ total: 140, week: 0 });
  });
});

describe("GET /v1/streak", () => {
  // Dec 10 to 24 is 15 days. Break: a day missing or in the wrong month, who was late left out, or best falling with the
  // flame.
  it("gives the streak, best, next milestone, and each day of the month with who was late", async () => {
    accounts.clock.now = at("2026-12-28T09:00:00Z");
    const sheet = (await call(a, "GET", "/v1/streak")).json<{ month: { day: string }[] }>();
    expect(sheet).toMatchObject({ days: 0, best: 15, daysShowedUp: 15, nextMilestone: 3 });
    expect(sheet.month).toHaveLength(19);
    expect(sheet.month.slice(-5, -1)).toEqual([
      { day: "2026-12-24", change: "grew", late: [], outBy: null, result: "showed_up", leftOpen: [] },
      { day: "2026-12-25", change: "paused", late: [{ friendId: sam, daysLate: 1 }], outBy: null, result: "quiet", leftOpen: [] },
      { day: "2026-12-26", change: "paused", late: [{ friendId: sam, daysLate: 2 }], outBy: null, result: "quiet", leftOpen: [] },
      { day: "2026-12-27", change: "out", late: [{ friendId: sam, daysLate: 3 }], outBy: { friendId: sam, why: "far_away" }, result: "missed", leftOpen: [] },
    ]);
    expect((await call(a, "GET", "/v1/streak?month=2026-11")).json()).toMatchObject({ best: 15, month: [] });
    expect((await call(a, "GET", "/v1/streak?month=2026-13")).statusCode).toBe(400);
  });
});

describe("POST /v1/streak/seen", () => {
  // The app sends no lostOn: it leaves an empty one out. Break: the moment shown again after the app has shown it, or
  // never again.
  it("ends the went-up moment until the number goes up again", async () => {
    expect((await todayOf(a)).wentUp).toEqual({ from: 0, to: 1, milestone: null });
    expect((await call(a, "POST", "/v1/streak/seen", { days: 1 })).statusCode).toBe(204);
    expect((await todayOf(a)).wentUp).toBeNull();
    accounts.clock.now = at("2026-12-12T09:00:00Z");
    expect((await todayOf(a)).wentUp).toEqual({ from: 1, to: 3, milestone: 3 });
  });

  // Break: B's acknowledgement changing A's, or B reading A's sheet.
  it("touches only your own", async () => {
    const b = await signedUp("Europe/Paris");
    expect((await call(b, "POST", "/v1/streak/seen", { days: 5, lostOn: null })).statusCode).toBe(204);
    expect((await todayOf(a)).wentUp).toEqual({ from: 0, to: 1, milestone: null });
    expect((await call(b, "GET", "/v1/streak")).json()).toMatchObject({ days: 0, month: [] });
    expect((await call(b, "GET", "/v1/stars")).json()).toMatchObject({ total: 0, week: 0 });
  });
});
