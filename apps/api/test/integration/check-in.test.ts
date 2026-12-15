import { randomUUID } from "node:crypto";
import pg from "pg";
import { afterAll, beforeAll, beforeEach, describe, expect, it } from "vitest";
import { testAccounts, type TestAccounts } from "../support/accounts.js";
import { promiseHelpers, type Signed } from "../support/promises.js";

// GET /v1/check-in (nudge-rebuild-spec F7 "Settling a day"; specs/008-stars-streak "The API"), end to end
// on the real database with the clock faked. Every expected answer is the spec's, worked out by hand: Sam and Priya
// start at 3 pips; a Meet up is 80 stars. Days are Paris days: Sat Dec 12 2026 is the promise's day, and it ends at
// 3 AM Sunday (02:00 UTC).
const pool = new pg.Pool({ connectionString: process.env.DATABASE_URL, max: 2 });
let accounts: TestAccounts;
const { call, signedUp, friend, make } = promiseHelpers(() => accounts);
const at = (iso: string) => new Date(iso);
const SAT_10AM = at("2026-12-12T09:00:00Z");
const SUN_10AM = at("2026-12-13T09:00:00Z");

let a: Signed;
let sam: string;
let priya: string;

interface Row {
  bubbleId: string;
  friendId: string | null;
  kind: string;
  required: boolean;
  answers: string[];
}
interface Waiting {
  days: { day: string; closesAt: string; streakAtRisk: boolean; streak: number; rows: Row[] }[];
}
const read = async (who: Signed) => (await call(who, "GET", "/v1/check-in")).json<Waiting>();
const settled = async (userId: string) =>
  (await pool.query<{ day: string; result: string; left_open: unknown }>(
    "select day::text as day, result, left_open from settled_days where user_id = $1 order by day",
    [userId],
  )).rows;
const pipsOf = async (friendId: string) =>
  (await pool.query<{ pips: number }>("select pips from friends where id = $1", [friendId])).rows[0]?.pips;
const stateOf = async (bubbleId: string, friendId: string | null) =>
  (await pool.query<{ state: string; done_on: string | null }>(
    "select state, done_on::text as done_on from bubble_members where bubble_id = $1 and friend_id is not distinct from $2::uuid",
    [bubbleId, friendId],
  )).rows[0];

beforeAll(async () => {
  accounts = await testAccounts(pool);
});

beforeEach(async () => {
  accounts.clock.now = SAT_10AM;
  a = await signedUp("Europe/Paris");
  sam = await friend(a, "Sam");
  priya = await friend(a, "Priya");
  // Joined the Saturday, so settling starts there (the account row is made at the real time).
  await pool.query("update users set created_at = $2 where id = $1", [a.id, SAT_10AM]);
});

afterAll(async () => {
  await accounts.app.close();
  await pool.end();
});

const basketballToday = async (friendIds: string[] = [sam]) =>
  (await make(a, { day: "2026-12-12", friendIds })).json<{ id: string }>().id;

describe("GET /v1/check-in", () => {
  // Break: yesterday's promise not waiting, its two answers wrong, or a day shown with no clock.
  it("shows yesterday's open promise, one row per friend, with Yes and No and 12 hours to answer", async () => {
    const basketball = await basketballToday([sam, priya]);
    accounts.clock.now = SUN_10AM;
    const waiting = await read(a);
    expect(waiting.days).toHaveLength(1);
    expect(waiting.days[0]).toMatchObject({ day: "2026-12-12", closesAt: "2026-12-13T21:00:00.000Z", streakAtRisk: false, streak: 0 });
    expect(waiting.days[0]?.rows).toEqual(
      expect.arrayContaining([
        { bubbleId: basketball, friendId: sam, shortName: "Sam", title: "Basketball", kind: "promise", day: "2026-12-12", required: true, answers: ["yes", "no"] },
        { bubbleId: basketball, friendId: priya, shortName: "Priya", title: "Basketball", kind: "promise", day: "2026-12-12", required: true, answers: ["yes", "no"] },
      ]),
    );
    // The clock started at the first read; a later read keeps it.
    accounts.clock.now = at("2026-12-13T12:00:00Z");
    expect((await read(a)).days[0]?.closesAt).toBe("2026-12-13T21:00:00.000Z");
  });

  // "A day with nothing waiting settles at once" (after 3 AM). Break: an empty day held, or today settled.
  it("settles a day with nothing waiting once it has ended, and never today", async () => {
    accounts.clock.now = at("2026-12-13T01:00:00Z"); // 2 AM Sunday in Paris: still Saturday
    expect((await read(a)).days).toEqual([]);
    expect(await settled(a.id)).toEqual([]);
    accounts.clock.now = SUN_10AM;
    await read(a);
    expect(await settled(a.id)).toEqual([{ day: "2026-12-12", result: "quiet", left_open: [] }]);
  });

  // Tim, 2026-12-15: the check-in says what's at stake. Thursday showed up, Friday broke: Saturday settling as missed
  // would be the second miss in a row and end the 1-day streak. Break: streakAtRisk from the wrong day, or the streak
  // counted with today.
  it("says when a waiting day settling as missed would end the streak", async () => {
    await pool.query("update users set created_at = $2 where id = $1", [a.id, at("2026-12-10T09:00:00Z")]);
    accounts.clock.now = at("2026-12-10T09:00:00Z");
    const thursday = (await make(a, { day: "2026-12-10", friendIds: [sam] })).json<{ id: string }>().id;
    await call(a, "POST", `/v1/bubbles/${thursday}/done`, { actionId: randomUUID() });
    accounts.clock.now = at("2026-12-11T09:00:00Z");
    const friday = (await make(a, { day: "2026-12-11", friendIds: [sam] })).json<{ id: string }>().id;
    await call(a, "POST", `/v1/bubbles/${friday}/call-off`, { actionId: randomUUID(), countsAsBroken: true });
    accounts.clock.now = SAT_10AM;
    await basketballToday();
    accounts.clock.now = SUN_10AM;
    const waiting = await read(a);
    expect(waiting.days.map((d) => [d.day, d.streakAtRisk, d.streak])).toEqual([["2026-12-12", true, 1]]);
  });

  // Break: B reading A's check-in.
  it("never shows someone else's", async () => {
    await basketballToday();
    accounts.clock.now = SUN_10AM;
    const b = await signedUp("Europe/Paris");
    expect((await read(b)).days).toEqual([]);
    expect((await read(a)).days).toHaveLength(1);
  });
});

describe("a check-in nobody answers", () => {
  // "When a day's check-in closes, rows still unanswered settle as they stand: a promise is broken … and any day
  // with a row left unanswered isn't cleared." Break: a closed day left waiting, or counted as cleared.
  it("settles as it stands 12 hours after it was first shown", async () => {
    const basketball = await basketballToday();
    accounts.clock.now = SUN_10AM;
    await read(a);
    accounts.clock.now = at("2026-12-13T20:59:00Z");
    expect((await read(a)).days).toHaveLength(1);
    accounts.clock.now = at("2026-12-13T21:00:00Z");
    expect((await read(a)).days).toEqual([]);
    expect(await stateOf(basketball, sam)).toMatchObject({ state: "missed" });
    expect(await settled(a.id)).toEqual([
      { day: "2026-12-12", result: "missed", left_open: [{ title: "Basketball", how: "unanswered" }] },
    ]);
    expect(await pipsOf(sam)).toBe(2);
  });
});
