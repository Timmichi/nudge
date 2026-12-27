import { randomUUID } from "node:crypto";
import pg from "pg";
import { afterAll, beforeAll, describe, expect, it } from "vitest";
import { testAccounts, type TestAccounts } from "../support/accounts.js";
import { dueBubble } from "../support/due-friend.js";
import { promiseHelpers, type Signed } from "../support/promises.js";

// Logging an earlier day (specs/008-stars-streak "Logging an earlier day" and its eight effects). Every expected answer
// is the spec's worked example: the flame is at 20 on Mon, Dec 28, and Leo, due Wed, Dec 30, is missed, so it waits at
// 22 on Thursday and Friday, and Saturday is its last day. Mia is caught up with on the same first day and not due for weeks.
const pool = new pg.Pool({ connectionString: process.env.DATABASE_URL, max: 2 });
let accounts: TestAccounts;
const { call, signedUp, friend, make } = promiseHelpers(() => accounts);

interface Today {
  streak: { days: number; flame: string; outOn: string | null; wentUp: { from: number; to: number; milestone: number | null } | null };
  stars: { total: number; week: number };
  days: { bubbles: { id: string; state: string }[] }[];
}

beforeAll(async () => {
  accounts = await testAccounts(pool);
});

afterAll(async () => {
  accounts.clock.now = null;
  await accounts.app.close();
  await pool.end();
});

// Someone whose first catch-ups, with Leo and Mia, were on `startedOn`, and the clock set to noon or so where they are.
async function someone(startedOn: string, timeZone = "Europe/Paris", noonInUtc = "11:00") {
  const at = (day: string) => {
    accounts.clock.now = new Date(`${day}T${noonInUtc}:00Z`);
  };
  at(startedOn);
  const who: Signed = await signedUp(timeZone);
  const leo = await friend(who, "Leo");
  const mia = await friend(who, "Mia");
  const leoDue = await dueBubble(pool, who.id, leo, startedOn, "2026-12-30");
  await dueBubble(pool, who.id, mia, startedOn, "2027-01-20");
  const today = async () => (await call(who, "GET", "/v1/today")).json<Today>();
  return {
    who,
    leo,
    mia,
    leoDue,
    at,
    today,
    streak: async () => (await today()).streak,
    log: async (friendId: string, day: string) =>
      (await call(who, "POST", `/v1/friends/${friendId}/caught-up`, { id: randomUUID(), countsAs: "call", day })).json<{
        bubble: { id: string };
        changeId: string;
        streak: { days: number } | null;
      }>(),
    undo: (made: { bubble: { id: string }; changeId: string }) =>
      call(who, "POST", `/v1/bubbles/${made.bubble.id}/undo`, { changeId: made.changeId }),
    seen: (days: number) => call(who, "POST", "/v1/streak/seen", { days, lostOn: null }),
    // What the eight effects touch, apart from the number: Leo's page, the misses kept, the stars and the late bubble.
    all: async () => {
      const board = await today();
      const misses = await pool.query("select day::text, ended_on::text, ended_by from misses where user_id = $1", [who.id]);
      const stars = await pool.query("select day::text, amount from star_events where user_id = $1 and reason <> 'first_friend' order by day", [who.id]);
      const leoNow = (await call(who, "GET", `/v1/friends/${leo}`)).json<{ standing: object; onTime: object; lastCaughtUpOn: string }>();
      return {
        flame: board.streak.flame,
        days: board.streak.days,
        week: board.stars.week,
        stars: stars.rows,
        misses: misses.rows,
        standing: leoNow.standing,
        onTime: leoNow.onTime,
        lastCaughtUpOn: leoNow.lastCaughtUpOn,
        leoOnToday: (board.days[0]?.bubbles ?? []).some((b) => b.id === leoDue && b.state === "open"),
      };
    },
  };
}

// Break: a day worked out in UTC, or the number carried on from 0 and not counted again.
describe.each([
  ["Asia/Tokyo", "03:00"],
  ["America/Los_Angeles", "20:00"],
])("Wednesday's call with Leo, logged on Saturday in %s", (timeZone, noonInUtc) => {
  it("reads 25 with no miss, as if told on Wednesday, and Undo puts it all back", async () => {
    const late = await someone("2026-12-09", timeZone, noonInUtc);
    late.at("2026-12-28");
    expect(await late.streak()).toMatchObject({ days: 20, flame: "going" });
    late.at("2027-01-02");
    const before = await late.all();
    expect(before).toMatchObject({
      flame: "paused",
      days: 22,
      misses: [{ day: "2026-12-30", ended_on: null }],
      standing: { tag: "far_away", daysLate: 3 },
      leoOnToday: true,
    });
    const call = await late.log(late.leo, "2026-12-30");
    expect(call.streak).toMatchObject({ days: 25 });
    const after = await late.all();
    expect(after).toEqual({
      flame: "going",
      days: 25,
      week: 20,
      stars: [{ day: "2026-12-30", amount: 20 }],
      misses: [],
      // Every 3 weeks, from Wednesday.
      standing: { tag: "caught_up", daysLate: 0, dueOn: "2027-01-20" },
      // The day they first caught up, and Wednesday.
      onTime: { good: 2, of: 2 },
      lastCaughtUpOn: "2026-12-30",
      leoOnToday: false,
    });

    const onTime = await someone("2026-12-09", timeZone, noonInUtc);
    onTime.at("2026-12-30");
    await onTime.log(onTime.leo, "2026-12-30");
    onTime.at("2027-01-02");
    expect(await onTime.all()).toEqual(after);

    late.at("2027-01-02");
    expect((await late.undo(call)).statusCode).toBe(200);
    expect(await late.all()).toEqual(before);
  });
});

describe("the other effects", () => {
  // "The miss goes if the day picked was on time. A day late, and the miss stays." Friday's call makes Friday the 23rd.
  it("a call on Friday, 2 days late, lights the flame again and keeps the miss", async () => {
    const a = await someone("2026-12-09");
    a.at("2027-01-02");
    await a.log(a.leo, "2027-01-01");
    expect(await a.all()).toMatchObject({
      days: 24,
      misses: [{ day: "2026-12-30", ended_on: "2027-01-01", ended_by: "caught_up" }],
      onTime: { good: 1, of: 2 },
    });
  });

  // "The next due day counts from the latest catch-up." Break: Tuesday's text moving Friday's due day back.
  it("an older day never moves the due day back", async () => {
    const a = await someone("2026-12-09");
    a.at("2027-01-01");
    await a.log(a.leo, "2027-01-01");
    a.at("2027-01-02");
    const before = await a.all();
    await a.log(a.leo, "2026-12-29");
    expect(await a.all()).toMatchObject({ standing: before.standing, lastCaughtUpOn: "2027-01-01" });
  });

  // "A let go or a break that put the flame out no longer does, if you had caught up in time."
  it("takes back a break and a let go that put the flame out", async () => {
    const a = await someone("2026-12-09");
    a.at("2026-12-31");
    expect((await call(a.who, "PUT", `/v1/friends/${a.leo}/break`, { until: "2027-01-31" })).statusCode).toBe(200);
    expect(await a.streak()).toMatchObject({ days: 0, flame: "out" });
    await a.log(a.leo, "2026-12-30");
    expect(await a.streak()).toMatchObject({ days: 23, flame: "going" });

    const b = await someone("2026-12-09");
    const dinner = (await make(b.who, { friendIds: [b.mia], day: "2026-12-28", text: "Dinner" })).json<{ id: string }>().id;
    b.at("2026-12-29");
    await call(b.who, "POST", `/v1/bubbles/${dinner}/let-go`, { actionId: randomUUID() });
    expect(await b.streak()).toMatchObject({ days: 0, flame: "out" });
    accounts.clock.now = new Date("2026-12-29T11:05:00Z");
    await b.log(b.mia, "2026-12-28");
    expect(await b.streak()).toMatchObject({ days: 21, flame: "going" });
  });

  // From Dec 2 the flame is at 29 on Wednesday, waits there on Friday, and Wednesday's call makes Friday its 31st day.
  // Break: the 30 celebrated again for the next friend you log, or the smaller number after Undo shown as a new start.
  it("passing 30 celebrates once, and Undo celebrates nothing", async () => {
    const a = await someone("2026-12-02");
    a.at("2027-01-01");
    await a.seen(29);
    expect(await a.streak()).toMatchObject({ days: 29, flame: "paused", wentUp: null });
    const made = await a.log(a.leo, "2026-12-30");
    expect((await a.streak()).wentUp).toEqual({ from: 29, to: 31, milestone: 30 });
    await a.seen(31);
    await a.log(a.mia, "2026-12-30");
    expect((await a.streak()).wentUp).toBeNull();
    await a.undo(made);
    expect(await a.streak()).toMatchObject({ days: 29, flame: "paused", wentUp: null });
  });

  // A break put the flame out on Thursday and Mia alone started it again on Friday. Wednesday's call with Leo takes that
  // back, and Undo returns it. Break: the 2 days after Undo celebrated as a new start, though they were shown before.
  it("Undo to a flame that had started again celebrates nothing", async () => {
    const a = await someone("2026-12-09");
    a.at("2026-12-31");
    await call(a.who, "PUT", `/v1/friends/${a.leo}/break`, { until: "2027-01-31" });
    a.at("2027-01-02");
    await a.seen(2);
    expect(await a.streak()).toMatchObject({ days: 2, flame: "going", wentUp: null });
    const made = await a.log(a.leo, "2026-12-30");
    expect(await a.streak()).toMatchObject({ days: 25, flame: "going" });
    await a.seen(25);
    await a.undo(made);
    expect(await a.streak()).toMatchObject({ days: 2, flame: "going", wentUp: null });
  });

  // "Any order of done and Undo ends the same" (Acceptance), with a rhythm waiting and Leo late on Friday: logged for
  // Friday, then for Tuesday. Break: the first Undo skipped for good because the second call still stood, leaving
  // "Catch up with Leo" closed and "every 6 weeks" running.
  it.each([
    ["the first, then the second", [0, 1]],
    ["the second, then the first", [1, 0]],
  ])("two calls logged and undone, %s, leave nothing behind", async (_, order) => {
    const a = await someone("2026-12-09");
    a.at("2027-01-01");
    await call(a.who, "PATCH", `/v1/friends/${a.leo}`, { rhythm: { days: 42 } });
    const read = async () => ({ ...(await a.all()), page: (await call(a.who, "GET", `/v1/friends/${a.leo}`)).json<object>() });
    const before = await read();
    const made = [await a.log(a.leo, "2027-01-01")];
    accounts.clock.now = new Date("2027-01-01T11:00:02Z");
    made.push(await a.log(a.leo, "2026-12-29"));
    accounts.clock.now = new Date("2027-01-01T11:00:04Z");
    for (const i of order) {
      const one = made[i];
      if (one !== undefined) expect((await a.undo(one)).statusCode).toBe(200);
    }
    expect(await read()).toEqual(before);
  });

  // Two calls on one day, the first undone: the second would have started "every 6 weeks" too. Break: the rhythm put
  // back to waiting although a call since stands.
  it("Undo of the first of two calls keeps the rhythm the second would have started", async () => {
    const a = await someone("2026-12-09");
    a.at("2026-12-31");
    await a.log(a.leo, "2026-12-31");
    await call(a.who, "PATCH", `/v1/friends/${a.leo}`, { rhythm: { days: 42 } });
    const first = await a.log(a.leo, "2026-12-31");
    accounts.clock.now = new Date("2026-12-31T11:00:02Z");
    await a.log(a.leo, "2026-12-31");
    await a.undo(first);
    expect((await a.all()).standing).toMatchObject({ dueOn: "2027-02-11" });
  });

  // Caught up on Thursday, then "every 6 weeks" chosen, which waits for the next catch-up. Tuesday's call starts it.
  // Break: Undo leaving the new rhythm running, since Thursday's catch-up is later than Tuesday's.
  it("Undo of an older day puts back a rhythm that was waiting", async () => {
    const a = await someone("2026-12-09");
    a.at("2026-12-31");
    await a.log(a.leo, "2026-12-31");
    await call(a.who, "PATCH", `/v1/friends/${a.leo}`, { rhythm: { days: 42 } });
    const read = async () => (await call(a.who, "GET", `/v1/friends/${a.leo}`)).json<object>();
    const before = await read();
    const made = await a.log(a.leo, "2026-12-29");
    await a.undo(made);
    expect(await read()).toEqual(before);
  });
});
