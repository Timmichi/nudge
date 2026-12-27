import { randomUUID } from "node:crypto";
import type { LightMyRequestResponse } from "fastify";
import pg from "pg";
import { afterAll, beforeAll, beforeEach, describe, expect, it } from "vitest";
import { testAccounts, type TestAccounts } from "../support/accounts.js";
import { promiseHelpers, type Signed } from "../support/promises.js";

// The star ledger kept in step with stars_earned (specs/008-stars-streak, "Moving to the ledger", task 1): done,
// "We caught up" and Undo write star_events beside stars_earned; wipes keep the ledger's rows; the total is the same
// read either way. Expected values from the spec's star table: a Text 10, a Call 20, a Meet up 40, Kept your word 10.
const pool = new pg.Pool({ connectionString: process.env.DATABASE_URL, max: 2 });
let accounts: TestAccounts;
const { call, signedUp, friend, make } = promiseHelpers(() => accounts);
const idOf = (res: LightMyRequestResponse) => res.json<{ id: string }>().id;
const changeOf = (res: LightMyRequestResponse) => res.json<{ changeId: string }>().changeId;
const keep = (who: Signed, id: string, body: object = {}) => call(who, "POST", `/v1/bubbles/${id}/done`, { actionId: randomUUID(), ...body });
const undo = (who: Signed, id: string, changeId: string) => call(who, "POST", `/v1/bubbles/${id}/undo`, { changeId });
const caughtUp = (who: Signed, friendId: string, body: object = {}) =>
  call(who, "POST", `/v1/friends/${friendId}/caught-up`, { id: randomUUID(), countsAs: "call", ...body });

// What your bubbles put in the ledger (the first friend's 100 has its own tests), and both totals: the ledger's and
// today's (stars_from_wiped plus every row's stars_earned).
async function ledger(who: Signed) {
  const rows = await pool.query<{ friend: string | null; bubble: string | null; reason: string; amount: number; kind: string; day: string }>(
    `select friend_id as friend, bubble_id as bubble, reason, amount, kind, day::text from star_events
     where user_id = $1 and reason <> 'first_friend' order by day, reason, amount desc`,
    [who.id],
  );
  const totals = await pool.query<{ ledger: number; counter: number }>(
    `select coalesce((select sum(amount) from star_events where user_id = u.id and reason <> 'first_friend'), 0)::int as ledger,
            (u.stars_from_wiped + coalesce((select sum(stars_earned) from bubble_members where user_id = u.id), 0))::int as counter
     from users u where u.id = $1`,
    [who.id],
  );
  return { rows: rows.rows, ...totals.rows[0] };
}

// Thursday 10 December 2026, 10 am in Paris.
const thursday = new Date("2026-12-10T09:00:00Z");
let a: Signed;
let sam: string;

beforeAll(async () => {
  accounts = await testAccounts(pool, { stagingRoutes: true });
});

beforeEach(async () => {
  accounts.clock.now = thursday;
  a = await signedUp("Europe/Paris");
  sam = await friend(a, "Sam");
});

afterAll(async () => {
  await accounts.app.close();
  await pool.end();
});

describe("the star ledger", () => {
  // Break: the bonus left out of the ledger or folded into the kind's row, a row on the wrong day or friend, or Undo
  // leaving its rows behind.
  it("takes a kept promise's kind and bonus as two rows, and Undo takes them back", async () => {
    const coffee = idOf(await make(a, { text: "Coffee", countsAs: "text", day: "2026-12-11", friendIds: [sam] }));
    // Kept on its day: Kept your word is only for its day (Tim, 2026-12-16).
    accounts.clock.now = new Date("2026-12-11T09:00:00Z");
    const kept = await keep(a, coffee);
    expect(kept.json()).toMatchObject({ stars: { kind: 10, keptYourWord: 10 }, starTotal: 100 + 20 });
    expect(await ledger(a)).toEqual({
      rows: [
        { friend: sam, bubble: coffee, reason: "kept_your_word", amount: 10, kind: "text", day: "2026-12-11" },
        { friend: sam, bubble: coffee, reason: "kind", amount: 10, kind: "text", day: "2026-12-11" },
      ],
      ledger: 20,
      counter: 20,
    });
    await undo(a, coffee, changeOf(kept));
    expect(await ledger(a)).toEqual({ rows: [], ledger: 0, counter: 0 });
  });

  // Break: one row for the whole bubble, so the second friend's stars are lost or clash with the first's.
  it("gives each friend on a kept bubble their own row", async () => {
    const priya = await friend(a, "Priya");
    const lunch = idOf(await make(a, { text: "Lunch", countsAs: "meet_up", day: "2026-12-10", friendIds: [sam, priya] }));
    await keep(a, lunch);
    const { rows, ledger: total, counter } = await ledger(a);
    expect(rows.map((r) => [r.friend, r.reason, r.amount]).sort()).toEqual([
      [priya, "kind", 40],
      [sam, "kind", 40],
    ].sort());
    expect([total, counter]).toEqual([80, 80]);
  });

  // Break: "We caught up" not in the ledger, counted on the day it was told instead of the day it happened, or its
  // Undo leaving the row.
  it("takes a catch-up on the day it happened, and its Undo takes it back", async () => {
    const told = await caughtUp(a, sam, { day: "2026-12-08" });
    const bubble = told.json<{ bubble: { id: string } }>().bubble.id;
    expect(await ledger(a)).toEqual({
      rows: [{ friend: sam, bubble, reason: "kind", amount: 20, kind: "call", day: "2026-12-08" }],
      ledger: 20,
      counter: 20,
    });
    await undo(a, bubble, changeOf(told));
    expect(await ledger(a)).toEqual({ rows: [], ledger: 0, counter: 0 });
  });

  // Break: the award passed on in stars_earned but not in the ledger (still 0 there).
  it("follows an award Undo passes on to the next one kept", async () => {
    const first = idOf(await make(a, { text: "Say hi", countsAs: "text", day: "2026-12-11", friendIds: [sam] }));
    const again = idOf(await make(a, { text: "Ask about work", countsAs: "text", day: "2026-12-10", friendIds: [sam] }));
    const paid = await keep(a, first);
    await keep(a, again);
    // Kept a day early: a Text's 10, no bonus (Tim, 2026-12-16); a second Text to Sam that day pays nothing.
    expect((await ledger(a)).ledger).toBe(10);
    await undo(a, first, changeOf(paid));
    // The second was made on its day, so its own award is 10, no bonus.
    expect(await ledger(a)).toEqual({
      rows: [{ friend: sam, bubble: again, reason: "kind", amount: 10, kind: "text", day: "2026-12-10" }],
      ledger: 10,
      counter: 10,
    });
  });

  // Break: a wipe taking its rows out of the ledger (the total drops), or a wipe failing on the ledger's foreign keys.
  it("keeps the stars of a wiped bubble and a wiped friend", async () => {
    const priya = await friend(a, "Priya");
    const lunch = idOf(await make(a, { text: "Lunch", countsAs: "meet_up", day: "2026-12-12", friendIds: [sam, priya] }));
    await keep(a, lunch, { friendIds: [sam] });
    await call(a, "DELETE", `/v1/bubbles/${lunch}`);
    expect((await call(a, "DELETE", `/v1/recently-deleted/bubbles/${lunch}`)).statusCode).toBe(204);
    await caughtUp(a, priya);
    await call(a, "DELETE", `/v1/friends/${priya}`);
    expect((await call(a, "DELETE", `/v1/recently-deleted/friends/${priya}`)).statusCode).toBe(204);
    // Sam's part of Lunch (40, kept early so no bonus) and the call with Priya (20), all still in the ledger.
    expect(await ledger(a)).toEqual({
      rows: [
        { friend: sam, bubble: null, reason: "kind", amount: 40, kind: "meet_up", day: "2026-12-10" },
        { friend: priya, bubble: null, reason: "kind", amount: 20, kind: "call", day: "2026-12-10" },
      ],
      ledger: 60,
      counter: 60,
    });
  });

  // "The ledger total never reads the counter" (task 2). Break: the total still adding stars_from_wiped.
  it("gives your total from the ledger alone", async () => {
    await caughtUp(a, sam);
    await pool.query("update users set stars_from_wiped = stars_from_wiped + 500 where id = $1", [a.id]);
    expect((await caughtUp(a, sam, { countsAs: "text", day: "2026-12-09" })).json()).toMatchObject({ starTotal: 100 + 20 + 10 });
  });

  // Break: Start over leaving its bubbles' rows in the ledger (the ledger above today's total), or taking the stars
  // of a wiped friend with them (below it).
  it("lets Start over clear your bubbles' stars and keep what was wiped", async () => {
    const priya = await friend(a, "Priya");
    await caughtUp(a, priya);
    await call(a, "DELETE", `/v1/friends/${priya}`);
    await call(a, "DELETE", `/v1/recently-deleted/friends/${priya}`);
    await caughtUp(a, sam, { countsAs: "text" });
    expect((await call(a, "POST", "/v1/debug/start-over")).statusCode).toBe(200);
    expect(await ledger(a)).toEqual({
      rows: [{ friend: priya, bubble: null, reason: "kind", amount: 20, kind: "call", day: "2026-12-10" }],
      ledger: 20,
      counter: 20,
    });
  });
});
