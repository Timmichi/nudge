import { randomUUID } from "node:crypto";
import pg from "pg";
import { afterAll, beforeAll, beforeEach, describe, expect, it } from "vitest";
import { testAccounts, type TestAccounts } from "../support/accounts.js";
import { promiseHelpers, type Signed } from "../support/promises.js";

// GET /v1/today's streak and stars (specs/008-stars-streak "The API" and "The streak"), end to end on the real database
// with the clock faked. Every expected answer is the spec's, worked out by hand: a Meet up is 40 stars, a Text 10. Sam
// is every 2 weeks, so caught up with on Thu, Dec 10 he's due Thu, Dec 24. Days are Paris days.
const pool = new pg.Pool({ connectionString: process.env.DATABASE_URL, max: 2 });
let accounts: TestAccounts;
const { call, signedUp, friend, make } = promiseHelpers(() => accounts);
const at = (iso: string) => new Date(iso);

interface Today {
  streak: { days: number; flame: string; outOn: string | null; gotTo: number | null; save: object; late: { friendId: string; daysLate: number; reason: string }[]; state: string; wentUp: object | null };
  stars: { total: number; week: number; weekLimit: number };
  toSettle: { count: number; closesAt: string | null } | null;
}
const today = async (who: Signed) => (await call(who, "GET", "/v1/today")).json<Today>();
const done = (who: Signed, id: string) => call(who, "POST", `/v1/bubbles/${id}/done`, { actionId: randomUUID() });
const promise = async (who: Signed, day: string, friendIds: string[], countsAs = "meet_up") =>
  (await make(who, { day, friendIds, countsAs })).json<{ id: string }>().id;
// 10 AM in Paris on that day.
const onDay = (day: string) => {
  accounts.clock.now = at(`${day}T09:00:00Z`);
};

let a: Signed;
let sam: string;

beforeAll(async () => {
  accounts = await testAccounts(pool);
});

beforeEach(async () => {
  onDay("2026-12-10");
  a = await signedUp("Europe/Paris");
  sam = await friend(a, "Sam");
  // The database stamps the friend with its own clock, not the test's.
  await pool.query("update friends set created_at = $2 where id = $1", [sam, accounts.clock.now]);
});

afterAll(async () => {
  await accounts.app.close();
  await pool.end();
});

describe("GET /v1/today: the streak and stars chips", () => {
  // Break: a flame before your first catch-up. Sam, the first friend, gives 100, in no week.
  it("starts at nothing but your first friend's 100", async () => {
    expect(await today(a)).toMatchObject({
      streak: { days: 0, flame: "none", outOn: null, late: [], state: "none", wentUp: null },
      stars: { total: 100, week: 0, weekLimit: 400 },
    });
  });

  // Break: today counted only once Today is empty (the rule before), or kept after the Undo.
  it("counts today from the first thing done, with something still open, and takes it back on an Undo", async () => {
    const basketball = await promise(a, "2026-12-10", [sam]);
    await promise(a, "2026-12-10", [sam], "text");
    const { changeId } = (await done(a, basketball)).json<{ changeId: string }>();
    expect((await today(a)).streak).toMatchObject({ days: 1, flame: "going", state: "going", wentUp: { from: 0, to: 1, milestone: null } });
    expect((await today(a)).stars).toEqual({ total: 140, week: 40, weekLimit: 400 });
    await call(a, "POST", `/v1/bubbles/${basketball}/undo`, { changeId });
    expect((await today(a)).streak).toMatchObject({ days: 0, flame: "none", wentUp: null });
  });

  // 15 days from Dec 10 to the due day. Break: who is late or since when, or "out since" moving with each day out.
  it("pauses with who is late, goes out on the third day, and starts again at 1", async () => {
    await done(a, await promise(a, "2026-12-10", [sam]));
    onDay("2026-12-24");
    expect((await today(a)).streak).toMatchObject({ days: 15, flame: "going", late: [] });
    onDay("2026-12-25");
    expect((await today(a)).streak).toMatchObject({ days: 15, flame: "paused", outOn: null, late: [{ friendId: sam, daysLate: 1, reason: "due_day" }], state: "at_risk" });
    onDay("2026-12-28");
    expect((await today(a)).streak).toMatchObject({ days: 0, flame: "out", outOn: "2026-12-27", gotTo: 15, late: [{ friendId: sam, daysLate: 4 }], state: "none" });
    await call(a, "POST", `/v1/friends/${sam}/caught-up`, { id: randomUUID(), countsAs: "call" });
    expect((await today(a)).streak).toMatchObject({ days: 1, flame: "going", outOn: null, late: [], state: "going" });
  });

  // Rule 4: a missed promise needs its own answer. Sam, called on the 13th, is due on the 27th. Break: "a call is enough"
  // for a promise that a call doesn't end, or a promise you let go of on Sam's due day still named as what's missing.
  it("says whether it's the due day or a promise that was missed", async () => {
    await promise(a, "2026-12-12", [sam]);
    onDay("2026-12-13");
    await call(a, "POST", `/v1/friends/${sam}/caught-up`, { id: randomUUID(), countsAs: "call" });
    expect((await today(a)).streak.late).toEqual([{ friendId: sam, daysLate: 1, reason: "promise" }]);
    const mia = await friend(a, "Mia");
    await pool.query("update friends set created_at = $2 where id = $1", [mia, accounts.clock.now]);
    const onDueDay = await promise(a, "2026-12-27", [mia]);
    onDay("2026-12-28");
    const late = async () => (await today(a)).streak.late.filter((l) => l.friendId === mia);
    expect(await late()).toEqual([{ friendId: mia, daysLate: 1, reason: "promise" }]);
    expect((await call(a, "POST", `/v1/bubbles/${onDueDay}/let-go`, { actionId: randomUUID() })).statusCode).toBe(200);
    expect(await late()).toEqual([{ friendId: mia, daysLate: 1, reason: "due_day" }]);
  });

  // "After 6 days the miss is final", and any catch-up ends it. Break: asking on day 7 for an answer you can't give any
  // more, or on day 6 saying a call is enough.
  it("asks for the promise for 6 days, then for any catch-up", async () => {
    await promise(a, "2026-12-12", [sam]);
    onDay("2026-12-18");
    expect((await today(a)).streak.late).toEqual([{ friendId: sam, daysLate: 6, reason: "promise" }]);
    onDay("2026-12-19");
    expect((await today(a)).streak.late).toEqual([{ friendId: sam, daysLate: 7, reason: "due_day" }]);
    await call(a, "POST", `/v1/friends/${sam}/caught-up`, { id: randomUUID(), countsAs: "call" });
    expect((await today(a)).streak.late).toEqual([]);
  });

  // Dec 24 is the due day. Break: a save offered a day early, gone once used, or next month's day in the wrong month.
  it("can be saved on the third day, says so once it is, and until when the next one is away", async () => {
    await done(a, await promise(a, "2026-12-10", [sam]));
    const save = async () => (await today(a)).streak.save;
    onDay("2026-12-26");
    expect(await save()).toEqual({ open: false, savedToday: false, nextOn: null });
    onDay("2026-12-27");
    expect((await today(a)).streak).toMatchObject({ days: 15, flame: "paused", gotTo: null, save: { open: true, savedToday: false, nextOn: null } });
    await call(a, "POST", `/v1/friends/${sam}/caught-up`, { id: randomUUID(), countsAs: "call" });
    expect((await today(a)).streak).toMatchObject({ days: 15, flame: "paused", late: [], save: { open: false, savedToday: true, nextOn: "2027-01-01" } });
    onDay("2026-12-28");
    expect((await today(a)).streak).toMatchObject({ days: 16, flame: "going", save: { open: false, savedToday: false, nextOn: "2027-01-01" } });
  });

  // The "to answer" pill, and the same for the TestFlight app. Break: yesterday's open promise not counted, or a closing
  // time once the check-in has been opened.
  it("counts what the check-in asks, with no closing time", async () => {
    expect(await today(a)).toMatchObject({ toAnswer: { count: 0 }, toSettle: null });
    await promise(a, "2026-12-10", [sam]);
    onDay("2026-12-11");
    await call(a, "GET", "/v1/check-in");
    expect(await today(a)).toMatchObject({ toAnswer: { count: 1 }, toSettle: { count: 1, closesAt: null } });
  });

  // Break: B seeing A's streak, who is late, or stars.
  it("shows only your own", async () => {
    await done(a, await promise(a, "2026-12-10", [sam]));
    onDay("2026-12-25");
    const b = await signedUp("Europe/Paris");
    expect(await today(b)).toMatchObject({ streak: { days: 0, late: [] }, stars: { total: 0 } });
  });
});

// Break: an answer that says the flame grew while someone is still late.
it("an answer carries the flame when nobody is late, and nothing while it's paused", async () => {
  const call10 = await call(a, "POST", `/v1/friends/${sam}/caught-up`, { id: randomUUID(), countsAs: "call" });
  expect(call10.json()).toMatchObject({ streak: { days: 1, wentUp: { from: 0, to: 1, milestone: null } } });
  const mia = await friend(a, "Mia");
  onDay("2026-12-25");
  expect((await call(a, "POST", `/v1/friends/${mia}/caught-up`, { id: randomUUID(), countsAs: "call" })).json()).toMatchObject({ streak: null });
  const answer = await call(a, "POST", `/v1/friends/${sam}/caught-up`, { id: randomUUID(), countsAs: "call" });
  expect(answer.json()).toMatchObject({ streak: { days: 16 } });
});
