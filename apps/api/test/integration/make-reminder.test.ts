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

  // "Smaller rules" (Tim, 2026-12-22, a reminder pings only when it has a time): with no ping still to come (the row
  // switched off), one at the promise's time if it has one, and otherwise none, on its day. Break: the old 9 AM ping
  // added to a promise with no time, or a promise's time lost.
  it("pings at its time when none is to come, and not at all with no time", async () => {
    const a = await signedUp("America/New_York");
    const gym = (await make(a, { text: "Gym", friendIds: [], day: "2026-12-17", reminder: { on: false } })).json<{ id: string }>();
    const made = (await call(a, "POST", `/v1/bubbles/${gym.id}/make-reminder`, { actionId: randomUUID() })).json<Made>();
    expect(made.reminder).toMatchObject({ friendId: null, day: "2026-12-17", pings: [] });
    const swim = (
      await make(a, { text: "Swim", friendIds: [], day: "2026-12-17", time: "19:00", reminder: { on: false } })
    ).json<{ id: string }>();
    const timed = (await call(a, "POST", `/v1/bubbles/${swim.id}/make-reminder`, { actionId: randomUUID() })).json<Made>();
    expect(timed.reminder).toMatchObject({ day: "2026-12-17", pings: [{ day: "2026-12-17", time: "19:00", sent: false }] });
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

  // "Smaller rules": the reminder is for the promise's first friend still open on it, the one the call-off takes away.
  // Ava kept her part already; Noah's is open. Break: a reminder for Ava, whose part was never called off.
  it("is for the first friend whose part was still open", async () => {
    const a = await signedUp("America/New_York");
    const ava = await friend(a, "Ava");
    const noah = await friend(a, "Noah");
    const dinner = (await make(a, { text: "Dinner", friendIds: [ava, noah], day: "2026-12-18" })).json<{ id: string }>();
    expect((await call(a, "POST", `/v1/bubbles/${dinner.id}/done`, { actionId: randomUUID(), friendIds: [ava] })).statusCode).toBe(200);
    const made = (await call(a, "POST", `/v1/bubbles/${dinner.id}/make-reminder`, { actionId: randomUUID() })).json<Made>();
    expect(made.reminder.friendId).toBe(noah);
  });

  // As every bubble route: an id that isn't one is 404, and a resend's actionId on another promise is 400, as a
  // call-off's is. Break: a 500 from Postgres, or 200 pairing the other, still open promise with the reminder.
  it("answers 404 for a bad id, and 400 for a resend on another promise", async () => {
    const a = await signedUp("America/New_York");
    const badId = await call(a, "POST", "/v1/bubbles/abc/make-reminder", { actionId: randomUUID() });
    const swim = (await make(a, { text: "Swim", friendIds: [], day: "2026-12-16" })).json<{ id: string }>();
    const run = (await make(a, { text: "Run", friendIds: [], day: "2026-12-17" })).json<{ id: string }>();
    const actionId = randomUUID();
    expect((await call(a, "POST", `/v1/bubbles/${swim.id}/make-reminder`, { actionId })).statusCode).toBe(200);
    const otherPromise = await call(a, "POST", `/v1/bubbles/${run.id}/make-reminder`, { actionId });
    expect([badId.statusCode, otherPromise.statusCode]).toEqual([404, 400]);
  });
});
