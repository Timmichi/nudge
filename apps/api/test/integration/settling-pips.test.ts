import { randomUUID } from "node:crypto";
import pg from "pg";
import { afterAll, beforeAll, beforeEach, describe, expect, it } from "vitest";
import { checkInStore } from "../../src/modules/checkin/store.js";
import { testAccounts, type TestAccounts } from "../support/accounts.js";
import { promiseHelpers, type Signed } from "../support/promises.js";

// Pips when a day settles (nudge-rebuild-spec F7 "Pips"), on the real database with the clock faked. Every expected
// answer is the spec's, worked out by hand: a friend starts at 3 pips; up one for every 3 separate days you did
// something for them; down one for a broken promise or the day a rhythm runs out; back up when a make-up is kept within
// 7 days. Sam and Priya were added Tue Dec 1 2026 (Paris) with a 14-day rhythm, so Sam's runs out on Tue Dec 15.
const pool = new pg.Pool({ connectionString: process.env.DATABASE_URL, max: 2 });
const store = checkInStore(pool);
let accounts: TestAccounts;
const { call, signedUp, friend, make } = promiseHelpers(() => accounts);
const at = (iso: string) => new Date(iso);
const onDay = (day: string) => at(`${day}T09:00:00Z`);
// 3 AM in Paris the day after `day`.
const after = (day: string) => {
  const next = at(`${day}T02:00:00Z`);
  next.setUTCDate(next.getUTCDate() + 1);
  return next;
};
const DEC_1 = onDay("2026-12-01");

let a: Signed;
let sam: string;
let priya: string;

const settle = (now: Date) => store.settleDue({ id: a.id, timeZone: "Europe/Paris", daysAhead: 0 }, now);
// The days that moved a pip, as "day friend from→to reason".
const moved = async (now: Date) =>
  (await settle(now)).flatMap((d) =>
    d.pips.map((p) => `${d.day} ${p.friendId === sam ? "Sam" : "Priya"} ${String(p.from)}→${String(p.to)} ${p.reason}`),
  );
const pipsOf = async (id: string) => (await pool.query<{ pips: number }>("select pips from friends where id = $1", [id])).rows[0]?.pips;
const keptOn = async (day: string, friendIds: string[] = [sam]) => {
  accounts.clock.now = onDay(day);
  const id = (await make(a, { day, friendIds })).json<{ id: string }>().id;
  await call(a, "POST", `/v1/bubbles/${id}/done`, { actionId: randomUUID() });
  return id;
};

beforeAll(async () => {
  accounts = await testAccounts(pool);
});

beforeEach(async () => {
  accounts.clock.now = DEC_1;
  a = await signedUp("Europe/Paris");
  sam = await friend(a, "Sam");
  priya = await friend(a, "Priya");
  // Made at the faked time: the account, both friends and their first pips row.
  await pool.query("update users set created_at = $2 where id = $1", [a.id, DEC_1]);
  await pool.query("update friends set created_at = $2 where user_id = $1", [a.id, DEC_1]);
  await pool.query("update pip_changes set at = $2 where user_id = $1", [a.id, DEC_1]);
});

afterAll(async () => {
  await accounts.app.close();
  await pool.end();
});

describe("pips when a day settles", () => {
  // Break: a pip for every day instead of every third, Priya gaining from Sam's days, or the count never resetting.
  it("gives Sam a pip on the third separate day you did something for them", async () => {
    await keptOn("2026-12-10");
    await keptOn("2026-12-10");
    await keptOn("2026-12-11");
    await keptOn("2026-12-12");
    expect(await moved(after("2026-12-12"))).toEqual(["2026-12-12 Sam 3→4 earned"]);
    expect([await pipsOf(sam), await pipsOf(priya)]).toEqual([4, 3]);
    const history = await pool.query<{ at: Date }>("select at from pip_changes where friend_id = $1 and reason = 'earned'", [sam]);
    // Counted on the day it happened: the last second before it ended.
    expect(history.rows).toEqual([{ at: at("2026-12-13T01:59:59Z") }]);
  });

  // "Down one for a broken promise." Break: the loss going to everyone, or not tied to the promise.
  it("takes a pip from Sam for a broken promise, and gives it back when the make-up is kept", async () => {
    accounts.clock.now = onDay("2026-12-10");
    const basketball = (await make(a, { day: "2026-12-10", friendIds: [sam] })).json<{ id: string }>().id;
    await call(a, "POST", `/v1/bubbles/${basketball}/call-off`, { actionId: randomUUID(), countsAsBroken: true });
    const makeUp = randomUUID();
    await call(a, "POST", `/v1/bubbles/${basketball}/new-day`, { id: makeUp, day: "2026-12-12" });
    await pool.query("update bubbles set created_at = $2 where id = $1", [makeUp, onDay("2026-12-10")]);
    expect(await moved(after("2026-12-10"))).toEqual(["2026-12-10 Sam 3→2 broken_promise"]);
    const loss = await pool.query("select bubble_id from pip_changes where friend_id = $1 and reason = 'broken_promise'", [sam]);
    expect(loss.rows).toEqual([{ bubble_id: basketball }]);
    accounts.clock.now = onDay("2026-12-12");
    await call(a, "POST", `/v1/bubbles/${makeUp}/done`, { actionId: randomUUID() });
    expect(await moved(after("2026-12-12"))).toEqual(["2026-12-12 Sam 2→3 made_up"]);
    expect(await pipsOf(priya)).toBe(3);
  });

  // Review of #366: a make-up's pip back isn't a gain, so the days before it still count toward the next pip ("up one
  // for every 3 separate days"): Thu, Fri (the make-up) and Sat. Break: the made_up change restarting the count.
  it("keeps counting toward the next pip across a make-up", async () => {
    accounts.clock.now = onDay("2026-12-08");
    const basketball = (await make(a, { day: "2026-12-08", friendIds: [sam] })).json<{ id: string }>().id;
    await call(a, "POST", `/v1/bubbles/${basketball}/call-off`, { actionId: randomUUID(), countsAsBroken: true });
    const makeUp = randomUUID();
    await call(a, "POST", `/v1/bubbles/${basketball}/new-day`, { id: makeUp, day: "2026-12-11" });
    await pool.query("update bubbles set created_at = $2 where id = $1", [makeUp, onDay("2026-12-08")]);
    expect(await moved(after("2026-12-08"))).toEqual(["2026-12-08 Sam 3→2 broken_promise"]);
    await keptOn("2026-12-10");
    accounts.clock.now = onDay("2026-12-11");
    await call(a, "POST", `/v1/bubbles/${makeUp}/done`, { actionId: randomUUID() });
    await keptOn("2026-12-12");
    expect(await moved(after("2026-12-12"))).toEqual([
      "2026-12-11 Sam 2→3 made_up",
      "2026-12-12 Sam 3→4 earned",
    ]);
  });

  // Review of #366: a day settling late is judged as it was. Priya, weekly, due Tue Dec 8, is a week overdue on Tue
  // Dec 15; a promise for Thu Dec 17 made on Wed Dec 16 didn't exist then. Break: it covering Tuesday after the fact.
  it("doesn't let a promise made later cover a day settling late", async () => {
    await pool.query("update friends set rhythm_days = 7 where id = $1", [priya]);
    await pool.query("update friends set rhythm_days = null where id = $1", [sam]);
    expect(await moved(after("2026-12-14"))).toEqual(["2026-12-08 Priya 3→2 rhythm_ran_out"]);
    accounts.clock.now = onDay("2026-12-16");
    const dinner = (await make(a, { day: "2026-12-17", friendIds: [priya] })).json<{ id: string }>().id;
    await pool.query("update bubbles set created_at = $2 where id = $1", [dinner, onDay("2026-12-16")]);
    expect(await moved(after("2026-12-15"))).toEqual(["2026-12-15 Priya 2→1 overdue"]);
  });

  // "Down one … the day a rhythm runs out." Break: the loss a day early or late, or for a friend with no rhythm.
  it("takes a pip the day Sam's rhythm runs out, not from Priya with none", async () => {
    await pool.query("update friends set rhythm_days = null where id = $1", [priya]);
    expect(await moved(after("2026-12-14"))).toEqual([]);
    expect(await moved(after("2026-12-15"))).toEqual(["2026-12-15 Sam 3→2 rhythm_ran_out"]);
    expect(await pipsOf(priya)).toBe(3);
  });
});
