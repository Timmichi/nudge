import { randomUUID } from "node:crypto";
import pg from "pg";
import { afterAll, beforeAll, beforeEach, describe, expect, it } from "vitest";
import { checkInStore } from "../../src/modules/checkin/store.js";
import { testAccounts, type TestAccounts } from "../support/accounts.js";
import { promiseHelpers, type Signed } from "../support/promises.js";

// POST /v1/bubbles/:id/let-go (specs/008-stars-streak "Being late" and "The streak"). Expected from the spec: dinner
// with Priya promised for Sat, Dec 26 and never ticked off; letting it go on Sunday puts the flame out that day, and it
// starts again at 1 the next day nobody is late.
const pool = new pg.Pool({ connectionString: process.env.DATABASE_URL, max: 2 });
let accounts: TestAccounts;
const { call, signedUp, make } = promiseHelpers(() => accounts);
let a: Signed;
let priya: string;
let dinner: string;

const at = (day: string) => {
  accounts.clock.now = new Date(`${day}T09:00:00Z`);
};
const letGo = (who: Signed, id: string, actionId: string = randomUUID()) => call(who, "POST", `/v1/bubbles/${id}/let-go`, { actionId });
const flame = async (day: string) => {
  await checkInStore(pool).settleDue({ id: a.id, timeZone: "Europe/Paris", daysAhead: 0 }, new Date(`${day}T09:00:00Z`));
  const rows = await pool.query<{ row: string }>(
    "select concat_ws(' ', day::text, change, count, why) as row from streak_days where user_id = $1 and day >= '2026-12-26' order by day",
    [a.id],
  );
  return rows.rows.map((r) => r.row);
};

beforeAll(async () => {
  accounts = await testAccounts(pool);
});

beforeEach(async () => {
  at("2026-12-24");
  a = await signedUp("Europe/Paris");
  priya = (await call(a, "POST", "/v1/friends", { firstName: "Priya", rhythmDays: 30 })).json<{ id: string }>().id;
  await pool.query("update friends set created_at = '2026-12-24T08:00:00Z' where id = $1", [priya]);
  await call(a, "POST", `/v1/friends/${priya}/caught-up`, { id: randomUUID(), countsAs: "call" });
  dinner = (await make(a, { friendIds: [priya], day: "2026-12-26", text: "Dinner" })).json<{ id: string }>().id;
});

afterAll(async () => {
  accounts.clock.now = null;
  await accounts.app.close();
  await pool.end();
});

describe("letting go of a missed promise", () => {
  // Break: letting go costing nothing, or the flame waiting for the third day.
  it("ends it as a miss and puts the flame out that day", async () => {
    at("2026-12-27");
    expect(await flame("2026-12-27")).toEqual(["2026-12-26 grew 3", "2026-12-27 paused 3"]);
    const res = await letGo(a, dinner);
    expect(res.statusCode).toBe(200);
    expect(res.json()).toMatchObject({ bubble: { id: dinner, state: "missed" } });
    expect(await flame("2026-12-28")).toEqual(["2026-12-26 grew 3", "2026-12-27 out 0 let_go", "2026-12-28 grew 1"]);
    const misses = await pool.query("select day::text, reason, ended_on::text, ended_by from misses where user_id = $1", [a.id]);
    expect(misses.rows).toEqual([{ day: "2026-12-26", reason: "promise", ended_on: "2026-12-27", ended_by: "let_go" }]);
  });

  // Break: Undo leaving the flame out.
  it("Undo opens it again and lights the flame again", async () => {
    at("2026-12-27");
    const { changeId } = (await letGo(a, dinner)).json<{ changeId: string }>();
    expect(await flame("2026-12-27")).toContain("2026-12-27 out 0 let_go");
    expect((await call(a, "POST", `/v1/bubbles/${dinner}/undo`, { changeId })).json()).toMatchObject({ state: "open" });
    expect(await flame("2026-12-27")).toEqual(["2026-12-26 grew 3", "2026-12-27 paused 3"]);
  });

  // Break: a resend counted as a second let go, or refused.
  it("a resend answers the same", async () => {
    at("2026-12-27");
    const actionId = randomUUID();
    const first = (await letGo(a, dinner, actionId)).json<{ changeId: string }>();
    expect((await letGo(a, dinner, actionId)).json()).toMatchObject({ changeId: first.changeId });
    expect((await letGo(a, dinner)).json()).toEqual({ error: "not_open" });
  });

  // Break: Let it go taking the place of Call it off, which is free before the day.
  it("is refused until its day has passed", async () => {
    at("2026-12-26");
    const res = await letGo(a, dinner);
    expect([res.statusCode, res.json()]).toEqual([409, { error: "not_missed" }]);
  });

  // Break: rewriting days that are final. The miss is over 6 days old and she's been caught up with since.
  it("is refused once the miss is over", async () => {
    at("2026-12-28");
    await call(a, "POST", `/v1/friends/${priya}/caught-up`, { id: randomUUID(), countsAs: "call" });
    at("2027-01-02");
    expect((await letGo(a, dinner)).json()).toEqual({ error: "not_open" });
  });

  // Break: a No for one friend on a promise with two read as an answer for both.
  it("a No for one friend leaves the other to be let go", async () => {
    const mia = (await call(a, "POST", "/v1/friends", { firstName: "Mia", rhythmDays: 30 })).json<{ id: string }>().id;
    const movie = (await make(a, { friendIds: [priya, mia], day: "2026-12-26", text: "Movie" })).json<{ id: string }>().id;
    at("2026-12-26");
    await call(a, "POST", `/v1/bubbles/${dinner}/done`, { actionId: randomUUID(), countsAs: "eat_or_drink" });
    at("2026-12-27");
    const no = { bubbleId: movie, friendId: priya, answer: "no" };
    expect((await call(a, "POST", "/v1/check-in/answers", { actionId: randomUUID(), day: "2026-12-26", ...no })).statusCode).toBe(200);
    expect((await letGo(a, movie)).statusCode).toBe(200);
    const members = await pool.query("select state from bubble_members where bubble_id = $1", [movie]);
    expect(members.rows).toEqual([{ state: "missed" }, { state: "missed" }]);
    expect((await letGo(a, movie)).json()).toEqual({ error: "not_open" });
  });

  // Break: calling it off on its own day read as an unanswered promise, so she'd be late for good.
  it("calling it off on its day counts as letting it go", async () => {
    at("2026-12-26");
    await call(a, "POST", `/v1/bubbles/${dinner}/call-off`, { actionId: randomUUID(), countsAsBroken: true });
    expect(await flame("2026-12-27")).toEqual(["2026-12-26 out 0 let_go", "2026-12-27 grew 1"]);
  });
});

// Break: a query that finds a promise by its id alone.
it("someone else's promise is 404, and still yours to answer", async () => {
  at("2026-12-27");
  const b = await signedUp("Europe/Paris");
  expect((await letGo(b, dinner)).statusCode).toBe(404);
  expect((await letGo(a, dinner)).statusCode).toBe(200);
});
