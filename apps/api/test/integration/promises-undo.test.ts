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
    const moved = changeOf(await call(a, "PATCH", `/v1/bubbles/${basketball}`, { day: "2026-12-13" }));
    accounts.clock.now = later(9);
    const undone = await undo(a, basketball, moved);
    expect(undone.json()).toMatchObject({ day: "2026-12-12", keptYourWord: true });
    expect((await undo(a, basketball, moved)).json()).toEqual(undone.json());
  });

  // Break: the answers, the catch-up or the stars not put back.
  it("puts a done back: open again, Sam's catch-up gone, the stars with it", async () => {
    const kept = changeOf(await call(a, "POST", `/v1/bubbles/${basketball}/done`));
    expect((await undo(a, basketball, kept)).json()).toMatchObject({ state: "open", friends: [{ state: "open", doneOn: null }] });
    expect((await call(a, "GET", `/v1/friends/${sam}`)).json()).toMatchObject({ lastCaughtUpOn: null });
    accounts.clock.now = later(20);
    expect((await call(a, "POST", `/v1/bubbles/${basketball}/done`)).json()).toMatchObject({ starTotal: 120 });
  });

  // Break: Undo clearing Sam's catch-up though Coffee with Sam, kept the same day, still stands.
  it("keeps Sam caught up when something else kept with him that day still stands", async () => {
    const coffee = (await make(a, { text: "Coffee", countsAs: "text", day: "2026-12-11", friendIds: [sam] })).json<{ id: string }>().id;
    const kept = changeOf(await call(a, "POST", `/v1/bubbles/${basketball}/done`));
    accounts.clock.now = later(1);
    await call(a, "POST", `/v1/bubbles/${coffee}/done`);
    await undo(a, basketball, kept);
    expect((await call(a, "GET", `/v1/friends/${sam}`)).json()).toMatchObject({ lastCaughtUpOn: "2026-12-10" });
  });

  // Break: a window longer than about 10 s, or undoing a change a later one replaced.
  it("is too late after 10 s, or after a later change", async () => {
    const first = changeOf(await call(a, "PATCH", `/v1/bubbles/${basketball}`, { day: "2026-12-13" }));
    accounts.clock.now = later(11);
    expect((await undo(a, basketball, first)).json()).toEqual({ error: "too_late" });
    const second = changeOf(await call(a, "PATCH", `/v1/bubbles/${basketball}`, { day: "2026-12-14" }));
    accounts.clock.now = later(12);
    const third = changeOf(await call(a, "PATCH", `/v1/bubbles/${basketball}`, { day: "2026-12-15" }));
    expect((await undo(a, basketball, second)).json()).toEqual({ error: "too_late" });
    expect((await undo(a, basketball, third)).json()).toMatchObject({ day: "2026-12-14" });
  });

  // Spec F1: two accounts. Break: an Undo reaching a bubble or change by id alone.
  it("never lets B undo A's change", async () => {
    const moved = changeOf(await call(a, "PATCH", `/v1/bubbles/${basketball}`, { day: "2026-12-13" }));
    const b = await signedUp("Europe/Paris");
    expect((await undo(b, basketball, moved)).statusCode).toBe(404);
    expect((await undo(a, basketball, "not-an-id")).statusCode).toBe(404);
    expect((await call(a, "PATCH", `/v1/bubbles/${basketball}`, {})).json()).toMatchObject({ bubble: { day: "2026-12-13" } });
  });
});
