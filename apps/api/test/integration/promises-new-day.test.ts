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
  it("makes up a broken promise once, with no bonus", async () => {
    await call(a, "POST", `/v1/bubbles/${basketball}/call-off`, { countsAsBroken: true });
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
    expect((await newDay(a, basketball, { id: randomUUID(), day: "2026-12-15" })).json()).toEqual({ error: "already_made_up" });
  });

  // Break: undoing the call-off, or "I went anyway", after the make-up, so both the promise and its make-up count.
  it("leaves the call-off and Sam's cancelling standing once made up", async () => {
    const off = (await call(a, "POST", `/v1/bubbles/${basketball}/call-off`, { countsAsBroken: true })).json<{ changeId: string }>();
    await newDay(a, basketball, { id: randomUUID(), day: "2026-12-14" });
    expect((await call(a, "POST", `/v1/bubbles/${basketball}/undo`, { changeId: off.changeId })).json()).toEqual({ error: "too_late" });
    const coffee = (await make(a, { text: "Coffee", countsAs: "text", day: "2026-12-12", friendIds: [sam] })).json<{ id: string }>().id;
    await call(a, "POST", `/v1/bubbles/${coffee}/friend-cancelled`, { friendId: sam });
    await newDay(a, coffee, { id: randomUUID(), day: "2026-12-14" });
    expect((await call(a, "POST", `/v1/bubbles/${coffee}/done`)).json()).toEqual({ error: "not_open" });
  });

  // "Pick a new day with Sam": only Sam, whose part didn't happen.
  it("makes up only the part that didn't happen", async () => {
    await call(a, "POST", `/v1/bubbles/${basketball}/friend-cancelled`, { friendId: sam });
    await call(a, "POST", `/v1/bubbles/${basketball}/done`);
    const made = await newDay(a, basketball, { id: randomUUID(), day: "2026-12-13" });
    expect(made.json()).toMatchObject({ friends: [{ id: sam }] });
    expect(made.json<{ friends: unknown[] }>().friends).toHaveLength(1);
  });

  // Break: making up a promise that's still open, or a day already past.
  it("refuses one with nothing to make up, and a past day", async () => {
    expect((await newDay(a, basketball, { id: randomUUID(), day: "2026-12-13" })).json()).toEqual({ error: "nothing_to_make_up" });
    await call(a, "POST", `/v1/bubbles/${basketball}/call-off`, { countsAsBroken: true });
    expect((await newDay(a, basketball, { id: randomUUID(), day: "2026-12-11" })).json()).toEqual({ error: "past_day" });
  });
});

// Spec F1: two accounts. Break: making up a promise by id alone.
it("never lets B make up A's promise", async () => {
  await call(a, "POST", `/v1/bubbles/${basketball}/call-off`, { countsAsBroken: true });
  const b = await signedUp("Europe/Paris");
  expect((await newDay(b, basketball, { id: randomUUID(), day: "2026-12-14" })).statusCode).toBe(404);
  expect((await newDay(a, basketball, { id: randomUUID(), day: "2026-12-14" })).statusCode).toBe(201);
});
