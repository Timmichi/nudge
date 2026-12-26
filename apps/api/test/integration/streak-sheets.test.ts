import { randomUUID } from "node:crypto";
import pg from "pg";
import { afterAll, beforeAll, beforeEach, describe, expect, it } from "vitest";
import { testAccounts, type TestAccounts } from "../support/accounts.js";
import { promiseHelpers, type Signed } from "../support/promises.js";

// GET /v1/stars, GET /v1/streak and POST /v1/streak/seen (specs/008-stars-streak "The API"), end to end on the real
// database with the clock faked. Every expected answer is the spec's, worked out by hand: a Meet up is 40 stars; Paris
// days, each ending at 3 AM. Thursday Dec 10 showed up, then Friday and Saturday each broke a promise.
const pool = new pg.Pool({ connectionString: process.env.DATABASE_URL, max: 2 });
let accounts: TestAccounts;
const { call, signedUp, friend, make } = promiseHelpers(() => accounts);
const at = (iso: string) => new Date(iso);
const promise = async (who: Signed, day: string, friendIds: string[]) =>
  (await make(who, { day, friendIds })).json<{ id: string }>().id;
const breakOn = async (who: Signed, day: string, friendIds: string[]) =>
  call(who, "POST", `/v1/bubbles/${await promise(who, day, friendIds)}/call-off`, { actionId: randomUUID(), countsAsBroken: true });
const todayOf = async (who: Signed) =>
  (await call(who, "GET", "/v1/today")).json<{ streak: { days: number; wentUp: unknown; lost: unknown } }>().streak;

let a: Signed;
let sam: string;

beforeAll(async () => {
  accounts = await testAccounts(pool);
});

beforeEach(async () => {
  accounts.clock.now = at("2026-12-10T09:00:00Z"); // Thursday 10 AM in Paris
  a = await signedUp("Europe/Paris");
  sam = await friend(a, "Sam");
  await pool.query("update users set created_at = $2 where id = $1", [a.id, accounts.clock.now]);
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
    const values = { text: 10, call: 20, think_of_them: 10, play: 20, give: 40, help: 40, meet_up: 40 };
    expect((await call(a, "GET", "/v1/stars")).json()).toEqual({ total: 140, week: 40, weekLimit: 400, values, yourself: 10 });
    accounts.clock.now = at("2026-12-14T09:00:00Z"); // the next Monday
    expect((await call(a, "GET", "/v1/stars")).json()).toMatchObject({ total: 140, week: 0 });
  });
});

describe("GET /v1/streak", () => {
  // The streak sheet: "Tue · missed · 'Bring Noah some soup' wasn't answered". Break: a day missing, what broke not
  // listed, or another month's days shown.
  it("gives the streak, best, days showed up, next milestone, and the month's days with what broke", async () => {
    accounts.clock.now = at("2026-12-11T09:00:00Z");
    await breakOn(a, "2026-12-11", [sam]);
    accounts.clock.now = at("2026-12-12T09:00:00Z"); // Saturday: Friday settles as missed, the streak at risk
    expect((await call(a, "GET", "/v1/streak")).json()).toEqual({
      days: 1,
      best: 1,
      daysShowedUp: 1,
      nextMilestone: 3,
      month: [
        { day: "2026-12-10", result: "showed_up", leftOpen: [] },
        { day: "2026-12-11", result: "missed", leftOpen: [{ title: "Basketball", how: "broken" }] },
      ],
    });
    expect((await call(a, "GET", "/v1/streak?month=2026-11")).json()).toMatchObject({ days: 1, month: [] });
    expect((await call(a, "GET", "/v1/streak?month=2026-13")).statusCode).toBe(400);
  });

  // The sheet's numbers and its month tell one story (Tim, 2026-12-16: "Showed up 2 days" beside one flame). Thursday
  // isn't settled, but it's cleared with something done for Sam, so the streak and days showed up already count it
  // (spec "Before 3 AM"); its flame is in the month too, until an Undo takes it back. Break: today counted in the
  // numbers but missing from the month, or drawn before it counts.
  it("has today in the month as showed up once it counts, as the numbers do", async () => {
    const thursday = { day: "2026-12-10", result: "showed_up", leftOpen: [] };
    expect((await call(a, "GET", "/v1/streak")).json()).toEqual({
      days: 1,
      best: 1,
      daysShowedUp: 1,
      nextMilestone: 3,
      month: [thursday],
    });
    expect((await call(a, "GET", "/v1/streak?month=2026-11")).json()).toMatchObject({ daysShowedUp: 1, month: [] });
    await promise(a, "2026-12-10", [sam]); // something open again: today doesn't count yet
    expect((await call(a, "GET", "/v1/streak")).json()).toMatchObject({ days: 0, daysShowedUp: 0, month: [] });
  });
});

describe("POST /v1/streak/seen", () => {
  // "wentUp and lost once each, then gone after seen" (tasks.md 7). Break: the moment shown again, or the lost sheet
  // cleared by an acknowledgement for another day.
  it("ends the went-up moment, and clears the loss only for its own day", async () => {
    expect((await todayOf(a)).wentUp).toEqual({ from: 0, to: 1, milestone: null });
    expect((await call(a, "POST", "/v1/streak/seen", { days: 1, lostOn: null })).statusCode).toBe(204);
    expect((await todayOf(a)).wentUp).toBeNull();
    accounts.clock.now = at("2026-12-11T09:00:00Z");
    await breakOn(a, "2026-12-11", [sam]);
    accounts.clock.now = at("2026-12-12T09:00:00Z");
    await breakOn(a, "2026-12-12", [sam]);
    accounts.clock.now = at("2026-12-13T09:00:00Z"); // Sunday: Saturday settles, the second miss in a row
    const lost = { on: "2026-12-12", from: 1, best: 1 };
    expect(await todayOf(a)).toMatchObject({ days: 0, lost });
    await call(a, "POST", "/v1/streak/seen", { days: 0, lostOn: "2026-12-11" });
    expect((await todayOf(a)).lost).toEqual(lost);
    await call(a, "POST", "/v1/streak/seen", { days: 0, lostOn: "2026-12-12" });
    expect((await todayOf(a)).lost).toBeNull();
  });

  // Break: B's acknowledgement changing A's, or B reading A's sheet.
  it("touches only your own", async () => {
    const b = await signedUp("Europe/Paris");
    await call(b, "POST", "/v1/streak/seen", { days: 5, lostOn: null });
    expect((await todayOf(a)).wentUp).toEqual({ from: 0, to: 1, milestone: null });
    expect((await call(b, "GET", "/v1/streak")).json()).toMatchObject({ days: 0, month: [] });
    expect((await call(b, "GET", "/v1/stars")).json()).toMatchObject({ total: 0, week: 0 });
  });
});
