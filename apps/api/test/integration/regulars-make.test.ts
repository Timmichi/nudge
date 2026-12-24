import { randomUUID } from "node:crypto";
import pg from "pg";
import { afterAll, beforeAll, beforeEach, describe, expect, it } from "vitest";
import { topUpDates } from "../../src/modules/regulars/dates.js";
import { testAccounts, type TestAccounts } from "../support/accounts.js";
import { promiseHelpers, type Signed } from "../support/promises.js";

// Saving a repeating reminder (specs/016-repeats, tasks S3), on the real database. Expected answers from the spec, on Mon Dec 14 2026 at 10 AM in New York.
const pool = new pg.Pool({ connectionString: process.env.DATABASE_URL, max: 4 });
const MONDAY = new Date("2026-12-14T15:00:00Z");
let accounts: TestAccounts;
const { call, signedUp, friend } = promiseHelpers(() => accounts);

beforeAll(async () => {
  accounts = await testAccounts(pool);
});
beforeEach(() => {
  accounts.clock.now = MONDAY;
});
afterAll(async () => {
  await accounts.app.close();
  await pool.end();
});

interface Made {
  regular: { id: string; friendIds: string[]; repeat: object; words: string; next: string | null; remind: object };
  dates: string[];
}
const daily = { every: "day", startsOn: "2026-12-14" };
const save = (who: Signed, body: Record<string, unknown> = {}) =>
  call(who, "POST", "/v1/regulars", {
    actionId: randomUUID(),
    makes: "reminder",
    friendIds: [],
    text: "Take vitamins",
    time: "09:00",
    repeat: daily,
    ...body,
  });
const saved = async (who: Signed, body: Record<string, unknown> = {}): Promise<Made> => (await save(who, body)).json<Made>();

// The reminders the app would list, in date order: Today's tray and Coming up read these rows.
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

// The hourly job at a moment. It runs for everyone in the database, so only this file's people may not fail.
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
const december = (...dates: number[]) => dates.map((date) => `2026-12-${String(date)}`);

describe("POST /v1/regulars", () => {
  // Spec: "Every day at 9", saved at 10 AM, starts tomorrow; dates are made up to 7 days ahead, each with its ping at 9.
  // Break: today's reminder made with its ping already past.
  it("makes a reminder a day from tomorrow when today's ping has passed", async () => {
    const a = await signedUp("America/New_York");
    const answer = await save(a);
    expect(answer.statusCode).toBe(201);
    expect(answer.json()).toMatchObject({
      regular: { repeat: { every: "day", startsOn: "2026-12-15" }, words: "Every day", next: "2026-12-15", remind: { on: true, pings: null } },
      dates: december(15, 16, 17, 18, 19, 20, 21),
    });
    expect((await reminders(a)).slice(0, 2)).toEqual([
      { day: "2026-12-15", pings: ["2026-12-15 09:00"] },
      { day: "2026-12-16", pings: ["2026-12-16 09:00"] },
    ]);
  });

  // Break: today left out although its ping is still to come (11 AM), one of two is (9 AM and 6 PM), or it has none.
  it("starts today while a ping of today's is still to come, or it has none", async () => {
    const a = await signedUp("America/New_York");
    expect((await saved(a, { time: "11:00" })).regular.next).toBe("2026-12-14");
    expect((await saved(a, { time: undefined })).regular.next).toBe("2026-12-14");
    expect((await saved(a, { remind: { on: false } })).regular.next).toBe("2026-12-14");
    const b = await signedUp("America/New_York");
    await save(b, { remind: { on: true, pings: [{ daysBefore: 0, time: "09:00" }, { daysBefore: 0, time: "18:00" }] } });
    expect((await reminders(b))[0]).toEqual({ day: "2026-12-14", pings: ["2026-12-14 18:00"] });
  });

  // Saved after today's 9 AM ping, every 2 weeks on Monday starts on its next date, Dec 28, and counts from it. Break:
  // the weeks counted from the date that was too late, or the first date a week early.
  it("starts an every-2-weeks repeat on its next date", async () => {
    const a = await signedUp("America/New_York");
    const { regular, dates } = await saved(a, { repeat: { every: "week", interval: 2, weekdays: [1], startsOn: "2026-12-14" } });
    expect(regular).toMatchObject({ next: "2026-12-28", words: "Every 2 weeks on Mon", repeat: { startsOn: "2026-12-28" } });
    expect(dates).toEqual([]);
    await job(a, "2026-12-21T15:00:00Z");
    await job(a, "2027-01-04T15:00:00Z");
    expect(await days(a)).toEqual(["2026-12-28", "2027-01-11"]);
  });

  // "Mon, Wed, Fri" until Fri Dec 18, for Sam, with a ping the evening before and one at 1 AM, which is on the calendar
  // day after its date (days end at 3 AM). Break: a ping on the wrong side of midnight, or dates made past the end.
  it("makes only its weekdays until it ends, with its own pings and friend", async () => {
    const a = await signedUp("America/New_York");
    const sam = await friend(a, "Sam");
    const pings = [
      { daysBefore: 1, time: "20:00" },
      { daysBefore: 0, time: "01:00" },
    ];
    const repeat = { every: "week", weekdays: [5, 3, 1, 3], startsOn: "2026-12-15", endsOn: "2026-12-18" };
    const { regular, dates } = await saved(a, { friendIds: [sam], repeat, remind: { on: true, pings } });
    expect(regular).toMatchObject({ friendIds: [sam], words: "Mon, Wed, Fri", next: "2026-12-16", remind: { on: true, pings } });
    expect(dates).toEqual(december(16, 18));
    expect(await reminders(a)).toEqual([
      { day: "2026-12-16", pings: ["2026-12-15 20:00", "2026-12-17 01:00"] },
      { day: "2026-12-18", pings: ["2026-12-17 20:00", "2026-12-19 01:00"] },
    ]);
  });

  // Break: a resend making a second repeat, also when both arrive at once.
  it("answers a resend with the repeat already made", async () => {
    const a = await signedUp("America/New_York");
    const actionId = randomUUID();
    const [first, second] = await Promise.all([save(a, { actionId }), save(a, { actionId })]);
    expect([first.statusCode, second.statusCode].sort()).toEqual([200, 201]);
    expect(second.json<Made>()).toEqual(first.json<Made>());
    expect(await days(a)).toHaveLength(7);
  });

  // Break: someone else's friend put on your repeat, or anything saved for a request that is refused.
  it("answers 404 for someone else's friend and 400 for dates that don't work", async () => {
    const [a, b] = [await signedUp("America/New_York"), await signedUp("America/New_York")];
    const sam = await friend(a, "Sam");
    expect((await save(b, { friendIds: [sam] })).statusCode).toBe(404);
    const refused = async (repeat: object) => {
      const answer = await save(b, { repeat });
      return [answer.statusCode, answer.json<{ error: string }>().error];
    };
    expect(await refused({ every: "day", startsOn: "2026-12-13" })).toEqual([400, "past_day"]);
    // Today's ping has passed and today is its last day; a week or a month that doesn't say which day; weekday 7.
    expect(await refused({ ...daily, endsOn: "2026-12-14" })).toEqual([400, "bad_request"]);
    expect(await refused({ ...daily, every: "week" })).toEqual([400, "bad_request"]);
    expect(await refused({ ...daily, every: "month" })).toEqual([400, "bad_request"]);
    expect(await refused({ ...daily, every: "week", weekdays: [7] })).toEqual([400, "bad_request"]);
    expect(await refused({ ...daily, every: "month", monthDay: 32 })).toEqual([400, "bad_request"]);
    expect(await days(b)).toEqual([]);
  });
});
