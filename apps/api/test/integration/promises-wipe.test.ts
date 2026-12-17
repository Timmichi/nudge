import { randomUUID } from "node:crypto";
import pg from "pg";
import { afterAll, beforeAll, describe, expect, it } from "vitest";
import { wipeRecentlyDeleted } from "../../src/modules/promises/wipe.js";
import { testAccounts, type TestAccounts } from "../support/accounts.js";
import { promiseHelpers, type Signed } from "../support/promises.js";

// The nightly wipe (specs/005-promises, "Deleting"): a promise waits 30 days in Recently deleted, so one deleted on
// Dec 10 can still be restored on Jan 9 (day 30) and is gone on Jan 10 (day 31), by your own date.
const pool = new pg.Pool({ connectionString: process.env.DATABASE_URL, max: 2 });
let accounts: TestAccounts;
const { call, signedUp, friend, make } = promiseHelpers(() => accounts);
const deletedIds = async (who: Signed) =>
  (await call(who, "GET", "/v1/recently-deleted")).json<{ promises: { id: string }[] }>().promises.map((p) => p.id);

beforeAll(async () => {
  accounts = await testAccounts(pool);
});

afterAll(async () => {
  await accounts.app.close();
  await pool.end();
});

// Deleted on Thursday Dec 10 at 09:00 UTC: 10 am in Paris, 11 pm in Kiritimati (UTC+14), 10 pm the night before in
// Pago Pago (UTC-11, Dec 9).
async function deletedThursday(timeZone: string): Promise<{ who: Signed; deleted: string; kept: string }> {
  accounts.clock.now = new Date("2026-12-08T09:00:00Z");
  const who = await signedUp(timeZone);
  const deleted = (await make(who, { day: "2026-12-20", friendIds: [] })).json<{ id: string }>().id;
  const kept = (await make(who, { day: "2026-12-21", friendIds: [] })).json<{ id: string }>().id;
  accounts.clock.now = new Date("2026-12-10T09:00:00Z");
  await call(who, "DELETE", `/v1/bubbles/${deleted}`);
  return { who, deleted, kept };
}

describe("the wipe of Recently deleted", () => {
  // Break: a promise listed or restorable on its wipe day because the hourly job hasn't run yet.
  it("is gone from Recently deleted on its wipe day, before the job runs", async () => {
    const paris = await deletedThursday("Europe/Paris");
    accounts.clock.now = new Date("2027-01-10T01:30:00Z"); // Jan 10, 2:30 am in Paris: still Jan 9, day 30
    expect(await deletedIds(paris.who)).toEqual([paris.deleted]);
    accounts.clock.now = new Date("2027-01-10T02:30:00Z"); // Jan 10, 3:30 am: day 31
    expect(await deletedIds(paris.who)).toEqual([]);
    expect((await call(paris.who, "POST", `/v1/bubbles/${paris.deleted}/restore`)).statusCode).toBe(404);
  });

  // Spec: a wipe adds the rows' stars to users.stars_from_wiped first. Break: the wipe taking Sam's kept part away.
  it("keeps the stars of what it wipes", async () => {
    accounts.clock.now = new Date("2026-12-10T09:00:00Z");
    const who = await signedUp("Europe/Paris");
    const [sam, priya] = [await friend(who, "Sam"), await friend(who, "Priya")];
    const lunch = (await make(who, { text: "Lunch", day: "2026-12-12", friendIds: [sam, priya] })).json<{ id: string }>().id;
    await call(who, "POST", `/v1/bubbles/${lunch}/done`, { actionId: randomUUID(), friendIds: [sam] });
    await call(who, "DELETE", `/v1/bubbles/${lunch}`);
    await wipeRecentlyDeleted(pool, new Date("2027-01-11T09:00:00Z"));
    // Coffee with Priya, not Sam: Sam's stars for today are already earned (F7, once per friend a day). Sam's Lunch,
    // kept early: 80, no bonus (Tim, 2026-12-16).
    const coffee = (await make(who, { text: "Coffee", countsAs: "text", day: "2026-12-10", friendIds: [priya] })).json<{ id: string }>().id;
    expect((await call(who, "POST", `/v1/bubbles/${coffee}/done`, { actionId: randomUUID() })).json()).toMatchObject({ starTotal: 90 });
  });

  // Break: wiping on day 30 (a day early), keeping past day 31, using UTC dates, or wiping promises not deleted.
  it("wipes on day 31 and not day 30, by each person's date", async () => {
    const paris = await deletedThursday("Europe/Paris");
    const kiritimati = await deletedThursday("Pacific/Kiritimati");
    const pagoPago = await deletedThursday("Pacific/Pago_Pago");
    // A zone Node knows and this Postgres doesn't must not stop everyone else's wipe. Break: one bad zone failing it all.
    const unknown = await deletedThursday("Europe/Paris");
    await pool.query("update users set time_zone = 'Atlantis/Lost' where id = $1", [unknown.who.id]);

    // Jan 9 at 09:00 UTC: day 30 everywhere: Paris (Jan 9), Kiritimati (Jan 9, 11 pm) and Pago Pago (Jan 8, 10 pm,
    // deleted Dec 9).
    await wipeRecentlyDeleted(pool, new Date("2027-01-09T09:00:00Z"));
    expect(await deletedIds(paris.who)).toEqual([paris.deleted]);
    expect(await deletedIds(kiritimati.who)).toEqual([kiritimati.deleted]);
    expect(await deletedIds(pagoPago.who)).toEqual([pagoPago.deleted]);

    // 12:30 UTC: 2:30 am on Jan 10 in Kiritimati, still Jan 9's day there (the day ends at 3 AM).
    await wipeRecentlyDeleted(pool, new Date("2027-01-09T12:30:00Z"));
    expect(await deletedIds(kiritimati.who)).toEqual([kiritimati.deleted]);

    // 13:30 UTC: Jan 10 has begun in Kiritimati (3:30 am), day 31 there; still Jan 9 in Paris.
    await wipeRecentlyDeleted(pool, new Date("2027-01-09T13:30:00Z"));
    expect(await deletedIds(kiritimati.who)).toEqual([]);
    expect(await deletedIds(paris.who)).toEqual([paris.deleted]);

    // Jan 10 at 09:00 UTC: day 31 in Paris (Jan 10) and Pago Pago (Jan 9, 10 pm).
    await wipeRecentlyDeleted(pool, new Date("2027-01-10T09:00:00Z"));
    expect([await deletedIds(paris.who), await deletedIds(pagoPago.who)]).toEqual([[], []]);
    // A promise never deleted stays.
    expect((await call(paris.who, "PATCH", `/v1/bubbles/${paris.kept}`, {})).statusCode).toBe(200);
  });

  // Spec F11, 11: "A deleted reminder waits 30 days in Settings › Recently deleted, like a promise." Break: reminders
  // left out of the wipe, so they stay forever, or wiped early.
  it("wipes a reminder on day 31, like a promise", async () => {
    accounts.clock.now = new Date("2026-12-08T09:00:00Z");
    const who = await signedUp("Europe/Paris");
    const made = await call(who, "POST", "/v1/reminders", { actionId: randomUUID(), what: "Pick up Sam's jersey" });
    const id = made.json<{ id: string }>().id;
    accounts.clock.now = new Date("2026-12-10T09:00:00Z");
    await call(who, "DELETE", `/v1/reminders/${id}`);
    const left = async () => (await pool.query("select id from reminders where id = $1", [id])).rowCount;
    await wipeRecentlyDeleted(pool, new Date("2027-01-09T09:00:00Z"));
    expect(await left()).toBe(1);
    await wipeRecentlyDeleted(pool, new Date("2027-01-10T09:00:00Z"));
    expect(await left()).toBe(0);
  });
});
