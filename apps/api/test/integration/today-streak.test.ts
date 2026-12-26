import { randomUUID } from "node:crypto";
import pg from "pg";
import { afterAll, beforeAll, beforeEach, describe, expect, it } from "vitest";
import { testAccounts, type TestAccounts } from "../support/accounts.js";
import { promiseHelpers, type Signed } from "../support/promises.js";

// GET /v1/today's streak, stars and "to settle" (specs/008-stars-streak "The API" and "Before 3 AM"), end to end on
// the real database with the clock faked. Every expected answer is the spec's, worked out by hand: a Meet up is 40
// stars, a Text 10. Days are Paris days; a day ends at 3 AM (02:00 UTC in December).
const pool = new pg.Pool({ connectionString: process.env.DATABASE_URL, max: 2 });
let accounts: TestAccounts;
const { call, signedUp, friend, make } = promiseHelpers(() => accounts);
const at = (iso: string) => new Date(iso);

interface Today {
  streak: { days: number; state: string; monthRing: boolean; wentUp: { from: number; to: number; milestone: number | null } | null; lost: unknown };
  stars: { total: number; week: number; weekLimit: number };
  toSettle: { count: number; closesAt: string | null } | null;
}
const today = async (who: Signed) => (await call(who, "GET", "/v1/today")).json<Today>();
const done = (who: Signed, id: string) => call(who, "POST", `/v1/bubbles/${id}/done`, { actionId: randomUUID() });
const promise = async (who: Signed, day: string, friendIds: string[], countsAs = "meet_up") =>
  (await make(who, { day, friendIds, countsAs })).json<{ id: string }>().id;

let a: Signed;
let sam: string;

beforeAll(async () => {
  accounts = await testAccounts(pool);
});

beforeEach(async () => {
  accounts.clock.now = at("2026-12-10T09:00:00Z"); // Thursday Dec 10, 10 AM in Paris
  a = await signedUp("Europe/Paris");
  sam = await friend(a, "Sam");
  await pool.query("update users set created_at = $2 where id = $1", [a.id, accounts.clock.now]);
});

afterAll(async () => {
  await accounts.app.close();
  await pool.end();
});

describe("GET /v1/today: the streak and stars chips", () => {
  // Sam, the first friend, gives 100, in no week. Break: the new fields missing, or a streak or week that doesn't start
  // at nothing.
  it("starts at nothing but your first friend's 100", async () => {
    expect(await today(a)).toMatchObject({
      streak: { days: 0, state: "none", monthRing: false, wentUp: null, lost: null },
      stars: { total: 100, week: 0, weekLimit: 400 },
      toSettle: null,
    });
  });

  // "Before 3 AM … the streak can already go up: when the last open thing on Today is answered on a day you showed up
  // for someone", and an Undo takes it back. Break: today counted while something's open, or kept after the Undo.
  it("counts today once its last open thing is done, and takes it back on an Undo", async () => {
    const basketball = await promise(a, "2026-12-10", [sam]);
    const soup = await promise(a, "2026-12-10", [sam], "text");
    await done(a, basketball);
    expect((await today(a)).streak).toMatchObject({ days: 0, state: "none" });
    const last = (await done(a, soup)).json<{ changeId: string }>();
    expect((await today(a)).streak).toEqual({ days: 1, state: "going", monthRing: false, wentUp: { from: 0, to: 1, milestone: null }, lost: null });
    // Sam's stars once a day: the meet-up's 40 (the text after it adds nothing).
    expect((await today(a)).stars).toEqual({ total: 140, week: 40, weekLimit: 400 });
    await call(a, "POST", `/v1/bubbles/${soup}/undo`, { changeId: last.changeId });
    expect((await today(a)).streak).toMatchObject({ days: 0, state: "none", wentUp: null });
  });

  // "A day with something still waiting puts the streak on hold", and the pill counts its rows; the closing time only
  // once the check-in has shown it. Break: yesterday's open promise not waiting, or GET /today starting its 12 hours.
  it("is on hold while yesterday waits, with the rows to settle and their closing time once shown", async () => {
    await promise(a, "2026-12-10", [sam]);
    accounts.clock.now = at("2026-12-11T09:00:00Z"); // Friday 10 AM
    expect(await today(a)).toMatchObject({ streak: { state: "on_hold" }, toSettle: { count: 1, closesAt: null } });
    await call(a, "GET", "/v1/check-in");
    expect((await today(a)).toSettle).toEqual({ count: 1, closesAt: "2026-12-11T21:00:00.000Z" });
  });

  // Settled days count, the ring shows a month with no miss, and one miss puts the streak at risk (never miss twice).
  // Break: settled days not counted, or a miss shown as going.
  it("counts settled days, rings the month, and is at risk the day after a miss", async () => {
    await done(a, await promise(a, "2026-12-10", [sam]));
    accounts.clock.now = at("2026-12-11T09:00:00Z"); // Friday: Thursday settles as showed up
    expect((await today(a)).streak).toMatchObject({ days: 1, state: "going", monthRing: true });
    const friday = await promise(a, "2026-12-11", [sam]);
    await call(a, "POST", `/v1/bubbles/${friday}/call-off`, { actionId: randomUUID(), countsAsBroken: true });
    accounts.clock.now = at("2026-12-12T09:00:00Z"); // Saturday: Friday settles as missed
    expect((await today(a)).streak).toMatchObject({ days: 1, state: "at_risk", monthRing: false });
  });

  // Break: B seeing A's streak or stars.
  it("shows only your own", async () => {
    await done(a, await promise(a, "2026-12-10", [sam]));
    const b = await signedUp("Europe/Paris");
    expect(await today(b)).toMatchObject({ streak: { days: 0 }, stars: { total: 0 } });
  });
});

// "When the last open thing on Today is answered on a day you showed up for someone, the answer carries
// streak: { days, wentUp }" (spec "Before 3 AM"; the API table). Break: the streak sent while something's still open,
// or missing from the answer that cleared the day.
describe("answers that clear today", () => {
  const SEEN_NONE = { days: 1, wentUp: { from: 0, to: 1, milestone: null } };
  // A just-in-time nudge for Sam on Thursday, made by the job before the day started (so it needs an answer).
  const nudgeToday = async (): Promise<string> => {
    const nudge = await pool.query<{ id: string }>(
      `insert into bubbles (kind, nudge_type, text, counts_as, day, created_at, written_by)
       values ('nudge', 'just_in_time', 'Send that playlist', 'text', '2026-12-10', '2026-12-10T01:00:00Z', 'nudge') returning id`,
    );
    const id = nudge.rows[0]?.id ?? "";
    await pool.query("insert into bubble_members (bubble_id, user_id, friend_id) values ($1, $2, $3)", [id, a.id, sam]);
    return id;
  };

  it("done: null while something's open, the streak on the answer that clears today", async () => {
    const basketball = await promise(a, "2026-12-10", [sam]);
    const soup = await promise(a, "2026-12-10", [sam], "text");
    expect((await done(a, basketball)).json()).toMatchObject({ streak: null });
    expect((await done(a, soup)).json()).toMatchObject({ streak: SEEN_NONE });
  });

  it("skip: a nudge answered no as the last open thing clears today", async () => {
    await done(a, await promise(a, "2026-12-10", [sam]));
    const id = await nudgeToday();
    expect((await today(a)).streak.days).toBe(0);
    expect((await call(a, "POST", `/v1/bubbles/${id}/skip`, { actionId: randomUUID() })).json()).toMatchObject({ streak: SEEN_NONE });
  });

  it("promise: a nudge promised for tomorrow as the last open thing clears today", async () => {
    await done(a, await promise(a, "2026-12-10", [sam]));
    const id = await nudgeToday();
    const answer = await call(a, "POST", `/v1/bubbles/${id}/promise`, { day: "2026-12-11" });
    expect(answer.json()).toMatchObject({ streak: SEEN_NONE });
  });

  it("we caught up: on an empty day it clears today", async () => {
    const answer = await call(a, "POST", `/v1/friends/${sam}/caught-up`, { id: randomUUID(), countsAs: "call" });
    expect(answer.json()).toMatchObject({ streak: SEEN_NONE });
  });

  // Review: before anything has settled yesterday (the app open overnight, the hourly job not yet run), the answer
  // can't know the streak; GET /today settles and has it. Break: an answer counting today on a stale streak.
  it("is null while an earlier day hasn't settled yet, and GET /today then has it", async () => {
    await done(a, await promise(a, "2026-12-10", [sam]));
    accounts.clock.now = at("2026-12-11T02:20:00Z"); // 3:20 AM Friday: Thursday has ended, nothing has settled it
    const friday = await promise(a, "2026-12-11", [sam], "text");
    expect((await done(a, friday)).json()).toMatchObject({ streak: null });
    expect((await today(a)).streak).toMatchObject({ days: 2, wentUp: { from: 0, to: 2, milestone: null } });
  });

  // CodeRabbit on #397: an answer at 2:59 AM whose day another read settles before the streak is read. Break: the
  // settled day counted again as today, so the answer says 2 after one day.
  it("is null when its own day has settled by the time the streak is read", async () => {
    const basketball = await promise(a, "2026-12-10", [sam]);
    await pool.query("insert into settled_days (user_id, day, result) values ($1, '2026-12-10', 'showed_up')", [a.id]);
    expect((await done(a, basketball)).json()).toMatchObject({ streak: null });
  });

  it("call it off on its day: broken, so today doesn't clear", async () => {
    await done(a, await promise(a, "2026-12-10", [sam]));
    const friday = await promise(a, "2026-12-10", [sam], "text");
    const answer = await call(a, "POST", `/v1/bubbles/${friday}/call-off`, { actionId: randomUUID(), countsAsBroken: true });
    expect(answer.json()).toMatchObject({ streak: null });
  });
});
