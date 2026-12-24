import pg from "pg";
import { afterAll, beforeAll, describe, expect, it } from "vitest";
import { testAccounts, type TestAccounts } from "../support/accounts.js";
import { promiseHelpers } from "../support/promises.js";

// GET /v1/repeats/preview (specs/016-repeats, plan.md "Routes"): what the Repeats tray says before saving. The words
// are tested in src/rules/repeats.test.ts; this checks the route reads your clock and the lists in its address.
// Expected answers from the spec, on Tue Dec 22 2026.
const pool = new pg.Pool({ connectionString: process.env.DATABASE_URL, max: 2 });
let accounts: TestAccounts;
const { call, signedUp } = promiseHelpers(() => accounts);

beforeAll(async () => {
  accounts = await testAccounts(pool);
  // Tue Dec 22 2026, 10 AM in New York and 5 AM in Honolulu.
  accounts.clock.now = new Date("2026-12-22T15:00:00Z");
});
afterAll(async () => {
  await accounts.app.close();
  await pool.end();
});

const preview = async (query: string, timeZone = "America/New_York") => {
  const response = await call(await signedUp(timeZone), "GET", `/v1/repeats/preview?${query}`);
  return { status: response.statusCode, body: response.json<unknown>() };
};

describe("GET /v1/repeats/preview", () => {
  // The plan's own example. Break: a list in the address read as one day, or its numbers read as text and refused.
  it("says which days it pings, from the days picked", async () => {
    expect(await preview("every=week&weekdays=1&weekdays=3&weekdays=5&startsOn=2026-12-22&times=09:00")).toEqual({
      status: 200,
      body: { words: "Mon, Wed, Fri", firstDay: "2026-12-23", line: "Pings at 9 AM on Mon, Wed and Fri, starting Wed, Dec 23." },
    });
    expect((await preview("every=week&weekdays=2&startsOn=2026-12-22")).body).toMatchObject({ words: "Every Tue", firstDay: "2026-12-22" });
    expect((await preview("every=month&monthDay=31&startsOn=2026-12-22")).body).toMatchObject({ firstDay: "2026-12-31" });
  });

  // Rule: "Every day at 9", saved at 10 AM, starts tomorrow. Every 2 weeks then starts 2 weeks on, the date saving it
  // gives. Break: the first day read off the days picked alone, or 9 AM read in the server's time zone.
  it("starts on the date saving it now would give", async () => {
    const everyDay = "every=day&startsOn=2026-12-22&times=09:00";
    expect((await preview(everyDay)).body).toMatchObject({ firstDay: "2026-12-23" });
    expect((await preview(everyDay, "Pacific/Honolulu")).body).toMatchObject({ firstDay: "2026-12-22" });
    expect((await preview(`${everyDay}&times=18:00`)).body).toMatchObject({ firstDay: "2026-12-22" });
    const secondTuesdays = "every=week&interval=2&weekdays=2&startsOn=2026-12-22&times=09:00";
    expect((await preview(secondTuesdays)).body).toMatchObject({ firstDay: "2027-01-05" });
  });

  // Changing a repeat sends the start it already has. Break: a start in the past refused, or given as the first day.
  it("gives the next date of a repeat that started before today", async () => {
    expect((await preview("every=week&interval=2&weekdays=4&startsOn=2026-12-10&times=09:00")).body).toMatchObject({ firstDay: "2026-12-24" });
  });

  it("refuses a week with no days, a month with no day and a time that isn't one", async () => {
    expect((await preview("every=week&startsOn=2026-12-22")).status).toBe(400);
    expect((await preview("every=month&startsOn=2026-12-22")).status).toBe(400);
    expect((await preview("every=day&startsOn=2026-12-22&times=9am")).status).toBe(400);
  });
});
