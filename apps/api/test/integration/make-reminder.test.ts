import { randomUUID } from "node:crypto";
import pg from "pg";
import { afterAll, beforeAll, describe, expect, it } from "vitest";
import { testAccounts, type TestAccounts } from "../support/accounts.js";
import { promiseHelpers } from "../support/promises.js";

// "Make it a reminder instead" (specs/012-reminders, spec 8 and "Smaller rules"; tasks S4), POST
// /v1/bubbles/:id/make-reminder on the real database. Mon Dec 14 2026, 10 AM in New York.
const pool = new pg.Pool({ connectionString: process.env.DATABASE_URL, max: 2 });
let accounts: TestAccounts;
const { call, signedUp, friend, make } = promiseHelpers(() => accounts);

beforeAll(async () => {
  accounts = await testAccounts(pool);
  accounts.clock.now = new Date("2026-12-14T15:00:00Z");
});
afterAll(async () => {
  await accounts.app.close();
  await pool.end();
});

interface Made {
  bubble: { state: string; reminder: { on: boolean; pings: unknown[] } | null };
  reminder: { id: string; friendId: string | null; what: string; details: string; happensOn: string; day: string; pings: unknown[] };
}

describe("POST /v1/bubbles/:id/make-reminder", () => {
  // Spec 8 and "Smaller rules": Dinner with Noah Friday 7 PM pings Friday 6 PM; made a reminder on Monday, the dinner is
  // called off at no cost and a reminder for Noah on Friday keeps the 6 PM ping. A resend makes nothing twice. Break:
  // the promise left open, its ping kept on it too (two notifications), the default used, or a second reminder.
  it("calls it off and keeps its pings on a reminder for the same day", async () => {
    const a = await signedUp("America/New_York");
    const noah = await friend(a, "Noah");
    const dinner = (await make(a, { text: "Dinner", details: "The new place", friendIds: [noah], day: "2026-12-18", time: "19:00" })).json<{ id: string }>();
    const actionId = randomUUID();
    const first = await call(a, "POST", `/v1/bubbles/${dinner.id}/make-reminder`, { actionId });
    expect(first.statusCode).toBe(200);
    const made = first.json<Made>();
    expect(made).toMatchObject({
      bubble: { state: "cancelled", reminder: { on: false, pings: [] } },
      reminder: {
        friendId: noah,
        what: "Dinner",
        details: "The new place",
        happensOn: "2026-12-18",
        day: "2026-12-18",
        pings: [{ day: "2026-12-18", time: "18:00", sent: false }],
      },
    });
    const again = (await call(a, "POST", `/v1/bubbles/${dinner.id}/make-reminder`, { actionId })).json<Made>();
    const count = await pool.query("select count(*)::int as n from reminders where user_id = $1 and promise_id is null", [a.id]);
    expect([again.reminder.id, count.rows]).toEqual([made.reminder.id, [{ n: 1 }]]);
  });

  // "Smaller rules": with no ping still to come (the row switched off), 9 AM on its day. Break: a reminder with no ping.
  it("pings 9 AM on its day when none is to come", async () => {
    const a = await signedUp("America/New_York");
    const gym = (await make(a, { text: "Gym", friendIds: [], day: "2026-12-17", reminder: { on: false } })).json<{ id: string }>();
    const made = (await call(a, "POST", `/v1/bubbles/${gym.id}/make-reminder`, { actionId: randomUUID() })).json<Made>();
    expect(made.reminder).toMatchObject({ friendId: null, pings: [{ day: "2026-12-17", time: "09:00", sent: false }] });
  });

  // Spec 8: before its day only (on it, calling off breaks the promise); and only your own (two accounts). Break: a
  // promise broken by it, or someone else's called off.
  it("is refused on its day, and for someone else's", async () => {
    const a = await signedUp("America/New_York");
    const b = await signedUp("America/New_York");
    const today = (await make(a, { text: "Lunch", friendIds: [], day: "2026-12-14", time: "13:00" })).json<{ id: string }>();
    const onItsDay = await call(a, "POST", `/v1/bubbles/${today.id}/make-reminder`, { actionId: randomUUID() });
    const later = (await make(a, { text: "Swim", friendIds: [], day: "2026-12-16" })).json<{ id: string }>();
    const notYours = await call(b, "POST", `/v1/bubbles/${later.id}/make-reminder`, { actionId: randomUUID() });
    const made = await pool.query("select count(*)::int as n from reminders where user_id in ($1, $2) and promise_id is null", [a.id, b.id]);
    expect([onItsDay.statusCode, onItsDay.json(), notYours.statusCode, made.rows]).toEqual([409, { error: "would_break" }, 404, [{ n: 0 }]]);
  });
});
