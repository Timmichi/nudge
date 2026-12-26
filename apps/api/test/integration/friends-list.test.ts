import { randomUUID } from "node:crypto";
import pg from "pg";
import { afterAll, afterEach, beforeAll, describe, expect, it } from "vitest";
import { createFriendStore } from "../../src/modules/friends/friends.js";
import { makeDates } from "../../src/modules/regulars/dates.js";
import { testAccounts, type TestAccounts } from "../support/accounts.js";

// The Friends list (specs/008-stars-streak "The tag": far away first, then drifting, then whoever is due soonest), in
// the sections the app draws. The tests set last_caught_up_on and created_at in the database directly.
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

async function signedUp(timeZone: string): Promise<{ id: string; authorization: string }> {
  const account = await accounts.account();
  const headers = { authorization: account.authorization };
  await accounts.app.inject({ method: "PUT", url: "/v1/me", headers, payload: { timeZone } });
  return account;
}

async function friendOf(
  authorization: string,
  name: string | { firstName: string; lastName: string },
  rhythmDays: number | null,
  lastCaughtUpOn: string | null,
): Promise<void> {
  const names = typeof name === "string" ? { firstName: name } : name;
  const res = await accounts.app.inject({
    method: "POST",
    url: "/v1/friends",
    headers: { authorization },
    // Rhythm None is left out, as the app sends it.
    payload: rhythmDays === null ? names : { ...names, rhythmDays },
  });
  await pool.query("update friends set last_caught_up_on = $2, created_at = '2026-08-01T12:00:00Z' where id = $1", [
    res.json<{ id: string }>().id,
    lastCaughtUpOn,
  ]);
}

const list = (authorization: string) =>
  accounts.app.inject({ method: "GET", url: "/v1/friends", headers: { authorization } });
type Listed = {
  groups: {
    group: string;
    friends: {
      firstName: string;
      lastName: string | null;
      shortName: string;
      status: string;
      standing: object;
      pips: number;
    }[];
  }[];
};
const names = (body: Listed) => body.groups.map(({ group, friends }) => [group, friends.map((f) => f.firstName)]);

describe("the Friends list", () => {
  it("puts far away first, then drifting, then whoever is due soonest", async () => {
    // Sunday 6 December 2026, 10 am in Paris.
    accounts.clock.now = new Date("2026-12-06T09:00:00Z");
    const a = await signedUp("Europe/Paris");
    await friendOf(a.authorization, "Fay", 90, "2026-11-01");
    await friendOf(a.authorization, "Dee", 7, "2026-12-02");
    await friendOf(a.authorization, "Cy", 7, "2026-11-29");
    await friendOf(a.authorization, "Ben", 7, "2026-11-27");
    await friendOf(a.authorization, "Eve", null, "2026-09-01");
    await friendOf(a.authorization, "Ana", 7, "2026-11-20");

    const res = await list(a.authorization);
    expect(res.statusCode).toBe(200);
    const body = res.json<Listed>();
    expect(names(body)).toEqual([
      ["needs_you", ["Ana", "Ben", "Cy"]],
      ["this_week", ["Dee"]],
      ["everyone_else", ["Fay", "Eve"]],
      ["taking_a_break", []],
    ]);
    expect(body.groups[0]?.friends.map((f) => f.status)).toEqual([
      "Rhythm 9 days overdue",
      "Rhythm 2 days overdue",
      "Rhythm due today",
    ]);
    // Ana was due Nov 27, Ben Dec 4 and Cy is due today.
    expect(body.groups[0]?.friends.map((f) => [f.standing, f.pips])).toEqual([
      [{ tag: "far_away", daysLate: 9, dueOn: "2026-11-27" }, 1],
      [{ tag: "drifting", daysLate: 2, dueOn: "2026-12-04" }, 2],
      [{ tag: "due", daysLate: 0, dueOn: "2026-12-06" }, 5],
    ]);
  });

  // "On time" and stars for a friend's page. Every 7 days: texted Dec 1 and 8, due Dec 15, texted a day late. Dec 8 was
  // on time and Dec 15 wasn't; the texts are 10 stars each, and the 100 for a first friend is nobody's. Break: a late
  // catch-up counted twice, or stars that aren't Leo's.
  it("a friend's page has On time and the stars they brought", async () => {
    accounts.clock.now = new Date("2026-12-01T09:00:00Z");
    const a = await signedUp("Europe/Paris");
    await friendOf(a.authorization, "Leo", 7, null);
    const headers = { authorization: a.authorization };
    const leo = (await list(a.authorization)).json<{ groups: { friends: { id: string }[] }[] }>().groups[0]?.friends[0]?.id ?? "";
    for (const day of ["2026-12-01", "2026-12-08", "2026-12-16"]) {
      accounts.clock.now = new Date(`${day}T09:00:00Z`);
      const payload = { id: randomUUID(), countsAs: "text" };
      await accounts.app.inject({ method: "POST", url: `/v1/friends/${leo}/caught-up`, headers, payload });
    }
    const page = await accounts.app.inject({ method: "GET", url: `/v1/friends/${leo}`, headers });
    expect(page.json()).toMatchObject({
      standing: { tag: "caught_up", daysLate: 0, dueOn: "2026-12-23" },
      onTime: { good: 1, of: 2 },
      stars: 30,
    });
  });

  // Break: ordering ties by first name alone or the order added. Same group and same day: by first name, then last name
  // (specs/003-friends, "The API"), with no last name first.
  it("breaks ties by first name, then last name", async () => {
    accounts.clock.now = new Date("2026-12-06T09:00:00Z");
    const a = await signedUp("Europe/Paris");
    await friendOf(a.authorization, { firstName: "Sam", lastName: "Lee" }, null, null);
    await friendOf(a.authorization, "Zoe", null, null);
    await friendOf(a.authorization, { firstName: "Sam", lastName: "Kim" }, null, null);
    await friendOf(a.authorization, "Sam", null, null);
    await friendOf(a.authorization, "Ana", null, null);
    const body = (await list(a.authorization)).json<Listed>();
    expect(body.groups[2]?.friends.map((f) => [f.firstName, f.lastName, f.shortName])).toEqual([
      ["Ana", null, "Ana"],
      ["Sam", null, "Sam"],
      ["Sam", "Kim", "Sam K."],
      ["Sam", "Lee", "Sam L."],
      ["Zoe", null, "Zoe"],
    ]);
  });

  // Break: working "today" out in UTC. At 23:30 UTC it is already Monday in Tokyo, so Kai is due today, not tomorrow.
  it("works today out in your time zone", async () => {
    accounts.clock.now = new Date("2026-12-06T23:30:00Z");
    const a = await signedUp("Asia/Tokyo");
    await friendOf(a.authorization, "Kai", 7, "2026-11-30");
    const body = (await list(a.authorization)).json<Listed>();
    expect(body.groups[0]).toEqual({ group: "needs_you", friends: [expect.objectContaining({ status: "Rhythm due today" })] });
  });

  // Break: a list query by anything but your own user id would show account A's friends to account B.
  it("shows account B none of account A's friends", async () => {
    const a = await signedUp("Europe/Paris");
    const b = await signedUp("Europe/Paris");
    await friendOf(a.authorization, "Sam", 7, null);
    expect(names((await list(b.authorization)).json<Listed>())).toEqual([
      ["needs_you", []],
      ["this_week", []],
      ["everyone_else", []],
      ["taking_a_break", []],
    ]);
  });

  // Break: the query with no order, so friends come back however the database finds them. The chat sends friends in this
  // order (specs/010-nudge-agent, "The AI calls"), and a changed order also loses the saved part of its prompt.
  it("is read in the order friends were added, whatever changed since", async () => {
    const a = await signedUp("Europe/Paris");
    for (const name of ["Ana", "Ben", "Cy"]) await friendOf(a.authorization, name, null, null);
    const added = (name: string, at: string) =>
      pool.query("update friends set created_at = $3 where user_id = $1 and first_name = $2", [a.id, name, at]);
    await added("Cy", "2026-08-01T12:00:00Z");
    await added("Ana", "2026-08-02T12:00:00Z");
    await added("Ben", "2026-08-03T12:00:00Z");
    expect((await createFriendStore(pool, makeDates).list(a.id, "Europe/Paris")).map((f) => f.firstName)).toEqual(["Cy", "Ana", "Ben"]);
  });

  it("is 404 before the account exists", async () => {
    const a = await accounts.account();
    expect((await list(a.authorization)).statusCode).toBe(404);
  });
});
