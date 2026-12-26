import { randomUUID } from "node:crypto";
import pg from "pg";
import { afterAll, beforeAll, beforeEach, describe, expect, it } from "vitest";
import { checkInStore } from "../../src/modules/checkin/store.js";
import { testAccounts, type TestAccounts } from "../support/accounts.js";
import { promiseHelpers, type Signed } from "../support/promises.js";

// Counting the flame from what's saved (specs/008-stars-streak "The streak", "Tables"), through the hourly job's own
// settle. Expected from the spec's worked example: Leo is weekly and due Wed, Dec 30; your flame starts Wed, Dec 23.
const pool = new pg.Pool({ connectionString: process.env.DATABASE_URL, max: 2 });
const store = checkInStore(pool);
let accounts: TestAccounts;
const { call, signedUp } = promiseHelpers(() => accounts);
const [WED, THU, FRI, SAT, SUN] = ["2026-12-30", "2026-12-31", "2027-01-01", "2027-01-02", "2027-01-03"];
let a: Signed;
let leo: string;

// 10 AM in Paris on that day.
const onDay = (day: string) => {
  accounts.clock.now = new Date(`${day}T09:00:00Z`);
};
const settleAt = (iso: string) => store.settleDue({ id: a.id, timeZone: "Europe/Paris", daysAhead: 0 }, new Date(iso));
const settle = (day: string) => settleAt(`${day}T02:00:00Z`);
const caughtUp = (day: string) => call(a, "POST", `/v1/friends/${leo}/caught-up`, { id: randomUUID(), countsAs: "call", day });
const addFriend = async (firstName: string, rhythmDays: number | null) =>
  (await call(a, "POST", "/v1/friends", { firstName, rhythmDays })).json<{ id: string }>().id;
const days = async (from: string) =>
  (await pool.query<{ row: string }>(
    `select concat_ws(' ', day::text, change, count, case friend_id when $2 then 'Leo' end, why) as row
     from streak_days where user_id = $1 and day >= $3 order by day`,
    [a.id, leo, from],
  )).rows.map((r) => r.row);
const misses = async () =>
  (await pool.query<{ row: string }>(
    "select concat_ws(' ', day::text, reason, ended_on::text, ended_by) as row from misses where user_id = $1 order by day",
    [a.id],
  )).rows.map((r) => r.row);

beforeAll(async () => {
  accounts = await testAccounts(pool);
});

beforeEach(async () => {
  onDay("2026-12-23");
  a = await signedUp("Europe/Paris");
  leo = await addFriend("Leo", 7);
  // The database stamps the friend with its own clock, not the test's.
  await pool.query("update friends set created_at = '2026-12-20T09:00:00Z' where id = $1", [leo]);
  await caughtUp("2026-12-23");
});

afterAll(async () => {
  accounts.clock.now = null;
  await accounts.app.close();
  await pool.end();
});

describe("counting the flame", () => {
  // Break: the flame growing while someone is late, or going out a day early.
  it("grows until the due day, waits two days, and goes out on the third", async () => {
    await settle(SUN);
    expect((await days("2026-12-29")).slice(0, 5)).toEqual([
      "2026-12-29 grew 7",
      `${WED} grew 8`,
      `${THU} paused 8`,
      `${FRI} paused 8`,
      `${SAT} out 0 Leo far_away`,
    ]);
    expect(await misses()).toEqual([`${WED} due_day`]);
  });

  // Break: a day settled at midnight, or an hour late.
  it("Thursday is Thursday from 3 AM in your time zone", async () => {
    await settleAt("2026-12-31T01:59:00Z");
    expect(await days(WED)).toEqual([`${WED} grew 8`]);
    await settleAt("2026-12-31T02:00:00Z");
    expect(await days(WED)).toEqual([`${WED} grew 8`, `${THU} paused 8`]);
  });

  // Break: a second count that adds a day, or loses one.
  it("counting again changes nothing", async () => {
    await settle(SAT);
    const once = await pool.query("select * from streak_days where user_id = $1 order by day", [a.id]);
    await settle(SAT);
    expect((await pool.query("select * from streak_days where user_id = $1 order by day", [a.id])).rows).toEqual(once.rows);
  });

  // Break: days from before the last 6 worked out again, so an old number changes under you.
  it("a day older than 6 days never changes", async () => {
    await settle("2026-12-25");
    await pool.query("update streak_days set count = 40 where user_id = $1 and day = '2026-12-25'", [a.id]);
    await settle("2027-01-01");
    expect(await days("2026-12-25")).toEqual(expect.arrayContaining(["2026-12-25 grew 40", "2026-12-26 grew 41"]));
  });
});

// "Once a calendar month": Saturday, Jan 2 is Leo's third day late.
describe("saving the flame", () => {
  const saved = async () =>
    (await pool.query<{ day: string }>("select day::text from streak_days where user_id = $1 and saved order by day", [a.id])).rows.map((r) => r.day);

  // Break: Saturday ending at midnight, or the flame out while there's still time to save it.
  it("is still lit until 3 AM on Sunday, then out", async () => {
    await settleAt("2027-01-03T01:59:00Z");
    expect(await days(SAT)).toEqual([`${SAT} paused 8`]);
    await settleAt("2027-01-03T02:00:00Z");
    expect(await days(SAT)).toEqual([`${SAT} out 0 Leo far_away`, `${SUN} out 0 Leo far_away`]);
    expect(await saved()).toEqual([]);
  });

  // Break: a second save in the month because the first is older than the days counted again, or none in the next month.
  it("works once in January, however long ago, and again in February", async () => {
    onDay(SAT);
    await settle(SAT);
    await caughtUp(SAT);
    await settle(SUN);
    expect(await days(SAT)).toEqual([`${SAT} paused 8`, `${SUN} grew 9`]);
    // Called on time on the 9th and 16th, so due the 23rd: the 26th is the third day. Calling that day starts it at 1,
    // and it grows until Feb 2, the next due day.
    for (const day of ["2027-01-09", "2027-01-16"]) {
      onDay(day);
      await caughtUp(day);
      await settle(day);
    }
    await settle("2027-01-26");
    expect((await days("2027-01-26"))[0]).toBe("2027-01-26 out 0 Leo far_away");
    onDay("2027-01-26");
    await caughtUp("2027-01-26");
    await settle("2027-02-05");
    expect((await days("2027-02-05"))[0]).toBe("2027-02-05 paused 8");
    onDay("2027-02-05");
    await caughtUp("2027-02-05");
    expect(await saved()).toEqual([SAT, "2027-02-05"]);
  });

  // Break: the save still used after Friday's call turns out to be what kept the flame, or after Undo.
  it("comes back when an earlier call is logged, and after Undo", async () => {
    onDay(SAT);
    await settle(SAT);
    const { bubble, changeId } = (await caughtUp(SAT)).json<{ bubble: { id: string }; changeId: string }>();
    expect(await saved()).toEqual([SAT]);
    await call(a, "POST", `/v1/bubbles/${bubble.id}/undo`, { changeId });
    await settle(SAT);
    expect(await saved()).toEqual([]);
    await caughtUp(FRI);
    await settle(SAT);
    expect(await days(FRI)).toEqual([`${FRI} grew 9`, `${SAT} grew 10`]);
    expect(await saved()).toEqual([]);
  });

  // From /code-review: Leo is deleted for good on the day he saved the flame. Break: Saturday counted again without him, so
  // it grows and January's save comes back.
  it("stays used when the friend is wiped the same day", async () => {
    await addFriend("Mia", 30);
    onDay(SAT);
    await settle(SAT);
    await caughtUp(SAT);
    await call(a, "DELETE", `/v1/friends/${leo}`);
    await call(a, "DELETE", `/v1/recently-deleted/friends/${leo}`);
    await settle(SUN);
    expect(await days(SAT)).toEqual([`${SAT} paused 8`, `${SUN} grew 9`]);
    expect(await saved()).toEqual([SAT]);
  });

  // From /code-review: a server from before the save, during a deploy or after going back to it, counts Saturday again as
  // out and doesn't know `saved`. The flame starts again on Sunday, so it's 21 on the 23rd, the next due day here. Break:
  // the database refusing that write, or January's save gone though the flame went out.
  it("isn't used by a day an older server counted again as out", async () => {
    onDay(SAT);
    await settle(SAT);
    await caughtUp(SAT);
    await pool.query("update streak_days set change = 'out', count = 0, friend_id = $2, why = 'far_away' where user_id = $1 and day = $3", [
      a.id,
      leo,
      SAT,
    ]);
    for (const day of ["2027-01-09", "2027-01-16"]) {
      onDay(day);
      await caughtUp(day);
      await settle(day);
    }
    await settle("2027-01-26");
    expect((await days("2027-01-26"))[0]).toBe("2027-01-26 paused 21");
  });
});

describe("what puts it out at once", () => {
  const out = {
    "a break": () => call(a, "PUT", `/v1/friends/${leo}/break`, {}),
    "rhythm None": () => call(a, "PATCH", `/v1/friends/${leo}`, { rhythm: {} }),
    deleting: () => call(a, "DELETE", `/v1/friends/${leo}`),
  };
  // Break: one of the three left as a way round being late.
  it.each([
    ["a break", "break"],
    ["rhythm None", "removed"],
    ["deleting", "removed"],
  ] as const)("%s, from a friend who is late", async (way, why) => {
    await addFriend("Mia", 30);
    await settle(THU);
    onDay(THU);
    expect((await out[way]()).statusCode).toBeLessThan(300);
    await settle(FRI);
    expect(await days(THU)).toEqual([`${THU} out 0 Leo ${why}`, `${FRI} grew 1`]);
    expect(await misses()).toEqual([`${WED} due_day ${THU} ${why}`]);
  });

  // Break: "Delete now" counting the last days again as if they'd never been here.
  it("wiping them for good leaves the paused days paused and the flame out", async () => {
    await addFriend("Mia", 30);
    onDay(FRI);
    await settle(FRI);
    await call(a, "DELETE", `/v1/friends/${leo}`);
    await call(a, "DELETE", `/v1/recently-deleted/friends/${leo}`);
    await settle(SAT);
    expect(await days(WED)).toEqual([`${WED} grew 8`, `${THU} paused 8`, `${FRI} out 0 removed`, `${SAT} grew 1`]);
  });
});

// Break: one person's days counted from another's friends.
it("another person's late friend changes nothing for you", async () => {
  const b = await signedUp("Europe/Paris");
  await store.settleDue({ id: b.id, timeZone: "Europe/Paris", daysAhead: 0 }, new Date(`${SAT}T02:00:00Z`));
  const rows = await pool.query("select 1 from streak_days where user_id = $1 union all select 1 from misses where user_id = $1", [b.id]);
  expect(rows.rowCount).toBe(0);
});
