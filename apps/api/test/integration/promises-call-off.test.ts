import { randomUUID } from "node:crypto";
import pg from "pg";
import { afterAll, beforeAll, beforeEach, describe, expect, it } from "vitest";
import { testAccounts, type TestAccounts } from "../support/accounts.js";
import { promiseHelpers, type Signed } from "../support/promises.js";

// POST /v1/bubbles/:id/call-off and /friend-cancelled (specs/005-promises, the state table). Expected from the spec:
// before its day cancelled at no cost, on its day missed and only when the app said so, "Sam cancelled" only on its day
// and only Sam's part.
const pool = new pg.Pool({ connectionString: process.env.DATABASE_URL, max: 2 });
let accounts: TestAccounts;
const { call, signedUp, friend, make } = promiseHelpers(() => accounts);
// A call-off with a fresh action id unless the body gives one (a resend).
const callOff = (who: Signed, id: string, body: object = {}) =>
  call(who, "POST", `/v1/bubbles/${id}/call-off`, { actionId: randomUUID(), ...body });
const cancelledBy = (who: Signed, id: string, friendId: string) =>
  call(who, "POST", `/v1/bubbles/${id}/friend-cancelled`, { friendId });

// Los Angeles (UTC-8). Thursday 10 December 2026, 10 am there; Basketball with Sam and Priya is on Saturday the 12th.
const la = (local: string) => new Date(new Date(`${local}Z`).getTime() + 8 * 3600_000);
let a: Signed;
let sam: string;
let priya: string;
let basketball: string;

beforeAll(async () => {
  accounts = await testAccounts(pool);
});

beforeEach(async () => {
  accounts.clock.now = la("2026-12-10T10:00:00");
  a = await signedUp("America/Los_Angeles");
  sam = await friend(a, "Sam");
  priya = await friend(a, "Priya");
  basketball = (await make(a, { day: "2026-12-12", friendIds: [sam, priya] })).json<{ id: string }>().id;
});

afterAll(async () => {
  await accounts.app.close();
  await pool.end();
});

describe("POST /v1/bubbles/:id/call-off", () => {
  // Break: a call-off before its day that breaks the promise, no changeId, a resend doing anything, or Undo missing it.
  it("is free before its day, the same when resent, and undoable", async () => {
    const actionId = randomUUID();
    const off = await callOff(a, basketball, { actionId });
    expect(off.json()).toMatchObject({ bubble: { state: "cancelled", friends: [{ state: "cancelled" }, { state: "cancelled" }] } });
    expect((await callOff(a, basketball, { actionId })).json()).toEqual(off.json());
    const changeId = off.json<{ changeId: string }>().changeId;
    const undone = await call(a, "POST", `/v1/bubbles/${basketball}/undo`, { changeId });
    expect(undone.json()).toMatchObject({ state: "open", friends: [{ state: "open" }, { state: "open" }] });
  });

  // The guard at the start of its day (3 AM), in your time zone. Break: "today" in UTC, the day starting at midnight,
  // or breaking it without the app asking first.
  it("asks first once it's its day: 2:59 AM is still the night before and free, 3 AM breaks it", async () => {
    accounts.clock.now = la("2026-12-12T02:59:00");
    const coffee = (await make(a, { text: "Coffee", countsAs: "text", day: "2026-12-12", friendIds: [sam] })).json<{ id: string }>().id;
    expect((await callOff(a, coffee)).json()).toMatchObject({ bubble: { state: "cancelled" } });
    accounts.clock.now = la("2026-12-12T03:00:00");
    expect((await callOff(a, basketball)).json()).toEqual({ error: "would_break" });
    expect((await callOff(a, basketball, { countsAsBroken: true })).json()).toMatchObject({ bubble: { state: "missed" } });
  });

  // Break: keeping a kept promise off, or breaking one from an earlier day before the check-in asks about it.
  it("refuses one already kept, and one from an earlier day", async () => {
    const coffee = (await make(a, { text: "Coffee", countsAs: "text", day: "2026-12-11", friendIds: [sam] })).json<{ id: string }>().id;
    await call(a, "POST", `/v1/bubbles/${basketball}/done`, { actionId: randomUUID() });
    expect((await callOff(a, basketball)).json()).toEqual({ error: "not_open" });
    accounts.clock.now = la("2026-12-12T03:00:30");
    expect((await callOff(a, coffee, { countsAsBroken: true })).json()).toEqual({ error: "in_check_in" });
  });
});

describe("POST /v1/bubbles/:id/call-off with friendIds", () => {
  // Spec: "Done and call-off change all your open rows, or only friendIds when sent". Break: friendIds ignored (both
  // called off), or a friend not on it answered 409 instead of 404.
  it("calls off only the friends named", async () => {
    expect((await callOff(a, basketball, { friendIds: [await friend(a, "Leo")] })).statusCode).toBe(404);
    expect((await callOff(a, basketball, { friendIds: [priya] })).json()).toMatchObject({
      bubble: { state: "open", friends: [{ id: sam, state: "open" }, { id: priya, state: "cancelled" }] },
    });
  });
});

describe("POST /v1/bubbles/:id/friend-cancelled", () => {
  // Break: Sam cancelling taking Priya's part too, working before its day, or counting against you.
  it("takes only Sam's part, only on its day", async () => {
    expect((await cancelledBy(a, basketball, sam)).json()).toEqual({ error: "not_its_day" });
    accounts.clock.now = la("2026-12-12T09:00:00");
    const cancelled = await cancelledBy(a, basketball, sam);
    expect(cancelled.json()).toMatchObject({
      state: "open",
      friends: [{ id: sam, state: "friend_cancelled" }, { id: priya, state: "open" }],
    });
    expect((await cancelledBy(a, basketball, sam.toUpperCase())).json()).toEqual(cancelled.json());
    const someoneElse = await friend(a, "Leo");
    expect((await cancelledBy(a, basketball, someoneElse)).json()).toEqual({ error: "no_friend" });
  });

  // Break: "Sam cancelled" not seen as a change, so Undo of an earlier move jumps over it; or a resend after the day
  // ends (3 AM) refused.
  it("stops an earlier move being undone over it, and answers a resend after the day ends", async () => {
    accounts.clock.now = la("2026-12-12T02:59:58");
    const coffee = (await make(a, { text: "Coffee", countsAs: "text", day: "2026-12-13", friendIds: [sam] })).json<{ id: string }>().id;
    const moved = (await call(a, "PATCH", `/v1/bubbles/${coffee}`, { day: "2026-12-12", actionId: randomUUID() })).json<{ changeId: string }>().changeId;
    accounts.clock.now = la("2026-12-12T03:00:02");
    await cancelledBy(a, coffee, sam);
    accounts.clock.now = la("2026-12-12T03:00:06");
    expect((await call(a, "POST", `/v1/bubbles/${coffee}/undo`, { changeId: moved })).json()).toEqual({ error: "too_late" });
    accounts.clock.now = la("2026-12-13T03:00:01");
    expect((await cancelledBy(a, coffee, sam)).json()).toMatchObject({ friends: [{ state: "friend_cancelled" }] });
  });


  // Break: "… cancelled" offered on a promise to yourself, which has no friend (spec F4).
  it("has no friend to cancel on a promise to yourself", async () => {
    accounts.clock.now = la("2026-12-12T09:00:00");
    const run = (await make(a, { text: "Run", countsAs: "play", day: "2026-12-12", friendIds: [] })).json<{ id: string }>().id;
    expect((await cancelledBy(a, run, sam)).json()).toEqual({ error: "no_friend" });
  });
});

// Spec F1: two accounts. Break: calling off or cancelling a bubble by id alone.
it("never lets B call off A's promise or cancel for A's friend", async () => {
  const b = await signedUp("America/Los_Angeles");
  expect((await callOff(b, basketball)).statusCode).toBe(404);
  accounts.clock.now = la("2026-12-12T09:00:00");
  expect((await cancelledBy(b, basketball, sam)).statusCode).toBe(404);
  expect((await call(a, "PATCH", `/v1/bubbles/${basketball}`, {})).json()).toMatchObject({ bubble: { state: "open" } });
});
