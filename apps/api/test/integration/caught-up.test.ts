import { randomUUID } from "node:crypto";
import pg from "pg";
import { afterAll, beforeAll, beforeEach, describe, expect, it } from "vitest";
import { testAccounts, type TestAccounts } from "../support/accounts.js";
import { promiseHelpers, type Signed } from "../support/promises.js";

// POST /v1/friends/:id/caught-up, "We caught up" (specs/005-promises, decision 14; the founder's addition of
// 2026-12-07: a day up to 6 days back, counted on the day it happened). Expected from the spec: a done bubble of kind
// caught_up, the kind's stars (a Call 20; Leo, the first friend, gave 100), the friend caught up on that day, made once.
const pool = new pg.Pool({ connectionString: process.env.DATABASE_URL, max: 2 });
let accounts: TestAccounts;
const { call, signedUp, friend } = promiseHelpers(() => accounts);
const caughtUp = (who: Signed, friendId: string, body: object) =>
  call(who, "POST", `/v1/friends/${friendId}/caught-up`, { id: randomUUID(), countsAs: "call", ...body });
const lastCaughtUp = async (who: Signed, id: string) =>
  (await call(who, "GET", `/v1/friends/${id}`)).json<{ lastCaughtUpOn: string | null }>().lastCaughtUpOn;

// Thursday 10 December 2026, 10 am in Paris.
let a: Signed;
let leo: string;

beforeAll(async () => {
  accounts = await testAccounts(pool);
});

beforeEach(async () => {
  accounts.clock.now = new Date("2026-12-10T09:00:00Z");
  a = await signedUp("Europe/Paris");
  leo = await friend(a, "Leo");
});

afterAll(async () => {
  await accounts.app.close();
  await pool.end();
});

describe("POST /v1/friends/:id/caught-up", () => {
  // specs/022-ways-to-catch-up: Pray for them earns 10, and it's taken even while it's off in Settings. Break: one of the
  // database's checks (the bubble's or its star row's) not letting the new kind in.
  it("takes Pray for them, and it earns 10", async () => {
    const a = await signedUp("Europe/Paris");
    const res = await caughtUp(a, await friend(a, "Sam"), { countsAs: "pray_for_them" });
    expect(res.statusCode).toBe(201);
    expect(res.json()).toMatchObject({ bubble: { countsAs: "pray_for_them", stars: 10 } });
  });

  // Break: not done, the wrong stars, the catch-up not written, missing from Today's done list, or paid twice.
  it("makes a done bubble today, pays its kind, catches Leo up, once", async () => {
    const id = randomUUID();
    const made = await caughtUp(a, leo, { id, details: "New job at the bakery" });
    expect(made.statusCode).toBe(201);
    expect(made.json()).toMatchObject({
      bubble: { id, kind: "caught_up", text: "Caught up", details: "New job at the bakery", state: "done", day: "2026-12-10" },
      stars: { kind: 20, keptYourWord: 0 },
      starTotal: 100 + 20,
    });
    expect(await lastCaughtUp(a, leo)).toBe("2026-12-10");
    const today = (await call(a, "GET", "/v1/today")).json<{ days: { bubbles: { id: string; label: string }[]; done: number }[] }>();
    expect([today.days[0]?.bubbles.map((b) => [b.id, b.label]), today.days[0]?.done]).toEqual([[[id, "We caught up"]], 1]);
    const again = await caughtUp(a, leo, { id, details: "New job at the bakery" });
    expect([again.statusCode, again.json()]).toEqual([200, made.json()]);
    // Resent after a week, its day out of reach now: still the one made. With another friend: not a resend.
    accounts.clock.now = new Date("2026-12-17T09:00:00Z");
    expect((await caughtUp(a, leo, { id, day: "2026-12-10" })).statusCode).toBe(200);
    expect((await caughtUp(a, await friend(a, "Sam"), { id })).json()).toEqual({ error: "id_taken" });
  });

  // Break: a catch-up whose id is already the action id of a keep failing to save (the unique action id).
  it("saves a catch-up whose id was an earlier action's id", async () => {
    const lunch = (await call(a, "POST", "/v1/bubbles", { id: randomUUID(), text: "Lunch", countsAs: "meet_up", day: "2026-12-10", friendIds: [leo] })).json<{ id: string }>().id;
    const actionId = randomUUID();
    await call(a, "POST", `/v1/bubbles/${lunch}/done`, { actionId });
    expect((await caughtUp(a, leo, { id: actionId })).statusCode).toBe(201);
  });

  // Spec: "Undo turns its row cancelled, which hides it, takes back its stars and works out last_caught_up_on again".
  // Break: no changeId to undo with, or Undo leaving the stars or Leo's catch-up.
  it("is undone from the done pill", async () => {
    const id = randomUUID();
    const made = await caughtUp(a, leo, { id });
    const undone = await call(a, "POST", `/v1/bubbles/${id}/undo`, { changeId: made.json<{ changeId: string }>().changeId });
    expect(undone.json()).toMatchObject({ friends: [{ state: "cancelled", doneOn: null }] });
    expect(await lastCaughtUp(a, leo)).toBeNull();
    const today = (await call(a, "GET", "/v1/today")).json<{ days: { bubbles: unknown[] }[] }>();
    expect(today.days[0]?.bubbles).toEqual([]);
    expect((await caughtUp(a, leo, { id })).json()).toMatchObject({ stars: { kind: 0 }, starTotal: 100 });
  });

  // Counted on the day it happened. Break: the rhythm moved to today, or moved back by an older catch-up.
  it("counts a catch-up up to 6 days back on its day", async () => {
    // Sent with its id in capitals, as some phones write UUIDs: the same stars. Break: an id compared as typed.
    const made = await caughtUp(a, leo, { id: randomUUID().toUpperCase(), day: "2026-12-07", countsAs: "meet_up", text: "Dinner" });
    expect(made.json()).toMatchObject({
      bubble: { day: "2026-12-07", text: "Dinner", friends: [{ doneOn: "2026-12-07" }] },
      stars: { kind: 40, keptYourWord: 0 },
      starTotal: 100 + 40,
    });
    expect(await lastCaughtUp(a, leo)).toBe("2026-12-07");
    expect((await caughtUp(a, leo, { day: "2026-12-04" })).statusCode).toBe(201);
    expect(await lastCaughtUp(a, leo)).toBe("2026-12-07");
  });

  // Break: a future day, or one older than the check-in's 7 days.
  it.each([["8 days back", "2026-12-02"], ["7 days back", "2026-12-03"], ["tomorrow", "2026-12-11"]])(
    "refuses %s",
    async (_case, day) => {
      expect((await caughtUp(a, leo, { day })).statusCode).toBe(400);
    },
  );
});

// Spec F1: two accounts. Break: a catch-up for someone else's friend.
it("never lets B catch up with A's friend", async () => {
  const b = await signedUp("Europe/Paris");
  expect((await caughtUp(b, leo, {})).statusCode).toBe(404);
  expect((await caughtUp(b, "not-an-id", {})).statusCode).toBe(404);
  expect(await lastCaughtUp(a, leo)).toBeNull();
});
