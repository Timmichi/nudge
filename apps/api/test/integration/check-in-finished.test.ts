import { randomUUID } from "node:crypto";
import pg from "pg";
import { afterAll, beforeAll, beforeEach, describe, expect, it } from "vitest";
import { testAccounts, type TestAccounts } from "../support/accounts.js";
import { promiseHelpers, type Signed } from "../support/promises.js";

// Finishing the check-in (specs/008-stars-streak "Finishing the check-in" and "The API"; Tim OK'd 2026-12-20): GET
// /v1/today's finished, and POST /v1/check-in/finished/seen. End to end on the real database with the clock faked.
// Expected answers are the spec's, worked out by hand: Sam starts at 3 pips, a broken promise takes one, a day cleared
// with something done for someone adds one to the streak and a quiet day adds none. Paris days, from Sat Dec 12 2026.
const pool = new pg.Pool({ connectionString: process.env.DATABASE_URL, max: 2 });
let accounts: TestAccounts;
const { call, signedUp, friend, make } = promiseHelpers(() => accounts);
const at = (iso: string) => new Date(iso);
const SAT = "2026-12-12";
const SUN = "2026-12-13";
const MON = "2026-12-14";

let a: Signed;
let sam: string;

interface Finished {
  day: string;
  cleared: boolean;
  streak: { from: number; to: number };
  pips: { friendId: string; from: number; to: number }[];
}
const finished = async (who: Signed) => (await call(who, "GET", "/v1/today")).json<{ finished: Finished | null }>().finished;
const tap = (who: Signed, bubbleId: string, friendId: string | null, day: string, answer: string) =>
  call(who, "POST", "/v1/check-in/answers", { bubbleId, friendId, day, answer, actionId: randomUUID() });
const seen = (who: Signed, day: string) => call(who, "POST", "/v1/check-in/finished/seen", { day });
const promise = async (day: string, friendIds: string[]) => (await make(a, { day, friendIds })).json<{ id: string }>().id;
const pipChange = (friendId: string, from: number, to: number, reason: string, when: string) =>
  pool.query("insert into pip_changes (user_id, friend_id, from_pips, to_pips, reason, at) values ($1, $2, $3, $4, $5, $6)", [
    a.id,
    friendId,
    from,
    to,
    reason,
    at(when),
  ]);

beforeAll(async () => {
  accounts = await testAccounts(pool);
});

beforeEach(async () => {
  accounts.clock.now = at("2026-12-12T09:00:00Z");
  a = await signedUp("Europe/Paris");
  sam = await friend(a, "Sam");
  // Joined the Saturday, so settling starts there.
  await pool.query("update users set created_at = $2 where id = $1", [a.id, accounts.clock.now]);
});

afterAll(async () => {
  await accounts.app.close();
  await pool.end();
});

describe("finishing the check-in", () => {
  // "Monday cleared · 42", and it plays once. Break: the moment missing, or playing again after the app showed it.
  it("tells Today a day cleared, once", async () => {
    const id = await promise(SAT, [sam]);
    accounts.clock.now = at("2026-12-13T09:00:00Z");
    await tap(a, id, sam, SAT, "yes");
    expect(await finished(a)).toBeNull();
    accounts.clock.now = at("2026-12-13T09:00:11Z");
    expect(await finished(a)).toMatchObject({ day: SAT, cleared: true, streak: { from: 0, to: 1 } });
    expect((await seen(a, SAT)).statusCode).toBe(204);
    expect(await finished(a)).toBeNull();
  });

  // "Monday counts as missed … safe", with the pip the broken promise took ("Priya ▼ 2 of 5"). Break: a missed day
  // shown as cleared, or its pip left out.
  it("tells Today a day was missed, with the pip it took", async () => {
    const id = await promise(SAT, [sam]);
    accounts.clock.now = at("2026-12-13T09:00:00Z");
    await tap(a, id, sam, SAT, "no");
    accounts.clock.now = at("2026-12-13T09:00:11Z");
    expect(await finished(a)).toEqual({ day: SAT, cleared: false, streak: { from: 0, to: 0 }, pips: [{ friendId: sam, from: 3, to: 2 }] });
  });

  // Back after 3 days away: one moment, for the newest day, with the streak summed (Tim, "go with A"); a late seen for
  // an older day doesn't hide it. Break: the moment for the oldest day, or only the last day's streak step.
  it("gives one moment for a 3-day return", async () => {
    const ids = [await promise(SAT, [sam]), await promise(SUN, [sam]), await promise(MON, [sam])];
    accounts.clock.now = at("2026-12-15T09:00:00Z");
    for (const [i, day] of [SAT, SUN, MON].entries()) await tap(a, ids[i] ?? "", sam, day, "yes");
    accounts.clock.now = at("2026-12-15T09:00:11Z");
    expect(await finished(a)).toMatchObject({ day: MON, cleared: true, streak: { from: 0, to: 3 } });
    // Saturday's moment marked shown late: Sunday and Monday's still plays, from Saturday's streak.
    await seen(a, SAT);
    expect(await finished(a)).toMatchObject({ day: MON, streak: { from: 1, to: 3 } });
  });

  // "A friend up one day and down another shows the net, and none when it comes to nothing", up first. Promises to
  // yourself keep settling from moving anyone's pips. Break: the last change only, a net-zero friend listed, or the
  // order.
  it("sums each friend's pips over the days, net, up first", async () => {
    const priya = await friend(a, "Priya");
    const noah = await friend(a, "Noah");
    const ids = [await promise(SAT, []), await promise(SUN, [])];
    await pipChange(noah, 3, 2, "broken_promise", "2026-12-12T20:00:00Z");
    await pipChange(sam, 3, 4, "earned", "2026-12-12T20:00:00Z");
    await pipChange(sam, 4, 5, "earned", "2026-12-13T20:00:00Z");
    await pipChange(priya, 3, 4, "earned", "2026-12-12T20:00:00Z");
    await pipChange(priya, 4, 3, "broken_promise", "2026-12-13T20:00:00Z");
    accounts.clock.now = at("2026-12-14T09:00:00Z");
    await tap(a, ids[0] ?? "", null, SAT, "yes");
    await tap(a, ids[1] ?? "", null, SUN, "yes");
    accounts.clock.now = at("2026-12-14T09:00:11Z");
    expect((await finished(a))?.pips).toEqual([
      { friendId: sam, from: 3, to: 5 },
      { friendId: noah, from: 3, to: 2 },
    ]);
  });
});
