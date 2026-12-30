import pg from "pg";
import { afterAll, beforeAll, describe, expect, it } from "vitest";
import { testAccounts, type TestAccounts } from "../support/accounts.js";

// Adding and reading friends, end to end against the real database. Expected answers come from specs/003-friends
// ("The tables", "The API", "Names and contact photo") and nudge-rebuild-spec F2: only a first name is needed, a new
// friend starts caught up (specs/008-stars-streak), and someone else's friend id is 404.
const pool = new pg.Pool({ connectionString: process.env.DATABASE_URL, max: 2 });
let accounts: TestAccounts;

beforeAll(async () => {
  accounts = await testAccounts(pool);
});

afterAll(async () => {
  await accounts.app.close();
  await pool.end();
});

// A signed-in account that has made its account row, as the app does on opening.
async function signedUp(): Promise<{ id: string; authorization: string }> {
  const account = await accounts.account();
  const headers = { authorization: account.authorization };
  await accounts.app.inject({ method: "PUT", url: "/v1/me", headers, payload: { timeZone: "Europe/Paris" } });
  return account;
}
const add = (authorization: string, payload: object) =>
  accounts.app.inject({ method: "POST", url: "/v1/friends", headers: { authorization }, payload });
const get = (authorization: string, id: string) =>
  accounts.app.inject({ method: "GET", url: `/v1/friends/${id}`, headers: { authorization } });

describe("adding a friend", () => {
  it("needs only a first name, starts caught up with rhythm None, and reads back the same", async () => {
    const a = await signedUp();
    const res = await add(a.authorization, { firstName: "Sam" });
    expect(res.statusCode).toBe(201);
    const sam = res.json<{ id: string }>();
    expect(sam).toEqual({
      id: sam.id,
      firstName: "Sam",
      middleName: null,
      lastName: null,
      shortName: "Sam",
      contactId: null,
      rhythmDays: null,
      birthday: null,
      pronouns: null,
      hopes: [],
      // What the app from before the tag draws for Caught up.
      pips: 5,
      standing: { tag: "caught_up", daysLate: 0, dueOn: null },
      onTime: { good: 0, of: 0 },
      stars: 0,
      lastCaughtUpOn: null,
      onBreak: null,
      status: "No rhythm",
      nudgesADay: 1,
      birthdayNudges: true,
      rhythmDueOn: null,
      nextRhythm: null,
    });
    expect((await get(a.authorization, sam.id)).json()).toEqual(sam);
  });

  it("keeps a rhythm and a birthday with no year", async () => {
    const a = await signedUp();
    const res = await add(a.authorization, { firstName: "  Priya ", rhythmDays: 14, birthday: { month: 2, day: 29 } });
    expect(res.statusCode).toBe(201);
    const priya = res.json<{ id: string }>();
    expect(priya).toMatchObject({ firstName: "Priya", rhythmDays: 14, birthday: { month: 2, day: 29, year: null } });
    expect((await get(a.authorization, priya.id)).json()).toEqual(priya);
  });

  // Break: POST dropping what you'd like with them (specs/019-first-setup, "What gets saved"), or GET not answering it.
  it("keeps what you'd like with them", async () => {
    const a = await signedUp();
    const leo = await add(a.authorization, { firstName: "Leo", hopes: ["closer", "gentle"] });
    expect(leo.statusCode).toBe(201);
    expect((await get(a.authorization, leo.json<{ id: string }>().id)).json()).toMatchObject({ hopes: ["closer", "gentle"] });
  });

  // Break: POST dropping the pronouns picked while adding (specs/003-friends, "Pronouns"), or GET not answering them.
  it.each(["she", "he", "they"])("keeps the pronouns picked: %s", async (pronouns) => {
    const a = await signedUp();
    const res = await add(a.authorization, { firstName: "Noah", pronouns });
    expect(res.statusCode).toBe(201);
    const noah = res.json<{ id: string }>();
    expect(noah).toMatchObject({ pronouns });
    expect((await get(a.authorization, noah.id)).json()).toEqual(noah);
    const list = await accounts.app.inject({ method: "GET", url: "/v1/friends", headers: { authorization: a.authorization } });
    expect(list.json<{ groups: { friends: unknown[] }[] }>().groups.flatMap((g) => g.friends)).toEqual([noah]);
  });

  it("keeps the whole name and the contact link, trimmed", async () => {
    const a = await signedUp();
    const res = await add(a.authorization, {
      firstName: "Sam",
      middleName: " Lee ",
      lastName: "Kim ",
      contactId: "410FE041-5C4E-48DA-B4DE-04C15EA3DBAC:ABPerson",
    });
    expect(res.statusCode).toBe(201);
    const sam = res.json<{ id: string }>();
    expect(sam).toMatchObject({
      firstName: "Sam",
      middleName: "Lee",
      lastName: "Kim",
      contactId: "410FE041-5C4E-48DA-B4DE-04C15EA3DBAC:ABPerson",
    });
    expect((await get(a.authorization, sam.id)).json()).toEqual(sam);
  });

  // Break: keeping a name as sent, so "José" typed (é as one character) and "José" from Contacts (e plus an accent)
  // are two different names, and the short name (#137) can't tell two Josés apart.
  it("keeps names in one form, however the accents were typed", async () => {
    const a = await signedUp();
    const res = await add(a.authorization, { firstName: "Jose\u0301", lastName: "Kim" });
    expect(res.json()).toMatchObject({ firstName: "Jos\u00e9" });
  });

  // Break: not writing the old name column, so the release before this one (still running during a deploy, or after
  // a rollback) shows a friend with a blank or outdated name (expand, then contract: specs/001-skeleton/plan.md).
  it("keeps the old single name filled for the release before, the parts joined", async () => {
    const a = await signedUp();
    const res = await add(a.authorization, { firstName: "Sam", middleName: "Lee", lastName: "Kim" });
    const { id } = res.json<{ id: string }>();
    const name = async (): Promise<unknown> =>
      (await pool.query("select name from friends where id = $1", [id])).rows[0];
    expect(await name()).toEqual({ name: "Sam Lee Kim" });
    const headers = { authorization: a.authorization };
    const change = (payload: object) =>
      accounts.app.inject({ method: "PATCH", url: `/v1/friends/${id}`, headers, payload });
    await change({ lastName: "Park", remove: ["middleName"] });
    expect(await name()).toEqual({ name: "Sam Park" });
    await change({ firstName: "a".repeat(60) });
    expect(await name()).toEqual({ name: "a".repeat(60) });
  });

  // Break: a friend the release before adds or renames (it writes only the old name) showing no name, or the name
  // it replaced, which a later edit of another part would write back.
  it("splits the old name when the release before adds or renames a friend", async () => {
    const a = await signedUp();
    const added = await pool.query<{ id: string }>(
      "insert into friends (user_id, name) values ($1, 'Sam Kim') returning id",
      [a.id],
    );
    const id = added.rows[0]?.id ?? "";
    expect((await get(a.authorization, id)).json()).toMatchObject({ firstName: "Sam", lastName: "Kim" });
    await pool.query("update friends set name = 'Samuel Park' where id = $1", [id]);
    const headers = { authorization: a.authorization };
    await accounts.app.inject({ method: "PATCH", url: `/v1/friends/${id}`, headers, payload: { middleName: "Lee" } });
    expect((await get(a.authorization, id)).json()).toMatchObject({
      firstName: "Samuel",
      middleName: "Lee",
      lastName: "Park",
    });
  });

  it("starts the friend's pips history with one 'new friend' row", async () => {
    const a = await signedUp();
    const { id } = (await add(a.authorization, { firstName: "Noah", rhythmDays: 7 })).json<{ id: string }>();
    const history = await pool.query("select from_pips, to_pips, reason from pip_changes where friend_id = $1", [id]);
    expect(history.rows).toEqual([{ from_pips: null, to_pips: 3, reason: "new_friend" }]);
  });

  it.each([
    ["no first name", { lastName: "Kim" }, "bad_request"],
    ["a blank first name", { firstName: "   " }, "bad_request"],
    ["a 61-character first name", { firstName: "a".repeat(61) }, "bad_request"],
    ["a blank middle name", { firstName: "Sam", middleName: " " }, "bad_request"],
    ["a 61-character last name", { firstName: "Sam", lastName: "a".repeat(61) }, "bad_request"],
    ["a last name sent as null (left out means none)", { firstName: "Sam", lastName: null }, "bad_request"],
    ["an empty contact id", { firstName: "Sam", contactId: "" }, "bad_request"],
    ["pronouns that aren't one of the three", { firstName: "Sam", pronouns: "her" }, "bad_request"],
    ["a hope that's only yours, never a friend's", { firstName: "Sam", hopes: ["words"] }, "bad_request"],
    ["pronouns sent as null (left out means none)", { firstName: "Sam", pronouns: null }, "bad_request"],
    ["a rhythm sent as null (left out means None)", { firstName: "Sam", rhythmDays: null }, "bad_request"],
    ["a rhythm of 0 days", { firstName: "Sam", rhythmDays: 0 }, "bad_request"],
    ["a rhythm over a year", { firstName: "Sam", rhythmDays: 366 }, "bad_request"],
    ["half a day", { firstName: "Sam", rhythmDays: 1.5 }, "bad_request"],
    ["February 30", { firstName: "Sam", birthday: { month: 2, day: 30 } }, "bad_birthday"],
    ["Feb 29 in 2023", { firstName: "Sam", birthday: { month: 2, day: 29, year: 2023 } }, "bad_birthday"],
    ["a year to come", { firstName: "Sam", birthday: { month: 1, day: 1, year: 9000 } }, "bad_birthday"],
  ])("refuses %s, and adds nothing", async (_case, payload, error) => {
    const a = await signedUp();
    const res = await add(a.authorization, payload);
    expect(res.statusCode).toBe(400);
    expect(res.json()).toEqual({ error });
    const rows = await pool.query("select count(*)::int as n from friends where user_id = $1", [a.id]);
    expect(rows.rows).toEqual([{ n: 0 }]);
  });

  it("is 404 before the account exists, and makes nothing", async () => {
    const a = await accounts.account();
    const res = await add(a.authorization, { firstName: "Sam" });
    expect(res.statusCode).toBe(404);
    const rows = await pool.query("select count(*)::int as n from friends where user_id = $1", [a.id]);
    expect(rows.rows).toEqual([{ n: 0 }]);
  });

  it("answers 401 without a sign-in", async () => {
    const res = await accounts.app.inject({ method: "POST", url: "/v1/friends", payload: { firstName: "Sam" } });
    expect(res.statusCode).toBe(401);
  });
});

describe("reading a friend", () => {
  // Break: a query that looks a friend up by id alone would show account A's friend to account B.
  it("is 404 for account B asking for account A's friend", async () => {
    const a = await signedUp();
    const b = await signedUp();
    const { id } = (await add(a.authorization, { firstName: "Sam", rhythmDays: 14 })).json<{ id: string }>();
    const res = await get(b.authorization, id);
    expect(res.statusCode).toBe(404);
    expect(res.json()).toEqual({ error: "not_found" });
  });

  it("is 404 for an id that isn't a friend id at all", async () => {
    const a = await signedUp();
    expect((await get(a.authorization, "not-a-uuid")).statusCode).toBe(404);
    expect((await get(a.authorization, "00000000-0000-4000-8000-000000000000")).statusCode).toBe(404);
  });
});

// The short name, from specs/003-friends ("Same first name"): the first name, unless another of your friends has the
// same first name and this one has a last name; then "First L.". Worked out on the server for every route.
describe("the short name", () => {
  type Named = { id: string; shortName: string };
  const shortNames = async (authorization: string, ids: string[]): Promise<string[]> =>
    Promise.all(ids.map(async (id) => (await get(authorization, id)).json<Named>().shortName));

  // Break: comparing first names letter case and all, so "sam" and "Sam" don't count as the same name.
  it("adds the last name's first letter, in capitals, when two friends share a first name in any case", async () => {
    const a = await signedUp();
    const kim = (await add(a.authorization, { firstName: "Sam", lastName: "Kim" })).json<Named>();
    expect(kim.shortName).toBe("Sam");
    const lee = (await add(a.authorization, { firstName: "sam", lastName: "lee" })).json<Named>();
    expect(lee.shortName).toBe("sam L.");
    expect(await shortNames(a.authorization, [kim.id, lee.id])).toEqual(["Sam K.", "sam L."]);
  });

  // Break: "Sam ." or "Sam undefined." for a friend with no last name to tell them apart.
  it("stays the first name for the one with no last name", async () => {
    const a = await signedUp();
    const sam = (await add(a.authorization, { firstName: "Sam" })).json<Named>();
    const kim = (await add(a.authorization, { firstName: "Sam", lastName: "Kim" })).json<Named>();
    expect(await shortNames(a.authorization, [sam.id, kim.id])).toEqual(["Sam", "Sam K."]);
  });

  // Break: counting a first name the friend no longer has, or another account's friends.
  it("goes back to the first name once the other is renamed, and ignores other accounts", async () => {
    const a = await signedUp();
    const b = await signedUp();
    await add(b.authorization, { firstName: "Sam", lastName: "Park" });
    const kim = (await add(a.authorization, { firstName: "Sam", lastName: "Kim" })).json<Named>();
    expect(kim.shortName).toBe("Sam");
    const other = (await add(a.authorization, { firstName: "Sam", lastName: "Lee" })).json<Named>();
    expect(await shortNames(a.authorization, [kim.id])).toEqual(["Sam K."]);
    await accounts.app.inject({
      method: "PATCH",
      url: `/v1/friends/${other.id}`,
      headers: { authorization: a.authorization },
      payload: { firstName: "Samuel" },
    });
    expect(await shortNames(a.authorization, [kim.id, other.id])).toEqual(["Sam", "Samuel"]);
  });
});
