import { randomUUID } from "node:crypto";
import pg from "pg";
import { afterAll, beforeAll, beforeEach, describe, expect, it } from "vitest";
import { testAccounts, type TestAccounts } from "../support/accounts.js";
import { promiseHelpers, type Signed } from "../support/promises.js";

// POST /v1/bubbles/:id/new-day, Pick a new day (specs/005-promises, "Making up"). Expected from the spec: a new
// promise for the friends whose part was missed or cancelled by them, the same words, details, kind and place,
// pointing at the one it makes up for, counting as moved (no bonus); made once.
const pool = new pg.Pool({ connectionString: process.env.DATABASE_URL, max: 2 });
let accounts: TestAccounts;
const { call, signedUp, friend, make } = promiseHelpers(() => accounts);
const newDay = (who: Signed, id: string, body: object) => call(who, "POST", `/v1/bubbles/${id}/new-day`, body);
// A call-off on its day (it breaks) and a keep, as the app sends them, each with its own action id.
const breakIt = (who: Signed, id: string, friendIds?: string[]) =>
  call(who, "POST", `/v1/bubbles/${id}/call-off`, { actionId: randomUUID(), countsAsBroken: true, ...(friendIds ? { friendIds } : {}) });
const keep = (who: Signed, id: string, friendIds?: string[]) =>
  call(who, "POST", `/v1/bubbles/${id}/done`, { actionId: randomUUID(), ...(friendIds ? { friendIds } : {}) });

// Thursday 10 December 2026 in Paris; Basketball with Sam and Priya at the park is on Saturday the 12th.
const at = (day: string) => new Date(`${day}T09:00:00Z`);
let a: Signed;
let sam: string;
let priya: string;
let basketball: string;

beforeAll(async () => {
  accounts = await testAccounts(pool);
});

beforeEach(async () => {
  accounts.clock.now = at("2026-12-10");
  a = await signedUp("Europe/Paris");
  sam = await friend(a, "Sam");
  priya = await friend(a, "Priya");
  basketball = (await make(a, { day: "2026-12-12", place: "The park", friendIds: [sam, priya] })).json<{ id: string }>().id;
  accounts.clock.now = at("2026-12-12");
});

afterAll(async () => {
  await accounts.app.close();
  await pool.end();
});

describe("POST /v1/bubbles/:id/new-day", () => {
  // Break: the bonus offered on a make-up, the link or the copied fields missing, or a resend making a second one.
  it("makes up a broken promise once a part, with no bonus", async () => {
    await breakIt(a, basketball);
    const id = randomUUID();
    const made = await newDay(a, basketball, { id, day: "2026-12-14", time: "18:00" });
    expect(made.statusCode).toBe(201);
    expect(made.json()).toMatchObject({
      id,
      text: "Basketball",
      countsAs: "meet_up",
      place: "The park",
      day: "2026-12-14",
      time: "18:00",
      firstDay: "2026-12-14",
      keptYourWord: false,
      makesUpForBubbleId: basketball,
      friends: [{ id: sam, state: "open" }, { id: priya, state: "open" }],
    });
    const again = await newDay(a, basketball, { id, day: "2026-12-14", time: "18:00" });
    expect([again.statusCode, again.json()]).toEqual([200, made.json()]);
    // Both parts are made up now.
    expect((await newDay(a, basketball, { id: randomUUID(), day: "2026-12-15" })).json()).toEqual({ error: "nothing_to_make_up" });
  });

  // Break: undoing the call-off, or "I went anyway", after the make-up, so both the promise and its make-up count.
  it("leaves the call-off and Sam's cancelling standing once made up", async () => {
    const off = (await breakIt(a, basketball)).json<{ changeId: string }>();
    await newDay(a, basketball, { id: randomUUID(), day: "2026-12-14" });
    expect((await call(a, "POST", `/v1/bubbles/${basketball}/undo`, { changeId: off.changeId })).json()).toEqual({ error: "too_late" });
    const coffee = (await make(a, { text: "Coffee", countsAs: "text", day: "2026-12-12", friendIds: [sam] })).json<{ id: string }>().id;
    await call(a, "POST", `/v1/bubbles/${coffee}/friend-cancelled`, { friendId: sam });
    await newDay(a, coffee, { id: randomUUID(), day: "2026-12-14" });
    expect((await keep(a, coffee, [sam])).json()).toEqual({ error: "not_open" });
  });

  // "Pick a new day with Sam", then Priya's part breaks too: hers gets its own make-up (spec: one per friend, both
  // pointing at it). Break: one make-up per promise, or Sam on Priya's.
  it("makes up each part that didn't happen, once each", async () => {
    await call(a, "POST", `/v1/bubbles/${basketball}/friend-cancelled`, { friendId: sam });
    const withSam = await newDay(a, basketball, { id: randomUUID(), day: "2026-12-13" });
    expect(withSam.json<{ friends: { id: string }[] }>().friends.map((f) => f.id)).toEqual([sam]);
    await breakIt(a, basketball, [priya]);
    const withPriya = await newDay(a, basketball, { id: randomUUID(), day: "2026-12-14" });
    expect(withPriya.json()).toMatchObject({ makesUpForBubbleId: basketball });
    expect(withPriya.json<{ friends: { id: string }[] }>().friends.map((f) => f.id)).toEqual([priya]);
  });

  // "a free call-off gets no pip back", but can still be made up. Break: a call-off before its day left out.
  it("makes up a promise called off before its day", async () => {
    const coffee = (await make(a, { text: "Coffee", countsAs: "text", day: "2026-12-14", friendIds: [sam] })).json<{ id: string }>().id;
    await call(a, "POST", `/v1/bubbles/${coffee}/call-off`, { actionId: randomUUID() });
    expect((await newDay(a, coffee, { id: randomUUID(), day: "2026-12-15" })).statusCode).toBe(201);
  });

  // Undo of Priya's keep after Sam's make-up only reopens her part. Break: refusing every Undo once made up.
  it("still undoes a keep with Priya after Sam's part was made up", async () => {
    await call(a, "POST", `/v1/bubbles/${basketball}/friend-cancelled`, { friendId: sam });
    await newDay(a, basketball, { id: randomUUID(), day: "2026-12-13" });
    const kept = (await keep(a, basketball)).json<{ changeId: string }>().changeId;
    const undone = await call(a, "POST", `/v1/bubbles/${basketball}/undo`, { changeId: kept });
    expect(undone.json()).toMatchObject({ friends: [{ state: "friend_cancelled" }, { state: "open" }] });
  });

  // The check-in's Pick a new day is per friend (specs/008, OK'd 2026-12-16): Priya on Monday, Sam on Tuesday. Break:
  // friendIds ignored, so the first call makes up both and the second is refused; or Sam's id in capitals not matched.
  it("makes up only the friends picked, each on its own day", async () => {
    await breakIt(a, basketball);
    const withPriya = await newDay(a, basketball, { id: randomUUID(), day: "2026-12-14", friendIds: [priya] });
    expect(withPriya.statusCode).toBe(201);
    expect(withPriya.json<{ friends: { id: string }[] }>().friends.map((f) => f.id)).toEqual([priya]);
    // An id in capitals is the same friend (as done and call-off read it).
    const withSam = await newDay(a, basketball, { id: randomUUID(), day: "2026-12-15", friendIds: [sam.toUpperCase()] });
    expect(withSam.statusCode).toBe(201);
    expect(withSam.json<{ friends: { id: string }[] }>().friends.map((f) => f.id)).toEqual([sam]);
    expect((await newDay(a, basketball, { id: randomUUID(), day: "2026-12-16" })).json()).toEqual({ error: "nothing_to_make_up" });
  });

  // Break: making up a part that didn't break (Sam's, still open), one made up already, a friend not on it, or an empty
  // list read as "everyone".
  it("refuses a friend whose part isn't waiting to be made up", async () => {
    await breakIt(a, basketball, [priya]);
    const refused = (friendIds: string[]) => newDay(a, basketball, { id: randomUUID(), day: "2026-12-14", friendIds });
    expect([(await refused([sam])).statusCode, (await refused([sam])).json()]).toEqual([400, { error: "not_missed" }]);
    expect((await refused([priya, sam])).json()).toEqual({ error: "not_missed" });
    expect((await refused([randomUUID()])).json()).toEqual({ error: "not_missed" });
    expect((await refused([])).statusCode).toBe(400);
    expect((await refused([priya])).statusCode).toBe(201);
    expect((await refused([priya])).json()).toEqual({ error: "not_missed" });
  });

  // Break: making up a promise that's still open, or a day already past.
  it("refuses one with nothing to make up, and a past day", async () => {
    expect((await newDay(a, basketball, { id: randomUUID(), day: "2026-12-13" })).json()).toEqual({ error: "nothing_to_make_up" });
    await breakIt(a, basketball);
    expect((await newDay(a, basketball, { id: randomUUID(), day: "2026-12-11" })).json()).toEqual({ error: "past_day" });
  });
});

// Spec F1: two accounts. Break: making up a promise by id alone.
it("never lets B make up A's promise", async () => {
  await breakIt(a, basketball);
  const b = await signedUp("Europe/Paris");
  expect((await newDay(b, basketball, { id: randomUUID(), day: "2026-12-14" })).statusCode).toBe(404);
  expect((await newDay(a, basketball, { id: randomUUID(), day: "2026-12-14" })).statusCode).toBe(201);
});
