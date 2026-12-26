import { randomUUID } from "node:crypto";
import type { LightMyRequestResponse } from "fastify";
import pg from "pg";
import { afterAll, beforeAll, beforeEach, describe, expect, it } from "vitest";
import { testAccounts, type TestAccounts } from "../support/accounts.js";
import { promiseHelpers, type Signed } from "../support/promises.js";

// POST /v1/bubbles/:id/undo (specs/005-promises, decision 9; F7's toast). Expected from the spec: Undo puts everything
// back, the bonus included, for about 10 s, and only the latest change.
const pool = new pg.Pool({ connectionString: process.env.DATABASE_URL, max: 2 });
let accounts: TestAccounts;
const { call, signedUp, friend, make } = promiseHelpers(() => accounts);
const undo = (who: Signed, id: string, changeId: string) => call(who, "POST", `/v1/bubbles/${id}/undo`, { changeId });
const changeOf = (res: LightMyRequestResponse) => res.json<{ changeId: string }>().changeId;
// A move and a keep as the app sends them, each with its own action id unless one is given (a resend).
const move = (who: Signed, id: string, day: string, actionId: string = randomUUID()) =>
  call(who, "PATCH", `/v1/bubbles/${id}`, { day, actionId });
const keep = (who: Signed, id: string, actionId: string = randomUUID()) => call(who, "POST", `/v1/bubbles/${id}/done`, { actionId });

// Thursday 10 December 2026, 10 am in Paris; Basketball with Sam is on Saturday the 12th, promised today.
const thursday = new Date("2026-12-10T09:00:00Z");
const later = (seconds: number) => new Date(thursday.getTime() + seconds * 1000);
let a: Signed;
let sam: string;
let basketball: string;

beforeAll(async () => {
  accounts = await testAccounts(pool);
});

beforeEach(async () => {
  accounts.clock.now = thursday;
  a = await signedUp("Europe/Paris");
  sam = await friend(a, "Sam");
  basketball = (await make(a, { day: "2026-12-12", friendIds: [sam] })).json<{ id: string }>().id;
});

afterAll(async () => {
  await accounts.app.close();
  await pool.end();
});

describe("POST /v1/bubbles/:id/undo", () => {
  // Break: the day or the first move not put back, so the bonus stays lost; or a second Undo doing anything.
  it("puts a move back, the bonus included, and answers a second Undo the same", async () => {
    const moved = changeOf(await move(a, basketball, "2026-12-13"));
    accounts.clock.now = later(9);
    const undone = await undo(a, basketball, moved);
    expect(undone.json()).toMatchObject({ day: "2026-12-12", keptYourWord: true });
    expect((await undo(a, basketball, moved)).json()).toEqual(undone.json());
  });

  // Break: the answers, the catch-up or the stars not put back.
  it("puts a done back: open again, Sam's catch-up gone, the stars with it", async () => {
    const kept = changeOf(await keep(a, basketball));
    expect((await undo(a, basketball, kept)).json()).toMatchObject({ state: "open", friends: [{ state: "open", doneOn: null }] });
    expect((await call(a, "GET", `/v1/friends/${sam}`)).json()).toMatchObject({ lastCaughtUpOn: null });
    accounts.clock.now = later(20);
    // Kept early, so 40 and no bonus (Tim, 2026-12-16).
    expect((await keep(a, basketball)).json()).toMatchObject({ starTotal: 100 + 40 });
  });

  // Break: Undo clearing Sam's catch-up though Coffee with Sam still stands, or leaving it once neither does.
  it("works Sam's catch-up out again from what's still kept", async () => {
    const coffee = (await make(a, { text: "Coffee", countsAs: "text", day: "2026-12-11", friendIds: [sam] })).json<{ id: string }>().id;
    const kept = changeOf(await keep(a, basketball));
    accounts.clock.now = later(1);
    const keptCoffee = changeOf(await keep(a, coffee));
    await undo(a, basketball, kept);
    expect((await call(a, "GET", `/v1/friends/${sam}`)).json()).toMatchObject({ lastCaughtUpOn: "2026-12-10" });
    await undo(a, coffee, keptCoffee);
    expect((await call(a, "GET", `/v1/friends/${sam}`)).json()).toMatchObject({ lastCaughtUpOn: null });
  });

  // Spec: a resend with the action id after Undo changes nothing ("a retry after Undo can't redo it").
  it("doesn't let a resent keep redo what Undo put back", async () => {
    const actionId = randomUUID();
    const kept = changeOf(await keep(a, basketball, actionId));
    await undo(a, basketball, kept);
    expect((await keep(a, basketball, actionId)).json()).toMatchObject({ bubble: { state: "open" }, changeId: kept });
  });

  // "Undo on the paid one gives the next one kept its own award" (spec, Stars). Break: the second text left at 0.
  it("passes a friend's award on to the next one kept that day", async () => {
    const priya = await friend(a, "Priya");
    const first = (await make(a, { text: "Text about Friday", countsAs: "text", day: "2026-12-11", friendIds: [priya] })).json<{ id: string }>().id;
    const again = (await make(a, { text: "Say hi", countsAs: "text", day: "2026-12-10", friendIds: [priya] })).json<{ id: string }>().id;
    const paid = changeOf(await keep(a, first));
    // Kept a day early: a Text's 10, no bonus. A second Text to Priya that day pays nothing.
    expect((await keep(a, again)).json()).toMatchObject({ stars: { kind: 0, keptYourWord: 0 }, starTotal: 100 + 10 });
    await undo(a, first, paid);
    // The second was made on its day, so its own award is 10, no bonus; Basketball, early, 40.
    accounts.clock.now = later(20);
    expect((await keep(a, basketball)).json()).toMatchObject({ starTotal: 100 + 10 + 40 });
  });

  // Break: Undo of the first of three moves passing because the third put the promise back as the first left it.
  it("is too late after later moves, even ones that land where it left the promise", async () => {
    const first = changeOf(await move(a, basketball, "2026-12-13"));
    accounts.clock.now = later(1);
    await move(a, basketball, "2026-12-12");
    accounts.clock.now = later(2);
    await move(a, basketball, "2026-12-13");
    expect((await undo(a, basketball, first)).json()).toEqual({ error: "too_late" });
  });

  // Break: Undo bringing back a friend deleted since (a 500), instead of answering too late.
  it("is too late when someone the move took off has been deleted since", async () => {
    const priya = await friend(a, "Priya");
    const lunch = (await make(a, { text: "Lunch", day: "2026-12-12", friendIds: [sam, priya] })).json<{ id: string }>().id;
    const moved = changeOf(await call(a, "PATCH", `/v1/bubbles/${lunch}`, { day: "2026-12-13", friendIds: [sam], actionId: randomUUID() }));
    await call(a, "DELETE", `/v1/friends/${priya}`);
    expect((await undo(a, lunch, moved)).json()).toEqual({ error: "too_late" });
  });

  // Break: Undo bringing back someone a move took off as promised on its day, so their bonus is gone.
  it("brings back someone the move took off as they were promised, bonus and all", async () => {
    const priya = await friend(a, "Priya");
    const lunch = (await make(a, { text: "Lunch", day: "2026-12-12", friendIds: [sam, priya] })).json<{ id: string }>().id;
    const moved = changeOf(await call(a, "PATCH", `/v1/bubbles/${lunch}`, { day: "2026-12-13", friendIds: [sam], actionId: randomUUID() }));
    expect((await undo(a, lunch, moved)).json()).toMatchObject({ day: "2026-12-12", keptYourWord: true, friends: [{ id: sam }, { id: priya }] });
    // Kept on its day, Saturday: the bonus is only for its day.
    accounts.clock.now = new Date("2026-12-12T09:00:00Z");
    expect((await keep(a, lunch)).json()).toMatchObject({ stars: { kind: 80, keptYourWord: 20 } });
  });

  // Break: someone the move took off coming back last instead of in their old place.
  it("brings back someone the move took off in their old place", async () => {
    const priya = await friend(a, "Priya");
    const mom = await friend(a, "Mom");
    const lunch = (await make(a, { text: "Lunch", day: "2026-12-12", friendIds: [sam, priya, mom] })).json<{ id: string }>().id;
    const moved = changeOf(await call(a, "PATCH", `/v1/bubbles/${lunch}`, { day: "2026-12-13", friendIds: [sam, mom], actionId: randomUUID() }));
    expect((await undo(a, lunch, moved)).json()).toMatchObject({ friends: [{ id: sam }, { id: priya }, { id: mom }] });
  });

  // Break: the award lost when the promise it was passed on to is undone too (A paid, then B, then C).
  it("passes the award on again when the one it went to is undone", async () => {
    const priya = await friend(a, "Priya");
    const text = (day: string) => make(a, { text: "Say hi", countsAs: "text", day, friendIds: [priya] }).then((r) => r.json<{ id: string }>().id);
    const [first, second, third] = [await text("2026-12-11"), await text("2026-12-10"), await text("2026-12-10")];
    const paid = changeOf(await keep(a, first));
    accounts.clock.now = later(1);
    const secondKept = changeOf(await keep(a, second));
    accounts.clock.now = later(2);
    await keep(a, third);
    await undo(a, first, paid);
    await undo(a, second, secondKept);
    // Only the third is kept now, paid its own 10 (made on its day, no bonus); Basketball, early, 40.
    accounts.clock.now = later(20);
    expect((await keep(a, basketball)).json()).toMatchObject({ starTotal: 100 + 10 + 40 });
  });

  // Break: Undo of a move putting the day back over an edit made since (Sam taken off).
  it("is too late once anything has changed the promise since", async () => {
    const moved = changeOf(await move(a, basketball, "2026-12-13"));
    await call(a, "PATCH", `/v1/bubbles/${basketball}`, { text: "Hoops" });
    expect((await undo(a, basketball, moved)).json()).toEqual({ error: "too_late" });
  });

  // Break: a window longer than about 10 s, or undoing a change a later one replaced.
  it("is too late after 10 s, or after a later change", async () => {
    const first = changeOf(await move(a, basketball, "2026-12-13"));
    accounts.clock.now = later(11);
    expect((await undo(a, basketball, first)).json()).toEqual({ error: "too_late" });
    const second = changeOf(await move(a, basketball, "2026-12-14"));
    accounts.clock.now = later(12);
    const third = changeOf(await move(a, basketball, "2026-12-15"));
    expect((await undo(a, basketball, second)).json()).toEqual({ error: "too_late" });
    expect((await undo(a, basketball, third)).json()).toMatchObject({ day: "2026-12-14" });
  });

  // Spec F1: two accounts. Break: an Undo reaching a bubble or change by id alone.
  it("never lets B undo A's change", async () => {
    const moved = changeOf(await move(a, basketball, "2026-12-13"));
    const b = await signedUp("Europe/Paris");
    expect((await undo(b, basketball, moved)).statusCode).toBe(404);
    expect((await undo(a, basketball, "not-an-id")).statusCode).toBe(404);
    expect((await call(a, "PATCH", `/v1/bubbles/${basketball}`, {})).json()).toMatchObject({ bubble: { day: "2026-12-13" } });
  });
});
