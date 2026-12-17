import { randomUUID } from "node:crypto";
import pg from "pg";
import { afterAll, beforeAll, beforeEach, describe, expect, it } from "vitest";
import { testAccounts, type TestAccounts } from "../support/accounts.js";
import { promiseHelpers, type Signed } from "../support/promises.js";

// Deleting and restoring a friend (specs/003-friends, question H; specs/005-promises, "F2 follow-up" and "Deleting").
// Expected from the spec: they wait 30 days in Recently deleted, hidden everywhere with their part of every promise (a
// promise also with Leo stays for Leo), restorable with everything of theirs; a part whose day passed comes back
// called off; deleting never takes back stars.
const pool = new pg.Pool({ connectionString: process.env.DATABASE_URL, max: 2 });
let accounts: TestAccounts;
const { call, signedUp, friend, make } = promiseHelpers(() => accounts);
const remove = (who: Signed, id: string) => call(who, "DELETE", `/v1/friends/${id}`);
const restore = (who: Signed, id: string) => call(who, "POST", `/v1/friends/${id}/restore`);
const listed = async (who: Signed) =>
  (await call(who, "GET", "/v1/friends")).json<{ groups: { friends: { id: string }[] }[] }>().groups.flatMap((g) => g.friends.map((f) => f.id));
// Who is on each promise in Coming up, by its words.
const comingUp = async (who: Signed) =>
  Object.fromEntries(
    (await call(who, "GET", "/v1/coming-up"))
      .json<{ days: { items: { promise: { text: string; friends: { id: string }[] } }[] }[] }>()
      .days.flatMap((d) => d.items.map(({ promise }) => [promise.text, promise.friends.map((f) => f.id)])),
  );
// A promise as it is now: restoring one that isn't deleted answers it as it is.
const promiseNow = async (who: Signed, id: string) =>
  (await call(who, "POST", `/v1/bubbles/${id}/restore`)).json<{ state: string; stars: number; friends: { id: string; state: string }[] }>();

// Thursday 10 December 2026, 10 am in Paris.
const at = (moment: string) => new Date(moment);
let a: Signed;
let sam: string;
let leo: string;

beforeAll(async () => {
  accounts = await testAccounts(pool);
});

beforeEach(async () => {
  accounts.clock.now = at("2026-12-10T09:00:00Z");
  a = await signedUp("Europe/Paris");
  sam = await friend(a, "Sam");
  leo = await friend(a, "Leo");
});

afterAll(async () => {
  await accounts.app.close();
  await pool.end();
});

describe("deleting a friend", () => {
  // Break: any read or write of friends or bubbles that forgets friends.deleted_at, or a second delete answering 404.
  it("hides them everywhere, with their part of every promise, and leaves Leo's part", async () => {
    await make(a, { text: "Basketball", day: "2026-12-12", friendIds: [sam] });
    await make(a, { text: "Lunch", day: "2026-12-12", friendIds: [sam, leo] });
    expect((await remove(a, sam)).statusCode).toBe(204);
    expect((await remove(a, sam)).statusCode).toBe(204); // safe to repeat (specs/005-promises)

    expect(await listed(a)).toEqual([leo]);
    expect((await call(a, "GET", `/v1/friends/${sam}`)).statusCode).toBe(404);
    expect((await call(a, "PATCH", `/v1/friends/${sam}`, { firstName: "Samuel" })).statusCode).toBe(404);
    expect((await call(a, "PUT", `/v1/friends/${sam}/break`, {})).statusCode).toBe(404);
    expect(await comingUp(a)).toEqual({ Lunch: [leo] });
    expect((await make(a, { day: "2026-12-13", friendIds: [sam] })).statusCode).toBe(404);
    const catchUp = await call(a, "POST", `/v1/friends/${sam}/caught-up`, { id: randomUUID(), countsAs: "text" });
    expect(catchUp.statusCode).toBe(404);
  });

  // Spec: "Deleting never takes back stars". Break: the star total counting only friends not deleted.
  it("never takes back stars", async () => {
    const text = (id: string) => call(a, "POST", `/v1/friends/${id}/caught-up`, { id: randomUUID(), countsAs: "text" });
    await text(sam);
    await remove(a, sam);
    expect((await text(leo)).json()).toMatchObject({ starTotal: 20 });
  });

  // Break: a second Sam shown as "Sam K." next to a Sam no longer on the list.
  it("doesn't tell another Sam apart from them", async () => {
    const kim = (await call(a, "POST", "/v1/friends", { firstName: "Sam", lastName: "Kim" })).json<{ id: string }>().id;
    const shortName = async () => (await call(a, "GET", `/v1/friends/${kim}`)).json<{ shortName: string }>().shortName;
    expect(await shortName()).toBe("Sam K.");
    await remove(a, sam);
    expect(await shortName()).toBe("Sam");
    await restore(a, sam);
    expect(await shortName()).toBe("Sam K.");
  });
});

describe("restoring a friend", () => {
  // Break: restore leaving their rows hidden, or a promise changed meanwhile dropping their part.
  it("brings them back with their promises, even one changed while they were away", async () => {
    const priya = await friend(a, "Priya");
    const lunch = (await make(a, { text: "Lunch", day: "2026-12-20", friendIds: [sam, leo] })).json<{ id: string }>().id;
    await remove(a, sam);
    await call(a, "PATCH", `/v1/bubbles/${lunch}`, { friendIds: [leo, priya] });
    expect(await comingUp(a)).toEqual({ Lunch: [leo, priya] });

    const res = await restore(a, sam);
    expect(res.statusCode).toBe(200);
    expect(res.json()).toMatchObject({ id: sam, firstName: "Sam" });
    expect(await listed(a)).toEqual(expect.arrayContaining([sam, leo, priya]));
    expect(await comingUp(a)).toEqual({ Lunch: [sam, leo, priya] });
  });

  // Spec: "A row restored after its day passed, open when hidden, comes back cancelled, so restoring never breaks a
  // promise." Break: their part left open to count as broken (also one due on the day they were deleted), or a delete
  // and restore excusing one already overdue.
  it("brings back their part of a promise whose day passed meanwhile as called off, and leaves the rest", async () => {
    const thursday = (await make(a, { text: "Thursday", day: "2026-12-10", friendIds: [sam] })).json<{ id: string }>().id;
    const friday = (await make(a, { text: "Friday", day: "2026-12-12", friendIds: [sam, leo] })).json<{ id: string }>().id;
    const later = (await make(a, { text: "Later", day: "2026-12-20", friendIds: [sam] })).json<{ id: string }>().id;
    const sameDay = (await make(a, { text: "Same day", day: "2026-12-11", friendIds: [sam] })).json<{ id: string }>().id;
    accounts.clock.now = at("2026-12-11T09:00:00Z"); // Thursday is overdue, waiting for the check-in
    await remove(a, sam);
    accounts.clock.now = at("2026-12-15T09:00:00Z");
    await restore(a, sam);
    expect(await promiseNow(a, thursday)).toMatchObject({ friends: [{ id: sam, state: "open" }] });
    expect(await promiseNow(a, friday)).toMatchObject({ friends: [{ id: sam, state: "cancelled" }, { id: leo, state: "open" }] });
    expect(await promiseNow(a, later)).toMatchObject({ state: "open", friends: [{ id: sam, state: "open" }] });
    expect(await promiseNow(a, sameDay)).toMatchObject({ friends: [{ id: sam, state: "cancelled" }] });
  });

  // Decided while building: a promise you answered with Leo, or made "Just you", while Sam was away stays so. Break:
  // Sam's part reopening Lunch you called off (also when Priya's hidden part is open), or joining "Just you".
  it("leaves a promise called off or made Just you while they were away as it is", async () => {
    const priya = await friend(a, "Priya");
    const lunch = (await make(a, { text: "Lunch", day: "2026-12-20", friendIds: [sam, leo, priya] })).json<{ id: string }>().id;
    const run = (await make(a, { text: "Run", day: "2026-12-21", friendIds: [sam, leo] })).json<{ id: string }>().id;
    await remove(a, sam);
    await call(a, "PATCH", `/v1/bubbles/${run}`, { friendIds: [] });
    await remove(a, priya);
    await call(a, "POST", `/v1/bubbles/${lunch}/call-off`, { actionId: randomUUID() });
    await restore(a, sam);
    expect(await promiseNow(a, lunch)).toMatchObject({ state: "cancelled", friends: [{ state: "cancelled" }, { state: "cancelled" }] });
    expect(await comingUp(a)).toEqual({ Run: [] });
  });

  // Kept 30 days: deleted Dec 10, restorable through Jan 9, gone on Jan 10 in Paris (before the wipe has run).
  // Break: the wipe day worked out in UTC, or not checked.
  it("works through day 30 and not from day 31, by your own date", async () => {
    await remove(a, sam);
    await remove(a, leo);
    accounts.clock.now = at("2027-01-10T01:30:00Z"); // Jan 10, 2:30 am in Paris: still Jan 9 (the day ends at 3 AM)
    expect((await restore(a, sam)).statusCode).toBe(200);
    accounts.clock.now = at("2027-01-10T02:30:00Z"); // Jan 10, 3:30 am in Paris
    expect((await restore(a, leo)).statusCode).toBe(404);
  });

  // Break: a restore of someone not deleted answering 404, or changing them.
  it("answers someone not deleted as they are", async () => {
    const before = (await call(a, "GET", `/v1/friends/${sam}`)).json<object>();
    const res = await restore(a, sam);
    expect([res.statusCode, res.json()]).toEqual([200, before]);
  });
});

describe("another account", () => {
  // Break: deleting or restoring by friend id alone, so account B could reach account A's friend.
  it("can't delete or restore your friends", async () => {
    const b = await signedUp("Europe/Paris");
    expect((await remove(b, sam)).statusCode).toBe(404);
    expect((await call(a, "GET", `/v1/friends/${sam}`)).statusCode).toBe(200);
    await remove(a, sam);
    expect((await restore(b, sam)).statusCode).toBe(404);
    expect((await call(a, "GET", `/v1/friends/${sam}`)).statusCode).toBe(404);
  });
});

describe("a promise made Just you while they were away", () => {
  const madeJustYou = async () => {
    const lunch = (await make(a, { text: "Lunch", day: "2026-12-12", friendIds: [sam, leo] })).json<{ id: string }>().id;
    await call(a, "POST", `/v1/bubbles/${lunch}/done`, { actionId: randomUUID(), friendIds: [sam] }); // 80, early, so no bonus
    await remove(a, sam);
    await call(a, "PATCH", `/v1/bubbles/${lunch}`, { friendIds: [] });
    await restore(a, sam);
    return lunch;
  };

  // Break: your own part shown or paid at the friend rate because Sam's kept part came back next to it.
  it("shows and pays your own part as a promise to yourself after they're restored", async () => {
    const lunch = await madeJustYou();
    expect(await promiseNow(a, lunch)).toMatchObject({ stars: 10 });
    const kept = await call(a, "POST", `/v1/bubbles/${lunch}/done`, { actionId: randomUUID() });
    expect(kept.json()).toMatchObject({ stars: { kind: 10, keptYourWord: 0 }, starTotal: 90 });
  });

  // Same words pay once; Undo on the paid one passes the award on. Break: passing it on at the friend rate, or over
  // Sam's 80.
  it("passes an award on to your own part only", async () => {
    const lunch = await madeJustYou();
    const alone = (await make(a, { text: "Lunch", day: "2026-12-12", friendIds: [] })).json<{ id: string }>().id;
    const paid = (await call(a, "POST", `/v1/bubbles/${alone}/done`, { actionId: randomUUID() })).json<{ changeId: string }>();
    await call(a, "POST", `/v1/bubbles/${lunch}/done`, { actionId: randomUUID() }); // the same words: nothing more
    await call(a, "POST", `/v1/bubbles/${alone}/undo`, { changeId: paid.changeId });
    const text = await call(a, "POST", `/v1/friends/${leo}/caught-up`, { id: randomUUID(), countsAs: "text" });
    expect(text.json()).toMatchObject({ starTotal: 80 + 10 + 10 });
  });
});

describe("adding them again", () => {
  const add = (who: Signed, body: object) => call(who, "POST", "/v1/friends", body);
  const contact = "410FE041-5C4E-48DA-B4DE-04C15EA3DBAC:ABPerson";

  // Spec: the same contact or name within 30 days answers 409 in_recently_deleted with its id, and the app offers
  // "Bring back your history with Sam?". Break: no check, a check that minds capitals, or one that ignores the contact.
  it("asks to bring back the one deleted, by the same name or the same contact, and restores them", async () => {
    const kim = (await add(a, { firstName: "Sam", lastName: "Kim", contactId: contact })).json<{ id: string }>().id;
    await make(a, { text: "Lunch", day: "2026-12-20", friendIds: [sam] });
    await remove(a, sam);
    await remove(a, kim);
    expect((await add(a, { firstName: "sam" })).json()).toEqual({ error: "in_recently_deleted", id: sam });
    expect((await add(a, { firstName: "Samuel", contactId: contact })).json()).toEqual({ error: "in_recently_deleted", id: kim });
    expect((await add(a, { firstName: "Sam", startFresh: false })).statusCode).toBe(409);
    expect((await restore(a, sam)).statusCode).toBe(200);
    expect(await comingUp(a)).toEqual({ Lunch: [sam] });
  });

  // Break: startFresh ignored, or wiping the one deleted instead of leaving them in Recently deleted.
  it("adds someone new with startFresh, and leaves the one deleted where they are", async () => {
    await remove(a, sam);
    const res = await add(a, { firstName: "Sam", startFresh: true });
    expect(res.statusCode).toBe(201);
    expect(res.json<{ id: string }>().id).not.toBe(sam);
    expect((await restore(a, sam)).statusCode).toBe(200);
  });

  // Break: matching a different whole name, another contact with the same name, another account's friends, or someone
  // past their wipe day.
  it("adds them as usual when nobody in Recently deleted matches", async () => {
    const kim = (await add(a, { firstName: "Sam", lastName: "Kim", contactId: contact })).json<{ id: string }>().id;
    await remove(a, sam);
    await remove(a, kim);
    expect((await add(a, { firstName: "Sam", lastName: "Kim", contactId: "another contact" })).statusCode).toBe(201);
    expect((await add(a, { firstName: "Sam", lastName: "Lee" })).statusCode).toBe(201);
    expect((await add(await signedUp("Europe/Paris"), { firstName: "Sam" })).statusCode).toBe(201);
    accounts.clock.now = at("2027-01-10T02:30:00Z"); // Jan 10, 3:30 am in Paris: Sam's wipe day
    expect((await add(a, { firstName: "Sam" })).statusCode).toBe(201);
  });
});
