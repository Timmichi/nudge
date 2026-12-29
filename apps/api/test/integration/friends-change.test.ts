import pg from "pg";
import { afterAll, afterEach, beforeAll, describe, expect, it } from "vitest";
import { testAccounts, type TestAccounts } from "../support/accounts.js";

// Changing and deleting a friend, end to end against the real database. Expected answers come from specs/003-friends
// ("The API", `friend_changes`) and nudge-rebuild-spec F2: only the fields sent change, a rhythm change is kept in the
// friend's history, changing the rhythm changes when it's due, and deleting takes the friend's whole history.
const pool = new pg.Pool({ connectionString: process.env.DATABASE_URL, max: 2 });
let accounts: TestAccounts;

beforeAll(async () => {
  accounts = await testAccounts(pool);
});

afterEach(() => {
  accounts.clock.now = null;
});

afterAll(async () => {
  await accounts.app.close();
  await pool.end();
});

type Friend = { id: string; firstName: string; rhythmDays: number | null; birthday: unknown; status: string };

async function signedUpWithSam(): Promise<{ authorization: string; sam: Friend }> {
  const account = await accounts.account();
  const headers = { authorization: account.authorization };
  await accounts.app.inject({ method: "PUT", url: "/v1/me", headers, payload: { timeZone: "Europe/Paris" } });
  const res = await accounts.app.inject({
    method: "POST",
    url: "/v1/friends",
    headers,
    payload: { firstName: "Sam", lastName: "Kim", contactId: "sam-contact", rhythmDays: 14, birthday: { month: 3, day: 14 } },
  });
  return { authorization: account.authorization, sam: res.json<Friend>() };
}
const change = (authorization: string, id: string, payload: object) =>
  accounts.app.inject({ method: "PATCH", url: `/v1/friends/${id}`, headers: { authorization }, payload });
const remove = (authorization: string, id: string) =>
  accounts.app.inject({ method: "DELETE", url: `/v1/friends/${id}`, headers: { authorization } });
const get = (authorization: string, id: string) =>
  accounts.app.inject({ method: "GET", url: `/v1/friends/${id}`, headers: { authorization } });
type Change = { kind: string; from_value: string | null; to_value: string | null };
const rhythmHistory = async (friendId: string): Promise<Change[]> =>
  (
    await pool.query<Change>("select kind, from_value, to_value from friend_changes where friend_id = $1 order by at", [
      friendId,
    ])
  ).rows;

describe("changing a friend", () => {
  it("changes only the rhythm, keeps the change in their history, and moves when it's due", async () => {
    accounts.clock.now = new Date("2026-12-06T09:00:00Z");
    const a = await signedUpWithSam();
    // Added before the catch-up (the clock starts at the later of the two); the database's own clock isn't the test's.
    await pool.query("update friends set last_caught_up_on = '2026-12-01', created_at = '2026-11-01T12:00:00Z' where id = $1", [
      a.sam.id,
    ]);

    const res = await change(a.authorization, a.sam.id, { rhythm: { days: 7 } });
    expect(res.statusCode).toBe(200);
    // Caught up Tuesday 1 December: every 2 weeks was due Dec 15. More often applies now (specs/006-nudges 5a), due on
    // the sooner of Dec 15 and today + a week: Sunday Dec 13.
    expect(res.json()).toMatchObject({
      firstName: "Sam",
      lastName: "Kim",
      rhythmDays: 7,
      birthday: { month: 3, day: 14, year: null },
      status: "Rhythm due Dec 13",
      rhythmDueOn: "2026-12-13",
    });
    expect(await rhythmHistory(a.sam.id)).toEqual([{ kind: "rhythm", from_value: "14", to_value: "7" }]);
  });

  it("makes the rhythm None with rhythm {}, kept in the history as empty", async () => {
    const a = await signedUpWithSam();
    const res = await change(a.authorization, a.sam.id, { rhythm: {} });
    expect(res.json()).toMatchObject({ rhythmDays: null, status: "No rhythm" });
    expect(await rhythmHistory(a.sam.id)).toEqual([{ kind: "rhythm", from_value: "14", to_value: null }]);
  });

  // Break: logging every PATCH, so a rename or a rhythm saved unchanged fills the history with changes that weren't.
  it("logs nothing when the rhythm didn't change", async () => {
    const a = await signedUpWithSam();
    const renamed = await change(a.authorization, a.sam.id, { firstName: "Samuel" });
    expect(renamed.json()).toMatchObject({ firstName: "Samuel", lastName: "Kim", rhythmDays: 14 });
    await change(a.authorization, a.sam.id, { rhythm: { days: 14 } });
    expect(await rhythmHistory(a.sam.id)).toEqual([]);
  });

  // Break: a PATCH that sets name parts it wasn't sent, or ignores remove, so a name part or the contact link can never
  // be cleared (requests never send null, so remove is the only way).
  it("sets a middle name and changes the last name, leaving the rest", async () => {
    const a = await signedUpWithSam();
    const res = await change(a.authorization, a.sam.id, { middleName: "Lee", lastName: "Park" });
    expect(res.statusCode).toBe(200);
    expect(res.json()).toMatchObject({ firstName: "Sam", middleName: "Lee", lastName: "Park", contactId: "sam-contact" });
  });

  it("clears the last name and the contact link with remove, leaving the rest", async () => {
    const a = await signedUpWithSam();
    await change(a.authorization, a.sam.id, { middleName: "Lee" });
    const res = await change(a.authorization, a.sam.id, { remove: ["lastName", "contactId"] });
    expect(res.statusCode).toBe(200);
    expect(res.json()).toMatchObject({ firstName: "Sam", middleName: "Lee", lastName: null, contactId: null });
    const cleared = await change(a.authorization, a.sam.id, { remove: ["middleName"] });
    expect(cleared.json()).toMatchObject({ firstName: "Sam", middleName: null, lastName: null, rhythmDays: 14 });
  });

  it("removes the birthday with removeBirthday", async () => {
    const a = await signedUpWithSam();
    expect((await change(a.authorization, a.sam.id, { removeBirthday: true })).json()).toMatchObject({ birthday: null });
  });

  // Break: PATCH ignoring pronouns or its remove, so a pick can't be changed or cleared; changing the name with it; or
  // logging it, when a pronouns fix is a correction like a name (specs/003-friends, "Pronouns").
  it("sets, changes and clears the pronouns, leaving the rest, with nothing in their history", async () => {
    const a = await signedUpWithSam();
    expect(a.sam).toMatchObject({ pronouns: null });
    for (const pronouns of ["he", "they"]) {
      const res = await change(a.authorization, a.sam.id, { pronouns });
      expect(res.statusCode).toBe(200);
      expect(res.json()).toEqual({ ...a.sam, pronouns });
    }
    await change(a.authorization, a.sam.id, { firstName: "Samuel" });
    expect((await get(a.authorization, a.sam.id)).json()).toMatchObject({ firstName: "Samuel", pronouns: "they" });
    const cleared = await change(a.authorization, a.sam.id, { remove: ["pronouns"] });
    expect(cleared.statusCode).toBe(200);
    expect(cleared.json()).toMatchObject({ firstName: "Samuel", lastName: "Kim", pronouns: null });
    expect((await get(a.authorization, a.sam.id)).json()).toMatchObject({ pronouns: null });
    expect(await rhythmHistory(a.sam.id)).toEqual([]);
  });

  // Break: PATCH ignoring what you'd like with them, or an empty list not clearing it (specs/019-first-setup).
  it("changes and clears what you'd like with them, leaving the rest", async () => {
    const a = await signedUpWithSam();
    for (const hopes of [["steady"], []]) {
      expect((await change(a.authorization, a.sam.id, { hopes })).json()).toEqual({ ...a.sam, hopes });
      expect((await get(a.authorization, a.sam.id)).json()).toMatchObject({ hopes });
    }
  });

  it.each([
    ["pronouns that aren't one of the three", { pronouns: "her" }, "bad_request"],
    ["pronouns sent as null (remove clears them)", { pronouns: null }, "bad_request"],
    ["pronouns set and removed at once", { pronouns: "she", remove: ["pronouns"] }, "bad_request"],
    ["a blank first name", { firstName: " " }, "bad_request"],
    ["a 61-character last name", { lastName: "a".repeat(61) }, "bad_request"],
    ["a last name sent as null (remove clears it)", { lastName: null }, "bad_request"],
    ["removing the first name", { remove: ["firstName"] }, "bad_request"],
    ["a last name set and removed at once", { lastName: "Park", remove: ["lastName"] }, "bad_request"],
    ["a rhythm of 0 days", { rhythm: { days: 0 } }, "bad_request"],
    ["a rhythm sent as null (rhythm {} is None)", { rhythm: null }, "bad_request"],
    ["a birthday set and removed at once", { birthday: { month: 1, day: 2 }, removeBirthday: true }, "bad_request"],
    ["February 30", { birthday: { month: 2, day: 30 } }, "bad_birthday"],
  ])("refuses %s, and changes nothing", async (_case, payload, error) => {
    const a = await signedUpWithSam();
    const res = await change(a.authorization, a.sam.id, payload);
    expect(res.statusCode).toBe(400);
    expect(res.json()).toEqual({ error });
    expect((await get(a.authorization, a.sam.id)).json()).toEqual(a.sam);
  });

  // Break: an update by friend id alone would let account B rename or delete account A's friend.
  it("is 404 for account B changing or deleting account A's friend, which stays as it was", async () => {
    const a = await signedUpWithSam();
    const b = await signedUpWithSam();
    expect((await change(b.authorization, a.sam.id, { firstName: "Mallory" })).statusCode).toBe(404);
    expect((await change(b.authorization, a.sam.id, { remove: ["lastName", "contactId"] })).statusCode).toBe(404);
    expect((await change(b.authorization, a.sam.id, { pronouns: "he" })).statusCode).toBe(404);
    expect((await remove(b.authorization, a.sam.id)).statusCode).toBe(404);
    expect((await get(a.authorization, a.sam.id)).json()).toEqual(a.sam);
  });
});
