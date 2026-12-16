import pg from "pg";
import { afterAll, beforeAll, describe, expect, it } from "vitest";
import { testAccounts, type TestAccounts } from "../support/accounts.js";
import { promiseHelpers } from "../support/promises.js";

// GET /v1/reminders/default-pings (specs/012-reminders, plan.md "Routes"): the card shows the server's default before
// saving. The rules themselves are tested in src/rules/reminders.test.ts; this checks the route reads your time zone
// and the card it's asked for. Expected answers from the spec, on Mon Dec 14 2026.
const pool = new pg.Pool({ connectionString: process.env.DATABASE_URL, max: 2 });
let accounts: TestAccounts;
const { call, signedUp } = promiseHelpers(() => accounts);

beforeAll(async () => {
  accounts = await testAccounts(pool);
  // Mon Dec 14 2026, 10 AM in New York.
  accounts.clock.now = new Date("2026-12-14T15:00:00Z");
});
afterAll(async () => {
  await accounts.app.close();
  await pool.end();
});

const pings = async (timeZone: string, query: string) => {
  const response = await call(await signedUp(timeZone), "GET", `/v1/reminders/default-pings?${query}`);
  return { status: response.statusCode, body: response.json<unknown>() };
};

describe("GET /v1/reminders/default-pings", () => {
  // Spec 7 and the coordinator's OK (2026-12-16): a promise 16 days ahead at 7 AM pings a week before at 9 AM and an
  // hour before (earlier than 9 AM); the reminder card for that day pings once, at 9 AM. Break: for ignored, so one
  // card shows the other's default.
  it("answers a promise's default and a reminder card's for the same day", async () => {
    expect(await pings("America/New_York", "for=promise&day=2026-12-30&time=07:00")).toEqual({
      status: 200,
      body: {
        pings: [
          { day: "2026-12-23", time: "09:00" },
          { day: "2026-12-30", time: "06:00" },
        ],
      },
    });
    expect(await pings("America/New_York", "for=reminder&day=2026-12-30")).toEqual({
      status: 200,
      body: { pings: [{ day: "2026-12-30", time: "09:00" }] },
    });
  });

  // "An hour from now if 9 AM has passed", in your own time zone: at 15:00 UTC it's 10 AM in New York (9 AM passed)
  // and 5 AM in Honolulu (9 AM to come). Break: the server's zone or UTC used.
  it("reads 9 AM and now on your own clock", async () => {
    expect((await pings("America/New_York", "for=reminder")).body).toEqual({ pings: [{ day: "2026-12-14", time: "11:00" }] });
    expect((await pings("Pacific/Honolulu", "for=reminder")).body).toEqual({ pings: [{ day: "2026-12-14", time: "09:00" }] });
  });

  // A promise always has a day, and WHEN IT HAPPENS is only on the reminder card. Break: a promise default made up for
  // today with no day sent.
  it("refuses a promise with no day, or with WHEN IT HAPPENS", async () => {
    expect((await pings("America/New_York", "for=promise")).status).toBe(400);
    expect((await pings("America/New_York", "for=promise&day=2026-12-30&happensOn=2026-12-31")).status).toBe(400);
    expect((await pings("America/New_York", "day=2026-12-30")).status).toBe(400);
  });

  // Every route needs your account, for your time zone.
  it("is 404 before your account is made", async () => {
    const response = await call(await accounts.account(), "GET", "/v1/reminders/default-pings?for=reminder");
    expect(response.statusCode).toBe(404);
  });
});
