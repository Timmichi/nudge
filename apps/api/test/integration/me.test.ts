import pg from "pg";
import { afterAll, beforeAll, describe, expect, it } from "vitest";
import { createUserStore } from "../../src/modules/me/users.js";
import { testAccounts, type TestAccounts } from "../support/accounts.js";

// Settings › Notifications on a new account (specs/012-reminders, spec 9 and 10): the review at 8 PM, the still-open
// one at 6 PM, and the check-in warning, all on.
const notifications = { reviewOn: true, reviewAt: "20:00", stillOpenOn: true, stillOpenAt: "18:00", checkInWarningOn: true };

// Your account, end to end against the real database. Expected answers come from specs/002-sign-in-account
// (plan "API"): PUT makes it or updates the time zone; GET is 404 until then; a bad time zone is a 400.
const pool = new pg.Pool({ connectionString: process.env.DATABASE_URL, max: 2 });
let accounts: TestAccounts;

beforeAll(async () => {
  accounts = await testAccounts(pool);
});

afterAll(async () => {
  await accounts.app.close();
  await pool.end();
});

const get = (authorization: string) =>
  accounts.app.inject({ method: "GET", url: "/v1/me", headers: { authorization } });
const put = (authorization: string, timeZone: string, hopes?: string[]) =>
  accounts.app.inject({ method: "PUT", url: "/v1/me", headers: { authorization }, payload: { timeZone, hopes } });

describe("your account", () => {
  it("is 404 before the first PUT, then made by it with your time zone", async () => {
    const a = await accounts.account();
    expect((await get(a.authorization)).statusCode).toBe(404);

    const made = await put(a.authorization, "America/Los_Angeles");
    expect(made.statusCode).toBe(200);
    expect(made.json()).toEqual({ id: a.id, timeZone: "America/Los_Angeles", hopes: [], agentConsent: false, searchConsent: false, notifications, hiddenKinds: ["pray_for_them"] });

    const read = await get(a.authorization);
    expect(read.statusCode).toBe(200);
    expect(read.json()).toEqual({ id: a.id, timeZone: "America/Los_Angeles", hopes: [], agentConsent: false, searchConsent: false, notifications, hiddenKinds: ["pray_for_them"] });
  });

  it("follows the phone to a new time zone", async () => {
    const a = await accounts.account();
    await put(a.authorization, "America/Los_Angeles");
    expect((await put(a.authorization, "Europe/Paris")).statusCode).toBe(200);
    expect((await get(a.authorization)).json()).toEqual({ id: a.id, timeZone: "Europe/Paris", hopes: [], agentConsent: false, searchConsent: false, notifications, hiddenKinds: ["pray_for_them"] });
  });

  // Break: the setup's answers dropped, or wiped by the next opening, which sends only the time zone
  // (specs/019-first-setup, "What gets saved").
  it("keeps what you hope for when the app opens again, and changes it when sent", async () => {
    const a = await accounts.account();
    expect((await put(a.authorization, "Europe/Paris", ["closer", "else"])).json()).toMatchObject({ hopes: ["closer", "else"] });
    await put(a.authorization, "Europe/Paris");
    expect((await get(a.authorization)).json()).toMatchObject({ hopes: ["closer", "else"] });
    await put(a.authorization, "Europe/Paris", ["back"]);
    expect((await get(a.authorization)).json()).toMatchObject({ hopes: ["back"] });
    expect((await put(a.authorization, "Europe/Paris", ["rich"])).statusCode).toBe(400);
  });

  it("refuses a time zone that doesn't exist, and keeps the one it had", async () => {
    const a = await accounts.account();
    await put(a.authorization, "Asia/Tokyo");
    const bad = await put(a.authorization, "Mars/Olympus_Mons");
    expect(bad.statusCode).toBe(400);
    expect(bad.json()).toEqual({ error: "bad_time_zone" });
    expect((await get(a.authorization)).json()).toEqual({ id: a.id, timeZone: "Asia/Tokyo", hopes: [], agentConsent: false, searchConsent: false, notifications, hiddenKinds: ["pray_for_them"] });
  });

  it("never lets account B change account A", async () => {
    const a = await accounts.account();
    const b = await accounts.account();
    await put(a.authorization, "America/Los_Angeles");
    await put(b.authorization, "Europe/Paris");
    expect((await get(a.authorization)).json()).toEqual({ id: a.id, timeZone: "America/Los_Angeles", hopes: [], agentConsent: false, searchConsent: false, notifications, hiddenKinds: ["pray_for_them"] });
    expect((await get(b.authorization)).json()).toEqual({ id: b.id, timeZone: "Europe/Paris", hopes: [], agentConsent: false, searchConsent: false, notifications, hiddenKinds: ["pray_for_them"] });
  });

  it("answers 401 to PUT without a sign-in, and makes nothing", async () => {
    const before = await pool.query("select count(*)::int as n from users");
    const res = await accounts.app.inject({ method: "PUT", url: "/v1/me", payload: { timeZone: "Europe/Paris" } });
    expect(res.statusCode).toBe(401);
    expect((await pool.query("select count(*)::int as n from users")).rows).toEqual(before.rows);
  });

  it("answers 400 bad_request to a body that isn't JSON", async () => {
    const a = await accounts.account();
    const res = await accounts.app.inject({
      method: "PUT",
      url: "/v1/me",
      headers: { authorization: a.authorization, "content-type": "application/json" },
      payload: '{"timeZone":',
    });
    expect(res.statusCode).toBe(400);
    expect(res.json()).toEqual({ error: "bad_request" });
  });

  it.each([
    ["no body", undefined],
    ["no timeZone", {}],
    ["a timeZone that isn't text", { timeZone: 5 }],
    ["a timeZone over 64 characters", { timeZone: "A".repeat(65) }],
  ])("answers 400 bad_request to %s, and keeps the account as it was", async (_name, payload) => {
    const a = await accounts.account();
    await put(a.authorization, "Asia/Tokyo");
    const res = await accounts.app.inject({
      method: "PUT",
      url: "/v1/me",
      headers: { authorization: a.authorization },
      ...(payload === undefined ? {} : { payload }),
    });
    expect(res.statusCode).toBe(400);
    expect(res.json()).toEqual({ error: "bad_request" });
    expect((await get(a.authorization)).json()).toEqual({ id: a.id, timeZone: "Asia/Tokyo", hopes: [], agentConsent: false, searchConsent: false, notifications, hiddenKinds: ["pray_for_them"] });
  });
});

// specs/006-nudges "The rules": days_ahead is read only outside production; production always uses 0.
describe("pretend days", () => {
  // Break: production's store reading days_ahead, so a value left in its database would move someone's days.
  it("are read on staging and never in production", async () => {
    const a = await accounts.account();
    await put(a.authorization, "Europe/Paris");
    await pool.query("update users set days_ahead = 3 where id = $1", [a.id]);
    expect((await createUserStore(pool, { pretendDays: true }).find(a.id))?.daysAhead).toBe(3);
    expect((await createUserStore(pool).find(a.id))?.daysAhead).toBe(0);
  });
});

describe("PATCH /v1/me", () => {
  const patch = (authorization: string, payload: object) =>
    accounts.app.inject({ method: "PATCH", url: "/v1/me", headers: { authorization }, payload });

  // Spec 10: each of the three has its own switch, and the first two their own time; plan.md: PATCH changes only the
  // fields sent. Break: a field left out reset to its default or to null, or the change not read back by GET.
  it("changes only the settings sent, and GET reads them back", async () => {
    const a = await accounts.account();
    await put(a.authorization, "America/New_York");
    const first = await patch(a.authorization, { notifications: { reviewAt: "21:30", stillOpenOn: false } });
    expect(first.json()).toMatchObject({ notifications: { ...notifications, reviewAt: "21:30", stillOpenOn: false } });
    await patch(a.authorization, { notifications: { checkInWarningOn: false } });
    expect((await get(a.authorization)).json()).toMatchObject({
      notifications: { ...notifications, reviewAt: "21:30", stillOpenOn: false, checkInWarningOn: false },
    });
  });

  // Break: a time that isn't one saved (the database refuses it: 500), or settings for an account not made yet.
  it("refuses a time that isn't one, and is 404 before your account", async () => {
    const a = await accounts.account();
    expect((await patch(a.authorization, { notifications: { reviewOn: false } })).statusCode).toBe(404);
    await put(a.authorization, "America/New_York");
    expect((await patch(a.authorization, { notifications: { reviewAt: "25:00" } })).statusCode).toBe(400);
  });

  // Two accounts: B's change never touches A. Break: the update not limited to your own id.
  it("changes only your own", async () => {
    const a = await accounts.account();
    const b = await accounts.account();
    await put(a.authorization, "America/New_York");
    await put(b.authorization, "America/New_York");
    await patch(b.authorization, { notifications: { reviewOn: false } });
    expect((await get(a.authorization)).json()).toMatchObject({ notifications });
  });

  // specs/022-ways-to-catch-up: the list sent replaces the old one, and a change to one setting leaves the other.
  // Break: turning Pray for them on not saved, an empty list read as "not sent", or notifications reset by it.
  it("saves the ways to catch up you turned off, and leaves the other settings", async () => {
    const a = await accounts.account();
    const b = await accounts.account();
    await put(a.authorization, "America/New_York");
    await put(b.authorization, "America/New_York");
    await patch(a.authorization, { notifications: { reviewOn: false } });
    expect((await patch(a.authorization, { hiddenKinds: ["play", "give"] })).json()).toMatchObject({ hiddenKinds: ["play", "give"] });
    await patch(a.authorization, { hiddenKinds: [] });
    await patch(a.authorization, { notifications: { stillOpenOn: false } });
    expect((await get(a.authorization)).json()).toMatchObject({
      hiddenKinds: [],
      notifications: { ...notifications, reviewOn: false, stillOpenOn: false },
    });
    expect((await get(b.authorization)).json()).toMatchObject({ hiddenKinds: ["pray_for_them"] });
  });

  // Text, Call and Meet up always stay, so there's always a way to log a catch-up. Break: one of them saved as hidden.
  it.each(["text", "call", "meet_up"])("refuses to turn off %s", async (kind) => {
    const a = await accounts.account();
    await put(a.authorization, "America/New_York");
    expect((await patch(a.authorization, { hiddenKinds: ["play", kind] })).statusCode).toBe(400);
    expect((await get(a.authorization)).json()).toMatchObject({ hiddenKinds: ["pray_for_them"] });
  });
});

describe("PUT /v1/me and the last open", () => {
  // Spec 9: after 3 days without opening Nudge, its own notifications go quiet; PUT is sent on every open (plan.md).
  // Break: opened_at set only when the account is made, so someone who opens daily goes quiet after 3 days.
  it("notes each open", async () => {
    const a = await accounts.account();
    accounts.clock.now = new Date("2026-12-14T15:00:00Z");
    await put(a.authorization, "America/New_York");
    accounts.clock.now = new Date("2026-12-16T15:00:00Z");
    await put(a.authorization, "America/New_York");
    accounts.clock.now = null;
    const opened = await pool.query<{ opened_at: Date }>("select opened_at from users where id = $1", [a.id]);
    expect(opened.rows[0]?.opened_at.toISOString()).toBe("2026-12-16T15:00:00.000Z");
  });
});
