import { randomUUID } from "node:crypto";
import pg from "pg";
import { afterAll, beforeAll, beforeEach, describe, expect, it } from "vitest";
import { testAccounts, type TestAccounts } from "../support/accounts.js";
import { promiseHelpers, type Signed } from "../support/promises.js";

// Deleting, restoring and Recently deleted (specs/005-promises, "Deleting", decisions 4 and 20). Expected from the
// spec: only an open promise before its day; hidden everywhere; kept 30 days (wiped on the 31st); restored after its
// day as called off; deleting never takes back stars.
const pool = new pg.Pool({ connectionString: process.env.DATABASE_URL, max: 2 });
let accounts: TestAccounts;
const { call, signedUp, friend, make } = promiseHelpers(() => accounts);
const remove = (who: Signed, id: string) => call(who, "DELETE", `/v1/bubbles/${id}`);
const restore = (who: Signed, id: string) => call(who, "POST", `/v1/bubbles/${id}/restore`);
const recentlyDeleted = async (who: Signed) =>
  (await call(who, "GET", "/v1/recently-deleted")).json<{ promises: { id: string; deletedAt: string; wipedOn: string }[] }>().promises;
const onToday = async (who: Signed) =>
  (await call(who, "GET", "/v1/today")).json<{ days: { bubbles: { id: string }[] }[] }>().days.flatMap((d) => d.bubbles.map((b) => b.id));

// Thursday 10 December 2026, 10 am in Paris; Basketball with Sam is on Saturday the 12th.
const at = (day: string) => new Date(`${day}T09:00:00Z`);
let a: Signed;
let sam: string;
let basketball: string;

beforeAll(async () => {
  // Staging's, which reads pretend days (Next day), for the real-days test.
  accounts = await testAccounts(pool, { stagingRoutes: true });
});

beforeEach(async () => {
  accounts.clock.now = at("2026-12-10");
  a = await signedUp("Europe/Paris");
  sam = await friend(a, "Sam");
  basketball = (await make(a, { day: "2026-12-12", friendIds: [sam] })).json<{ id: string }>().id;
});

afterAll(async () => {
  await accounts.app.close();
  await pool.end();
});

describe("DELETE /v1/bubbles/:id and Recently deleted", () => {
  // Break: still on Today or changeable once deleted, the wrong wipe day, or a second delete failing.
  it("hides it everywhere and keeps it 30 days in Recently deleted", async () => {
    expect((await remove(a, basketball)).statusCode).toBe(204);
    expect(await onToday(a)).toEqual([]);
    expect((await call(a, "PATCH", `/v1/bubbles/${basketball}`, { text: "Hoops" })).statusCode).toBe(404);
    expect(await recentlyDeleted(a)).toEqual([
      expect.objectContaining({ id: basketball, deletedAt: "2026-12-10T09:00:00.000Z", wipedOn: "2027-01-10" }),
    ]);
    expect((await remove(a, basketball)).statusCode).toBe(204);
    // A resend of the make that made it doesn't bring it back as if live. Break: answering 200 with it.
    const resent = await call(a, "POST", "/v1/bubbles", { id: basketball, text: "Basketball", countsAs: "meet_up", day: "2026-12-12", friendIds: [sam] });
    expect(resent.statusCode).toBe(404);
  });

  // Break: deleting on its day (which would dodge a broken promise) or deleting one already kept.
  it("refuses one on its day, and one already kept", async () => {
    const coffee = (await make(a, { text: "Coffee", countsAs: "text", day: "2026-12-11", friendIds: [sam] })).json<{ id: string }>().id;
    await call(a, "POST", `/v1/bubbles/${coffee}/done`, { actionId: randomUUID() });
    expect((await remove(a, coffee)).json()).toEqual({ error: "not_open" });
    accounts.clock.now = at("2026-12-12");
    expect((await remove(a, basketball)).json()).toEqual({ error: "on_its_day" });
    accounts.clock.now = at("2026-12-13");
    expect((await remove(a, basketball)).json()).toEqual({ error: "in_check_in" });
  });

  // specs/020-offline, "Saving": deleted on the subway on Friday, sent on Saturday, its day, or on Sunday. Tapped on its
  // day it's still refused, and a clock set ahead counts as now. Break: judged by the day it arrives.
  it("judges one sent later by the day it was tapped", async () => {
    const sentLater = (tapped: string) => call(a, "DELETE", `/v1/bubbles/${basketball}?madeAt=${at(tapped).toISOString()}`);
    accounts.clock.now = at("2026-12-12");
    expect((await sentLater("2026-12-12")).json()).toEqual({ error: "on_its_day" });
    expect((await sentLater("2026-12-20")).json()).toEqual({ error: "on_its_day" });
    expect((await sentLater("2026-12-11")).statusCode).toBe(204);
    await restore(a, basketball);
    const lunch = (await make(a, { text: "Lunch", day: "2026-12-13", friendIds: [sam] })).json<{ id: string }>().id;
    accounts.clock.now = at("2026-12-14");
    expect((await call(a, "DELETE", `/v1/bubbles/${lunch}?madeAt=${at("2026-12-12").toISOString()}`)).statusCode).toBe(204);
    expect((await recentlyDeleted(a)).map((p) => p.id)).toEqual([lunch]);
  });

  // From /code-review: lunch with Sam and Priya, deleted on Friday with no connection; on its day another phone says you
  // did it with Sam. Break: the late delete taking Sam's answer out of the history with it.
  it("keeps one whose friend has an answer by the time a late delete arrives", async () => {
    const priya = await friend(a, "Priya");
    const lunch = (await make(a, { text: "Lunch", day: "2026-12-12", friendIds: [sam, priya] })).json<{ id: string }>().id;
    accounts.clock.now = at("2026-12-12");
    await call(a, "POST", `/v1/bubbles/${lunch}/done`, { actionId: randomUUID(), friendIds: [sam] });
    const late = await call(a, "DELETE", `/v1/bubbles/${lunch}?madeAt=${at("2026-12-11").toISOString()}`);
    expect(late.json()).toEqual({ error: "not_open" });
    expect(await recentlyDeleted(a)).toEqual([]);
  });

  // Break: not brought back, or brought back open after its day (it would break in the check-in).
  it("restores it, open before its day and called off after", async () => {
    await remove(a, basketball);
    expect((await restore(a, basketball)).json()).toMatchObject({ id: basketball, state: "open" });
    expect(await onToday(a)).toEqual([basketball]);
    expect((await restore(a, basketball)).json()).toMatchObject({ state: "open" });
    await remove(a, basketball);
    accounts.clock.now = at("2026-12-13");
    expect((await restore(a, basketball)).json()).toMatchObject({ state: "cancelled" });
    expect(await recentlyDeleted(a)).toEqual([]);
  });

  // Recently deleted counts real days, as the wipe does (specs/006-nudges, "Pretend days"), so a month of Next days
  // neither hides it nor stops Restore; its day has passed by then, so it comes back called off. Break: the list or
  // restore using the pretend today.
  it("counts real days, whatever Next day says", async () => {
    await remove(a, basketball);
    await pool.query("update users set days_ahead = 31 where id = $1", [a.id]);
    expect((await recentlyDeleted(a)).map((p) => p.id)).toEqual([basketball]);
    expect((await restore(a, basketball)).json()).toMatchObject({ id: basketball, state: "cancelled" });
  });

  // Spec: a wipe adds the rows' stars to users.stars_from_wiped first. Break: Delete now taking Sam's early keep back.
  it("keeps the stars of a part already kept when it's deleted now", async () => {
    const priya = await friend(a, "Priya");
    const lunch = (await make(a, { text: "Lunch", day: "2026-12-12", friendIds: [sam, priya] })).json<{ id: string }>().id;
    const actionId = randomUUID();
    const kept = await call(a, "POST", `/v1/bubbles/${lunch}/done`, { actionId, friendIds: [sam] });
    // Kept the day it was made: 40, no bonus.
    expect(kept.json()).toMatchObject({ starTotal: 100 + 40 });
    await remove(a, lunch);
    // A resend of that keep now finds it deleted. Break: answering 200 with it as if live.
    expect((await call(a, "POST", `/v1/bubbles/${lunch}/done`, { actionId, friendIds: [sam] })).statusCode).toBe(404);
    await call(a, "DELETE", `/v1/recently-deleted/bubbles/${lunch}`);
    // Coffee with Priya, not Sam: Sam's stars for today are already earned (F7, once per friend a day).
    const coffee = (await make(a, { text: "Coffee", countsAs: "text", day: "2026-12-10", friendIds: [priya] })).json<{ id: string }>().id;
    expect((await call(a, "POST", `/v1/bubbles/${coffee}/done`, { actionId: randomUUID() })).json()).toMatchObject({ starTotal: 100 + 40 + 10 });
  });

  // Break: Delete now leaving it, or deleting one not in Recently deleted.
  it("deletes it now, for good, only from Recently deleted", async () => {
    expect((await call(a, "DELETE", `/v1/recently-deleted/bubbles/${basketball}`)).statusCode).toBe(404);
    await remove(a, basketball);
    expect((await call(a, "DELETE", `/v1/recently-deleted/bubbles/${basketball}`)).statusCode).toBe(204);
    expect(await recentlyDeleted(a)).toEqual([]);
    expect((await restore(a, basketball)).statusCode).toBe(404);
  });

  // Deleting never takes back stars, and a deleted make-up lets the broken promise be made up again.
  it("leaves stars alone, and frees a broken promise its deleted make-up made up", async () => {
    const coffee = (await make(a, { text: "Coffee", countsAs: "text", day: "2026-12-11", friendIds: [sam] })).json<{ id: string }>().id;
    await call(a, "POST", `/v1/bubbles/${coffee}/done`, { actionId: randomUUID() });
    await remove(a, basketball);
    accounts.clock.now = at("2026-12-11");
    const tea = (await make(a, { text: "Tea", countsAs: "text", day: "2026-12-11", friendIds: [sam] })).json<{ id: string }>().id;
    // Coffee kept a day early (10, no bonus) and Tea (10): Basketball's delete took nothing.
    expect((await call(a, "POST", `/v1/bubbles/${tea}/done`, { actionId: randomUUID() })).json()).toMatchObject({ starTotal: 100 + 10 + 10 });
    const lunch = (await make(a, { text: "Lunch", countsAs: "text", day: "2026-12-11", friendIds: [sam] })).json<{ id: string }>().id;
    await call(a, "POST", `/v1/bubbles/${lunch}/call-off`, { actionId: randomUUID(), countsAsBroken: true });
    const madeUp = randomUUID();
    await call(a, "POST", `/v1/bubbles/${lunch}/new-day`, { id: madeUp, day: "2026-12-14" });
    expect((await remove(a, madeUp)).statusCode).toBe(204);
    expect((await call(a, "POST", `/v1/bubbles/${lunch}/new-day`, { id: randomUUID(), day: "2026-12-15" })).statusCode).toBe(201);
  });
});

// Spec F1: two accounts. Break: deleting, restoring or listing a bubble by id alone.
it("never lets B delete, restore, list or delete now A's promise", async () => {
  const b = await signedUp("Europe/Paris");
  expect((await remove(b, basketball)).statusCode).toBe(404);
  await remove(a, basketball);
  expect((await restore(b, basketball)).statusCode).toBe(404);
  expect(await recentlyDeleted(b)).toEqual([]);
  expect((await call(b, "DELETE", `/v1/recently-deleted/bubbles/${basketball}`)).statusCode).toBe(404);
  expect(await recentlyDeleted(a)).toHaveLength(1);
});
