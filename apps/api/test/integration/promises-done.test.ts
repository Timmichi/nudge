import { randomUUID } from "node:crypto";
import pg from "pg";
import { afterAll, beforeAll, beforeEach, describe, expect, it } from "vitest";
import { testAccounts, type TestAccounts } from "../support/accounts.js";
import { promiseHelpers, type Signed } from "../support/promises.js";

// POST /v1/bubbles/:id/done (specs/005-promises, "The rules"). Every expected number is worked out from the spec by
// hand: stars per friend (Meet up 80, Text 10, a promise to yourself 10), Kept your word half the smaller kind when
// promised ahead and kept by its first day, counted on the day it was done, once.
const pool = new pg.Pool({ connectionString: process.env.DATABASE_URL, max: 2 });
let accounts: TestAccounts;
const { call, signedUp, friend, make } = promiseHelpers(() => accounts);
// A keep, with a fresh action id unless one is given (a resend), and only some friends' parts if named.
const done = (who: Signed, id: string, actionId: string = randomUUID(), friendIds?: string[]) =>
  call(who, "POST", `/v1/bubbles/${id}/done`, { actionId, ...(friendIds ? { friendIds } : {}) });
const caughtUp = async (who: Signed, id: string) => (await call(who, "GET", `/v1/friends/${id}`)).json<{ lastCaughtUpOn: string | null }>().lastCaughtUpOn;

// Thursday 10 December 2026, 10 am in Paris; Saturday the 12th is the day.
const at = (day: string) => new Date(`${day}T09:00:00Z`);
let a: Signed;
let sam: string;
let priya: string;

beforeAll(async () => {
  accounts = await testAccounts(pool);
});

beforeEach(async () => {
  accounts.clock.now = at("2026-12-10");
  a = await signedUp("Europe/Paris");
  sam = await friend(a, "Sam");
  priya = await friend(a, "Priya");
});

afterAll(async () => {
  await accounts.app.close();
  await pool.end();
});

const madeThursday = async (body: Record<string, unknown> = {}) =>
  (await make(a, { day: "2026-12-12", friendIds: [sam, priya], ...body })).json<{ id: string }>().id;

describe("POST /v1/bubbles/:id/done", () => {
  // Break: stars for one friend only, the bonus missing or doubled, the catch-up not written, or a resend paying again.
  it("pays each friend, with Kept your word, catches them up, and pays once", async () => {
    const basketball = await madeThursday();
    accounts.clock.now = at("2026-12-12");
    const actionId = randomUUID();
    const kept = await done(a, basketball, actionId);
    expect(kept.json()).toMatchObject({
      bubble: { state: "done", friends: [{ id: sam, state: "done", doneOn: "2026-12-12" }, { id: priya, state: "done" }] },
      stars: { kind: 160, keptYourWord: 80 },
      starTotal: 240,
    });
    expect([await caughtUp(a, sam), await caughtUp(a, priya)]).toEqual(["2026-12-12", "2026-12-12"]);
    expect((await done(a, basketball, actionId)).json()).toEqual(kept.json());
    // A new keep of it finds nothing open.
    expect((await done(a, basketball)).json()).toEqual({ error: "not_open" });
  });

  // Break: keeping Priya's cancelled part along with Sam's, or "I went anyway" not paying as if for her.
  it("keeps the open parts only, and Priya's part when she's named after she cancelled", async () => {
    const basketball = await madeThursday();
    accounts.clock.now = at("2026-12-12");
    await pool.query("update bubble_members set state = 'friend_cancelled' where bubble_id = $1 and friend_id = $2", [basketball, priya]);
    expect((await done(a, basketball)).json()).toMatchObject({ stars: { kind: 80, keptYourWord: 40 }, starTotal: 120 });
    expect((await done(a, basketball, randomUUID(), [priya])).json()).toMatchObject({
      bubble: { friends: [{ state: "done" }, { state: "friend_cancelled", doneOn: "2026-12-12" }] },
      stars: { kind: 80, keptYourWord: 40 },
      starTotal: 240,
    });
    expect(await caughtUp(a, priya)).toBeNull();
  });

  // Spec F4: done early counts on the day it was done, with no Kept your word bonus: that's only for its day (Tim,
  // 2026-12-16). Break: the bonus paid for a day before its first day.
  it("keeps it early, counted that day, without the bonus", async () => {
    const basketball = await madeThursday({ friendIds: [sam] });
    accounts.clock.now = at("2026-12-11");
    expect((await done(a, basketball)).json()).toMatchObject({ stars: { kind: 80, keptYourWord: 0 }, bubble: { friends: [{ doneOn: "2026-12-11" }] } });
    expect(await caughtUp(a, sam)).toBe("2026-12-11");
  });

  // Tim, 2026-12-16: the bonus is still on offer the day before, for keeping it on its day. Break: the card losing
  // the bonus as soon as it can't be earned today.
  it("still offers the bonus before its day, for keeping it on its day", async () => {
    const basketball = await madeThursday({ friendIds: [sam] });
    accounts.clock.now = at("2026-12-11");
    const ahead = (await call(a, "GET", "/v1/coming-up")).json<{ days: { items: { promise: { id: string } }[] }[] }>();
    const card = ahead.days.flatMap((d) => d.items).find((i) => i.promise.id === basketball);
    expect(card?.promise).toMatchObject({ keptYourWord: true, bonusStars: 40 });
    accounts.clock.now = at("2026-12-12");
    expect((await done(a, basketball)).json()).toMatchObject({ stars: { kind: 80, keptYourWord: 40 } });
  });

  // Promised Meet up, did a Text on its day: 10 + 5. Made on its day: no bonus.
  it("pays the smaller kind's half when the kind changed on its day, and no bonus when made on its day", async () => {
    const basketball = await madeThursday({ friendIds: [sam] });
    accounts.clock.now = at("2026-12-12");
    await call(a, "PATCH", `/v1/bubbles/${basketball}`, { countsAs: "text" });
    expect((await done(a, basketball)).json()).toMatchObject({ stars: { kind: 10, keptYourWord: 5 } });
    const sameDay = (await make(a, { day: "2026-12-12", friendIds: [priya] })).json<{ id: string }>().id;
    expect((await done(a, sameDay)).json()).toMatchObject({ stars: { kind: 80, keptYourWord: 0 }, starTotal: 95 });
  });

  // Spec F7: a promise to yourself is 10 (+5); the same words twice in a day pay once.
  it("pays promises to yourself with the same words on the same day once", async () => {
    const run = await madeThursday({ text: "Go for a run", countsAs: "play", friendIds: [] });
    accounts.clock.now = at("2026-12-12");
    const first = randomUUID();
    expect((await done(a, run, first)).json()).toMatchObject({ stars: { kind: 10, keptYourWord: 5 }, starTotal: 15 });
    const again = (await make(a, { text: " go  for a RUN", countsAs: "play", day: "2026-12-12", friendIds: [] })).json<{ id: string }>().id;
    expect((await done(a, again)).json()).toMatchObject({ stars: { kind: 0, keptYourWord: 0 }, starTotal: 15 });
    // A resend of the first still answers what it earned. Break: working it out again, now that the second is done.
    expect((await done(a, run, first)).json()).toMatchObject({ stars: { kind: 10, keptYourWord: 5 }, starTotal: 15 });
  });

  // Decision 13: "I went anyway" (the follow-up names Sam) earns as if for Sam, bonus included, but isn't a catch-up.
  it("counts I went anyway: stars and its day, no catch-up", async () => {
    const basketball = await madeThursday({ friendIds: [sam] });
    accounts.clock.now = at("2026-12-12");
    await pool.query("update bubble_members set state = 'friend_cancelled' where bubble_id = $1", [basketball]);
    expect((await done(a, basketball)).json()).toEqual({ error: "not_open" });
    const went = await done(a, basketball, randomUUID(), [sam]);
    expect(went.json()).toMatchObject({
      bubble: { state: "friend_cancelled", friends: [{ state: "friend_cancelled", doneOn: "2026-12-12" }] },
      stars: { kind: 80, keptYourWord: 40 },
    });
    expect(await caughtUp(a, sam)).toBeNull();
  });

  // Break: keeping a broken or called-off promise, or one waiting for the check-in.
  it("refuses one called off, and one from an earlier day", async () => {
    const basketball = await madeThursday();
    const coffee = await madeThursday({ text: "Coffee", countsAs: "text" });
    await pool.query("update bubble_members set state = 'cancelled' where bubble_id = $1", [coffee]);
    accounts.clock.now = at("2026-12-13");
    expect((await done(a, basketball)).json()).toEqual({ error: "in_check_in" });
    expect((await done(a, coffee)).json()).toEqual({ error: "not_open" });
  });

  // Spec F1: two accounts. Break: keeping a bubble by id alone.
  it("never lets B keep A's promise", async () => {
    const basketball = await madeThursday();
    const b = await signedUp("Europe/Paris");
    expect((await done(b, basketball)).statusCode).toBe(404);
    expect((await done(b, "not-an-id")).statusCode).toBe(404);
    // Naming someone not on it, or B's own friend, is 404 too.
    expect((await done(a, basketball, randomUUID(), [await friend(b, "Leo")])).statusCode).toBe(404);
    expect(await caughtUp(a, sam)).toBeNull();
  });
});
