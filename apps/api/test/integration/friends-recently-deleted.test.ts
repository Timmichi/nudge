import { randomUUID } from "node:crypto";
import pg from "pg";
import { afterAll, beforeAll, beforeEach, describe, expect, it } from "vitest";
import { wipeRecentlyDeleted } from "../../src/modules/promises/wipe.js";
import { testAccounts, type TestAccounts } from "../support/accounts.js";
import { promiseHelpers, type Signed } from "../support/promises.js";

// Deleted friends in Recently deleted (specs/005-promises, "F2 follow-up" and "Deleting"; specs/003-friends, question
// H). Expected from the spec: listed with when they were deleted and their wipe day; kept 30 days, wiped on the 31st
// by your own date, or at once with Delete now; a wipe adds what their rows earned to your total first, so deleting
// never takes back stars; a promise also with Leo stays for Leo.
const pool = new pg.Pool({ connectionString: process.env.DATABASE_URL, max: 2 });
let accounts: TestAccounts;
const { call, signedUp, friend, make } = promiseHelpers(() => accounts);
const deletedFriends = async (who: Signed) =>
  (await call(who, "GET", "/v1/recently-deleted")).json<{ friends: { id: string }[] }>().friends;
const deleteNow = (who: Signed, id: string) => call(who, "DELETE", `/v1/recently-deleted/friends/${id}`);
const textWith = (who: Signed, id: string) => call(who, "POST", `/v1/friends/${id}/caught-up`, { id: randomUUID(), countsAs: "text" });

// Thursday 10 December 2026, 10 am in Paris.
const thursday = new Date("2026-12-10T09:00:00Z");
let a: Signed;
let sam: string;
let leo: string;

beforeAll(async () => {
  // Staging's, which reads pretend days (Next day), for the real-days test.
  accounts = await testAccounts(pool, { stagingRoutes: true });
});

beforeEach(async () => {
  accounts.clock.now = thursday;
  a = await signedUp("Europe/Paris");
  sam = await friend(a, "Sam");
  leo = await friend(a, "Leo");
});

afterAll(async () => {
  await accounts.app.close();
  await pool.end();
});

describe("GET /v1/recently-deleted", () => {
  // Break: friends not deleted listed, the wrong order or wipe day, or one listed on their wipe day before the job runs.
  it("lists deleted friends, newest first, with their wipe day, until it comes", async () => {
    await call(a, "DELETE", `/v1/friends/${sam}`);
    accounts.clock.now = new Date("2026-12-11T09:00:00Z");
    await call(a, "DELETE", `/v1/friends/${leo}`);
    expect(await deletedFriends(a)).toEqual([
      expect.objectContaining({ id: leo, firstName: "Leo", deletedAt: "2026-12-11T09:00:00.000Z", wipedOn: "2027-01-11" }),
      expect.objectContaining({ id: sam, firstName: "Sam", deletedAt: "2026-12-10T09:00:00.000Z", wipedOn: "2027-01-10" }),
    ]);
    accounts.clock.now = new Date("2027-01-10T02:30:00Z"); // Jan 10, 3:30 am in Paris: Sam's day 31
    expect((await deletedFriends(a)).map((f) => f.id)).toEqual([leo]);
    await call(a, "POST", `/v1/friends/${leo}/restore`);
    expect(await deletedFriends(a)).toEqual([]);
  });
});

describe("Recently deleted and Next day", () => {
  // It counts real days, as the wipe does (specs/006-nudges, "Pretend days"): a month of Next days neither hides Sam,
  // nor stops adding him again from offering him back, nor stops Restore. Break: any of the three using the pretend
  // today.
  it("counts real days, whatever Next day says", async () => {
    await call(a, "DELETE", `/v1/friends/${sam}`);
    await pool.query("update users set days_ahead = 31 where id = $1", [a.id]);
    expect((await deletedFriends(a)).map((f) => f.id)).toEqual([sam]);
    expect((await call(a, "POST", "/v1/friends", { firstName: "Sam" })).json()).toEqual({ error: "in_recently_deleted", id: sam });
    expect((await call(a, "POST", `/v1/friends/${sam}/restore`)).statusCode).toBe(200);
  });
});

describe("DELETE /v1/recently-deleted/friends/:id", () => {
  // Break: Delete now taking back Sam's stars, taking Leo's part of Lunch with him, leaving Sam restorable, or
  // deleting a friend who isn't in Recently deleted.
  it("deletes them for good, keeps their stars and leaves Leo's part", async () => {
    const lunch = (await make(a, { text: "Lunch", day: "2026-12-10", friendIds: [sam, leo] })).json<{ id: string }>().id;
    await call(a, "POST", `/v1/bubbles/${lunch}/done`, { actionId: randomUUID(), friendIds: [sam] }); // meet up: 40
    expect((await deleteNow(a, sam)).statusCode).toBe(404);
    await call(a, "DELETE", `/v1/friends/${sam}`);
    expect((await deleteNow(a, sam)).statusCode).toBe(204);

    expect(await deletedFriends(a)).toEqual([]);
    expect((await call(a, "POST", `/v1/friends/${sam}/restore`)).statusCode).toBe(404);
    expect((await deleteNow(a, sam)).statusCode).toBe(404);
    const keptWithLeo = await call(a, "POST", `/v1/bubbles/${lunch}/done`, { actionId: randomUUID() });
    expect(keptWithLeo.json()).toMatchObject({ bubble: { friends: [{ id: leo }] }, starTotal: 100 + 80 });
  });

  // Break: deleting by friend id alone, so account B could wipe account A's friend.
  it("is 404 for another account, which doesn't see your deleted friends either", async () => {
    await call(a, "DELETE", `/v1/friends/${sam}`);
    const b = await signedUp("Europe/Paris");
    expect((await deleteNow(b, sam)).statusCode).toBe(404);
    expect(await deletedFriends(b)).toEqual([]);
    expect((await deletedFriends(a)).map((f) => f.id)).toEqual([sam]);
  });
});

describe("the wipe of deleted friends", () => {
  // Deleted on Thursday Dec 10 at 09:00 UTC: 10 am in Paris, 11 pm in Kiritimati (UTC+14).
  async function deletedThursday(timeZone: string): Promise<{ who: Signed; deleted: string; kept: string }> {
    accounts.clock.now = thursday;
    const who = await signedUp(timeZone);
    const [deleted, kept] = [await friend(who, "Sam"), await friend(who, "Leo")];
    await textWith(who, deleted); // 10 stars
    await call(who, "DELETE", `/v1/friends/${deleted}`);
    return { who, deleted, kept };
  }

  // Break: wiping on day 30, keeping past day 31, using UTC dates, wiping friends not deleted, one unknown time zone
  // failing everyone's wipe, or the wipe taking back stars.
  it("wipes on day 31 and not day 30, by each person's date, and keeps their stars", async () => {
    const paris = await deletedThursday("Europe/Paris");
    const kiritimati = await deletedThursday("Pacific/Kiritimati");
    const unknown = await deletedThursday("Europe/Paris");
    await pool.query("update users set time_zone = 'Atlantis/Lost' where id = $1", [unknown.who.id]);
    // Read back on Jan 9, day 30 everywhere, so what's gone was wiped by the job, not hidden by its wipe day.
    accounts.clock.now = new Date("2027-01-09T09:00:00Z");
    const listed = async (who: Signed) => (await deletedFriends(who)).map((f) => f.id);

    // Jan 9 at 09:00 UTC: day 30 in Paris (Jan 9) and Kiritimati (Jan 9, 11 pm).
    await wipeRecentlyDeleted(pool, new Date("2027-01-09T09:00:00Z"));
    expect([await listed(paris.who), await listed(kiritimati.who)]).toEqual([[paris.deleted], [kiritimati.deleted]]);

    // 12:30 UTC: 2:30 am on Jan 10 in Kiritimati, still Jan 9's day there (the day ends at 3 AM).
    await wipeRecentlyDeleted(pool, new Date("2027-01-09T12:30:00Z"));
    expect(await listed(kiritimati.who)).toEqual([kiritimati.deleted]);

    // 13:30 UTC: Jan 10 has begun in Kiritimati (3:30 am), day 31 there; still Jan 9 in Paris.
    await wipeRecentlyDeleted(pool, new Date("2027-01-09T13:30:00Z"));
    expect([await listed(paris.who), await listed(kiritimati.who)]).toEqual([[paris.deleted], []]);

    // Jan 10 at 09:00 UTC: day 31 in Paris.
    await wipeRecentlyDeleted(pool, new Date("2027-01-10T09:00:00Z"));
    expect(await listed(paris.who)).toEqual([]);
    expect((await call(paris.who, "GET", `/v1/friends/${paris.kept}`)).statusCode).toBe(200);
    expect((await textWith(paris.who, paris.kept)).json()).toMatchObject({ starTotal: 100 + 20 });
  });
});
