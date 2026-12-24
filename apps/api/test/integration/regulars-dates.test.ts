import { randomUUID } from "node:crypto";
import pg from "pg";
import { afterAll, beforeAll, describe, expect, it } from "vitest";
import { wipeRecentlyDeleted } from "../../src/modules/promises/wipe.js";
import { topUpDates } from "../../src/modules/regulars/dates.js";
import { testAccounts, type TestAccounts } from "../support/accounts.js";
import { promiseHelpers, type Signed } from "../support/promises.js";

// The nightly job making a repeating reminder's dates (specs/016-repeats, tasks S3), on the real database. Expected
// dates from the spec: up to 7 days ahead, in New York, where Mon Dec 14 2026 is the first day.
const pool = new pg.Pool({ connectionString: process.env.DATABASE_URL, max: 4 });
let accounts: TestAccounts;
const { call, signedUp, friend } = promiseHelpers(() => accounts);

beforeAll(async () => {
  accounts = await testAccounts(pool);
});
afterAll(async () => {
  await accounts.app.close();
  await pool.end();
});

// "Take vitamins, every day 9 AM" from Mon Dec 14, unless it says otherwise.
async function rule(who: Signed, { friendId, pings, weekdays }: { friendId?: string; pings?: object[]; weekdays?: number[] } = {}) {
  await pool.query(
    `with made as (
       insert into regulars (user_id, makes, every, weekdays, starts_on, text, time, pings, action_id)
       values ($1, 'reminder', $2, $3, '2026-12-14', 'Take vitamins', '09:00', $4, $5) returning id)
     insert into regular_friends (regular_id, user_id, friend_id) select made.id, $1, f from made, unnest($6::uuid[]) as f`,
    [who.id, weekdays ? "week" : "day", weekdays ?? null, pings ? JSON.stringify(pings) : null, randomUUID(), friendId ? [friendId] : []],
  );
}

// The hourly run at a moment. It runs for everyone in the database, so only this file's people may not fail.
const job = async (who: Signed, at: string): Promise<void> => {
  const failed: unknown[] = [];
  await topUpDates(pool, new Date(at), {
    pretendDays: false,
    onError: (error, userId) => {
      if (userId === who.id) failed.push(error);
    },
  });
  expect(failed).toEqual([]);
};
const MONDAY_10AM = "2026-12-14T15:00:00Z";

const reminders = async (who: Signed): Promise<{ day: string; pings: string[] }[]> =>
  (
    await pool.query<{ day: string; pings: string[] }>(
      `select r.day::text as day,
         array(select p.day::text || ' ' || to_char(p.time, 'HH24:MI') from reminder_pings p where p.reminder_id = r.id order by 1) as pings
       from reminders r where r.user_id = $1 and r.deleted_at is null order by r.day`,
      [who.id],
    )
  ).rows;
const days = async (who: Signed) => (await reminders(who)).map((reminder) => reminder.day);
const december = (...dates: number[]) => dates.map((date) => `2026-12-${String(date)}`);

describe("the nightly job", () => {
  // Break: a day made twice by two runs at once, a deleted date made again, or the new day's reminder missing until
  // after the day has started (3 AM): Wed Dec 16's run at 2:05 AM already reaches Wed Dec 23.
  it("adds the next dates once, in the hour before the day starts", async () => {
    const a = await signedUp("America/New_York");
    await rule(a);
    await job(a, MONDAY_10AM);
    expect(await days(a)).toEqual(december(14, 15, 16, 17, 18, 19, 20, 21));
    await pool.query("update reminders set deleted_at = now() where user_id = $1 and day = '2026-12-17'", [a.id]);
    await job(a, "2026-12-16T06:05:00Z");
    expect((await days(a)).at(-1)).toBe("2026-12-22");
    // Both connections open first, or the second run starts only once the first is done.
    await Promise.all([1, 2].map(() => pool.query("select pg_sleep(0.05)")));
    await Promise.all([job(a, "2026-12-16T07:05:00Z"), job(a, "2026-12-16T07:05:00Z")]);
    expect(await days(a)).toEqual(december(14, 15, 16, 18, 19, 20, 21, 22, 23));
  });

  // Mondays and Wednesdays, with a ping the evening before and one at 1 AM, which is on the calendar day after its date
  // (days end at 3 AM). Monday's evening before has passed. Break: a ping on the wrong side of midnight, or one saved
  // that can never be sent.
  it("gives each date its own pings still to come", async () => {
    const a = await signedUp("America/New_York");
    await rule(a, {
      weekdays: [1, 3],
      pings: [
        { daysBefore: 1, time: "20:00" },
        { daysBefore: 0, time: "01:00" },
      ],
    });
    await job(a, MONDAY_10AM);
    expect(await reminders(a)).toEqual([
      { day: "2026-12-14", pings: ["2026-12-15 01:00"] },
      { day: "2026-12-16", pings: ["2026-12-15 20:00", "2026-12-17 01:00"] },
      { day: "2026-12-21", pings: ["2026-12-20 20:00", "2026-12-22 01:00"] },
    ]);
  });

  // Break: a repeat making reminders for a friend in Recently deleted, making up the days they were there once they're
  // back, or leaving today's to the next hour's run: restored at 8:10 AM, that run would be too late for the 9 AM ping.
  it("makes nothing while its friend is in Recently deleted, and goes on as soon as they're restored", async () => {
    const a = await signedUp("America/New_York");
    const sam = await friend(a, "Sam");
    await rule(a, { friendId: sam });
    await job(a, MONDAY_10AM);
    accounts.clock.now = new Date(MONDAY_10AM);
    await call(a, "DELETE", `/v1/friends/${sam}`);
    await job(a, "2026-12-24T12:05:00Z");
    expect(await days(a)).toEqual([]);
    accounts.clock.now = new Date("2026-12-24T13:10:00Z");
    expect((await call(a, "POST", `/v1/friends/${sam}/restore`)).statusCode).toBe(200);
    expect((await reminders(a)).at(8)).toEqual({ day: "2026-12-24", pings: ["2026-12-24 09:00"] });
    expect(await days(a)).toEqual(december(14, 15, 16, 17, 18, 19, 20, 21, 24, 25, 26, 27, 28, 29, 30, 31));
  });

  // Break: a wiped friend's repeat left behind as a Just me one, making reminders with their name gone.
  it("stops for good when its friend is deleted for good", async () => {
    const a = await signedUp("America/New_York");
    const sam = await friend(a, "Sam");
    await rule(a, { friendId: sam });
    await job(a, MONDAY_10AM);
    await call(a, "DELETE", `/v1/friends/${sam}`);
    await pool.query("update friends set deleted_at = '2026-11-01' where id = $1", [sam]);
    await wipeRecentlyDeleted(pool, new Date(MONDAY_10AM));
    await job(a, "2026-12-15T15:00:00Z");
    expect(await days(a)).toEqual([]);
  });
});
