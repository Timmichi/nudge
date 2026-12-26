import { randomUUID } from "node:crypto";
import pg from "pg";
import { afterAll, beforeAll, beforeEach, describe, expect, it } from "vitest";
import { testAccounts, type TestAccounts } from "../support/accounts.js";
import { dueBubble } from "../support/due-friend.js";
import { promiseHelpers, type Signed } from "../support/promises.js";

// GET /v1/check-in's questions (specs/008-stars-streak "The check-in"): a promise you didn't tick off, and a friend
// whose due day passed. Leo was last caught up on Wed, Dec 23 with a 7-day rhythm: due Wed, Dec 30, late on Thursday.
const pool = new pg.Pool({ connectionString: process.env.DATABASE_URL, max: 2 });
let accounts: TestAccounts;
const { call, signedUp, friend, make } = promiseHelpers(() => accounts);
let a: Signed;
let leo: string;

interface Asked {
  bubbleId: string;
  kind: string;
  day: string;
  shortName: string;
  answers: string[];
  answer: string | null;
}
// A moment on the clock in Los Angeles, UTC-8 in December.
const at = (day: string, time = "10:00") => {
  accounts.clock.now = new Date(`${day}T${time}:00-08:00`);
};
const asked = async (who = a) => (await call(who, "GET", "/v1/check-in")).json<{ questions: Asked[] }>().questions;
const lines = async () => (await asked()).map((q) => `${q.shortName} ${q.kind} ${q.day}`);
const promise = async (day: string, friendIds = [leo]) => (await make(a, { friendIds, day })).json<{ id: string }>().id;

beforeAll(async () => {
  accounts = await testAccounts(pool);
});

beforeEach(async () => {
  at("2026-12-28");
  a = await signedUp("America/Los_Angeles");
  leo = await friend(a, "Leo");
});

afterAll(async () => {
  accounts.clock.now = null;
  await accounts.app.close();
  await pool.end();
});

describe("what the check-in asks", () => {
  // Break: a due day asked about on the day itself, before 3 AM, or offered Cancelled and Let it go.
  it("asks about a due day once it has passed, at 3 AM your time", async () => {
    const bubbleId = await dueBubble(pool, a.id, leo, "2026-12-23", "2026-12-30");
    at("2026-12-31", "02:59");
    expect(await asked()).toEqual([]);
    at("2026-12-31", "03:00");
    expect(await asked()).toMatchObject([
      { bubbleId, kind: "due_day", day: "2026-12-30", shortName: "Leo", answers: ["yes", "not_yet"], answer: null },
    ]);
  });

  // Break: the same in a time zone ahead of UTC, where the day ends while it's still the day before in UTC.
  it("asks at 3 AM in Sydney too", async () => {
    a = await signedUp("Australia/Sydney");
    leo = await friend(a, "Leo");
    await dueBubble(pool, a.id, leo, "2026-12-23", "2026-12-30");
    accounts.clock.now = new Date("2026-12-31T02:59:00+11:00");
    expect(await asked()).toEqual([]);
    accounts.clock.now = new Date("2026-12-31T03:00:00+11:00");
    expect(await lines()).toEqual(["Leo due_day 2026-12-30"]);
  });

  // Break: a missed promise never asked about, or asked without its four answers.
  it("asks about a promise you didn't tick off, with all four answers", async () => {
    const bubbleId = await promise("2026-12-29");
    at("2026-12-30");
    expect(await asked()).toMatchObject([
      { bubbleId, kind: "promise", day: "2026-12-29", answers: ["yes", "not_yet", "cancelled", "let_go"], answer: null },
    ]);
  });

  // Break: one missed day asked about twice, once for the promise and once for the due day it was on.
  it("asks once about a promise on the due day", async () => {
    await dueBubble(pool, a.id, leo, "2026-12-23", "2026-12-30");
    await promise("2026-12-30");
    at("2026-12-31");
    expect(await lines()).toEqual(["Leo promise 2026-12-30"]);
  });

  // Break: asking only about the friend whose name comes first on a promise with two.
  it("asks for each friend on a promise", async () => {
    await promise("2026-12-29", [leo, await friend(a, "Mia")]);
    at("2026-12-30");
    expect((await lines()).sort()).toEqual(["Leo promise 2026-12-29", "Mia promise 2026-12-29"]);
  });

  // Break: a question that stays after its 6 days, or goes a day early.
  it("stops asking after 6 days", async () => {
    await dueBubble(pool, a.id, leo, "2026-12-23", "2026-12-30");
    at("2027-01-05");
    expect(await lines()).toEqual(["Leo due_day 2026-12-30"]);
    at("2027-01-06");
    expect(await asked()).toEqual([]);
  });

  // Break: asking about a due day a later call already ended.
  it("doesn't ask once you've caught up", async () => {
    await dueBubble(pool, a.id, leo, "2026-12-23", "2026-12-30");
    at("2026-12-31");
    await call(a, "POST", `/v1/friends/${leo}/caught-up`, { id: randomUUID(), countsAs: "call" });
    expect(await asked()).toEqual([]);
  });

  // Break: a query that isn't limited to your own account.
  it("never shows someone else's", async () => {
    await dueBubble(pool, a.id, leo, "2026-12-23", "2026-12-30");
    at("2026-12-31");
    const b = await signedUp("America/Los_Angeles");
    expect(await asked(b)).toEqual([]);
    expect(await asked()).toHaveLength(1);
  });
});
