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

  // "A day picked from Another date… beyond those 7 days is a new promise with no pip back" (F4). Sam's Tuesday promise
  // breaks; the new day picked is Jan 12, kept early on Wednesday. Break: the far make-up cancelling the loss.
  it("gives no pip back for a make-up picked beyond the next 7 days", async () => {
    accounts.clock.now = onDay("2026-12-08");
    const basketball = (await make(a, { day: "2026-12-08", friendIds: [sam] })).json<{ id: string }>().id;
    await call(a, "POST", `/v1/bubbles/${basketball}/call-off`, { actionId: randomUUID(), countsAsBroken: true });
    const later = randomUUID();
    await call(a, "POST", `/v1/bubbles/${basketball}/new-day`, { id: later, day: "2027-01-12" });
    await pool.query("update bubbles set created_at = $2 where id = $1", [later, onDay("2026-12-08")]);
    accounts.clock.now = onDay("2026-12-09");
    await call(a, "POST", `/v1/bubbles/${later}/done`, { actionId: randomUUID() });
    expect(await moved(after("2026-12-09"))).toEqual(["2026-12-08 Sam 3→2 broken_promise"]);
  });

  // CodeRabbit on #371: a nudge turned into a promise covers days from when it was promised, not from when the nudge
  // was made. Priya, weekly, ran out Tue Dec 8; her nudge from Thu Dec 10 is promised on Wed Dec 16, after the overdue
  // Tue Dec 15 ended. Break: that promise saving Tuesday's pip.
  it("doesn't let a promise made from an older nudge cover a day before it was promised", async () => {
    await pool.query("update friends set rhythm_days = 7 where id = $1", [priya]);
    await pool.query("update friends set rhythm_days = null where id = $1", [sam]);
    const made = await pool.query<{ id: string }>(
      `insert into bubbles (kind, nudge_type, text, counts_as, day, due_on, created_at, written_by)
       values ('nudge', 'rhythm', 'Send that playlist', 'text', '2026-12-10', '2026-12-08', $1, 'nudge') returning id`,
      [onDay("2026-12-10")],
    );
    const playlist = made.rows[0]?.id ?? "";
    await pool.query("insert into bubble_members (bubble_id, user_id, friend_id, nudge_key) values ($1, $2, $3, $4)", [playlist, a.id, priya, `rhythm:${priya}`]);
    accounts.clock.now = onDay("2026-12-16");
    expect((await call(a, "POST", `/v1/bubbles/${playlist}/promise`, { day: "2026-12-17" })).statusCode).toBe(200);
    expect(await moved(after("2026-12-15"))).toEqual(["2026-12-08 Priya 3→2 rhythm_ran_out", "2026-12-15 Priya 2→1 overdue"]);
  });

  // CodeRabbit on #357: the day you add Sam counts toward his first pip. Break: Dec 1 left out, so no pip on Dec 3.
  it("counts the day a friend was added toward their first pip", async () => {
    await keptOn("2026-12-01");
    await keptOn("2026-12-02");
    await keptOn("2026-12-03");
    expect(await moved(after("2026-12-03"))).toEqual(["2026-12-03 Sam 3→4 earned"]);
  });

  // "I went anyway … never changes their pips" (main spec F4; CodeRabbit on #357). Break: three days of Sam cancelling
  // earning him a pip.
  it("doesn't count I went anyway toward a pip", async () => {
    for (const day of ["2026-12-10", "2026-12-11", "2026-12-12"]) {
      accounts.clock.now = onDay(day);
      const id = (await make(a, { day, friendIds: [sam] })).json<{ id: string }>().id;
      await pool.query("update bubble_members set state = 'friend_cancelled', done_on = $2 where bubble_id = $1", [id, day]);
    }
    expect(await moved(after("2026-12-12"))).toEqual([]);
  });

  // "A broken promise made up cancels its own loss" (F4), so its day counts toward the next pip again (CodeRabbit on
  // #368): Tue (something else kept), Wed (the make-up) and Thu. Break: the made-up day left out.
  it("counts a day whose broken promise was made up toward the next pip", async () => {
    accounts.clock.now = onDay("2026-12-08");
    const basketball = (await make(a, { day: "2026-12-08", friendIds: [sam] })).json<{ id: string }>().id;
    await call(a, "POST", `/v1/bubbles/${basketball}/call-off`, { actionId: randomUUID(), countsAsBroken: true });
    const makeUp = randomUUID();
    await call(a, "POST", `/v1/bubbles/${basketball}/new-day`, { id: makeUp, day: "2026-12-09" });
    await keptOn("2026-12-08");
    accounts.clock.now = onDay("2026-12-09");
    await call(a, "POST", `/v1/bubbles/${makeUp}/done`, { actionId: randomUUID() });
    await keptOn("2026-12-10");
    expect(await moved(after("2026-12-10"))).toEqual(["2026-12-10 Sam 3→4 earned"]);
  });

  // CodeRabbit on #371: a promise for the overdue day that broke that day doesn't cover it, made up or not. Priya,
  // weekly, ran out Tue Dec 8; Tue Dec 15 is overdue. Break: the made-up promise keeping her pip.
  it("doesn't let a promise broken on an overdue day cover it", async () => {
    await pool.query("update friends set rhythm_days = 7 where id = $1", [priya]);
    await pool.query("update friends set rhythm_days = null where id = $1", [sam]);
    expect(await moved(after("2026-12-14"))).toEqual(["2026-12-08 Priya 3→2 rhythm_ran_out"]);
    accounts.clock.now = onDay("2026-12-15");
    const dinner = (await make(a, { day: "2026-12-15", friendIds: [priya] })).json<{ id: string }>().id;
    await call(a, "POST", `/v1/bubbles/${dinner}/call-off`, { actionId: randomUUID(), countsAsBroken: true });
    // Made up the next day (picked then, so it never covered Tuesday itself).
    accounts.clock.now = onDay("2026-12-16");
    const makeUp = randomUUID();
    await call(a, "POST", `/v1/bubbles/${dinner}/new-day`, { id: makeUp, day: "2026-12-16" });
    await pool.query("update bubbles set created_at = $2 where id = $1", [makeUp, onDay("2026-12-16")]);
    await call(a, "POST", `/v1/bubbles/${makeUp}/done`, { actionId: randomUUID() });
    expect(await moved(after("2026-12-15"))).toEqual(["2026-12-15 Priya 2→1 overdue"]);
  });

  // CodeRabbit on #357: a break that starts after the day leaves that day as it was. Sam's rhythm runs out Tue Dec 15;
  // his break starts Thu Dec 17. Break: the later break hiding Tuesday's loss.
  it("takes the pip for a rhythm that ran out before a break started", async () => {
    await pool.query("update friends set rhythm_days = null where id = $1", [priya]);
    await pool.query("update friends set break_started_on = '2026-12-17', break_until = '2026-12-25' where id = $1", [sam]);
    expect(await moved(after("2026-12-15"))).toEqual(["2026-12-15 Sam 3→2 rhythm_ran_out"]);
  });

  // CodeRabbit on #371: a catch-up counts the same whichever way it's read; the friend row keeps a deleted bubble's
  // catch-up, so settling does too. Sam was caught up Thu Dec 10 (then deleted) and Wed Dec 16. Break: Dec 15 losing a
  // pip only because a later catch-up moved the friend row.
  it("reads an earlier catch-up the same after a later one", async () => {
    await pool.query("update friends set rhythm_days = null where id = $1", [priya]);
    const thursday = await keptOn("2026-12-10");
    await pool.query("update bubbles set deleted_at = now() where id = $1", [thursday]);
    await keptOn("2026-12-16");
    expect(await moved(after("2026-12-15"))).toEqual([]);
  });

  // "Down one … the day a rhythm runs out." Break: the loss a day early or late, or for a friend with no rhythm.
  it("takes a pip the day Sam's rhythm runs out, not from Priya with none", async () => {
    await pool.query("update friends set rhythm_days = null where id = $1", [priya]);
    expect(await moved(after("2026-12-14"))).toEqual([]);
    expect(await moved(after("2026-12-15"))).toEqual(["2026-12-15 Sam 3→2 rhythm_ran_out"]);
    expect(await pipsOf(priya)).toBe(3);
  });
});
