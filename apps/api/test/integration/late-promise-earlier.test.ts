import { randomUUID } from "node:crypto";
import pg from "pg";
import { afterAll, beforeAll, describe, expect, it } from "vitest";
import { testAccounts, type TestAccounts } from "../support/accounts.js";
import { dueBubble } from "../support/due-friend.js";
import { promiseHelpers, type Signed } from "../support/promises.js";

// "I did it earlier" on a late promise (specs/008-stars-streak "Logging an earlier day"). You promised Mom a call on
// Mon, Dec 28, called her, forgot to tick it, and say so on Wednesday. The flame is at 20 that Monday, as in the spec's
// worked example, and neither Mom nor Mia is due for weeks.
const pool = new pg.Pool({ connectionString: process.env.DATABASE_URL, max: 2 });
let accounts: TestAccounts;
const { call, signedUp, friend, make } = promiseHelpers(() => accounts);

beforeAll(async () => {
  accounts = await testAccounts(pool);
});
afterAll(async () => {
  accounts.clock.now = null;
  await accounts.app.close();
  await pool.end();
});

interface Today {
  streak: { days: number; flame: string };
  stars: { week: number };
  days: { bubbles: { id: string; day: string; text: string; state: string; doneFrom?: string }[] }[];
}

async function someone(timeZone = "Europe/Paris", noonInUtc = "11:00") {
  const at = (day: string) => {
    accounts.clock.now = new Date(`${day}T${noonInUtc}:00Z`);
  };
  at("2026-12-09");
  const who: Signed = await signedUp(timeZone);
  const mom = await friend(who, "Mom");
  await dueBubble(pool, who.id, mom, "2026-12-09", "2027-01-20");
  await dueBubble(pool, who.id, await friend(who, "Mia"), "2026-12-09", "2027-01-20");
  const today = async () => (await call(who, "GET", "/v1/today")).json<Today>();
  return {
    who,
    mom,
    at,
    today,
    promise: async (day: string) =>
      (await make(who, { friendIds: [mom], day, text: "Call Mom", countsAs: "call" })).json<{ id: string }>().id,
    done: (id: string, day?: string) => call(who, "POST", `/v1/bubbles/${id}/done`, { actionId: randomUUID(), ...(day ? { day } : {}) }),
    // What the day you say changes: the flame, the stars, the misses kept, and Mom's page.
    all: async () => {
      const board = await today();
      const misses = await pool.query("select day::text, ended_on::text, ended_by from misses where user_id = $1", [who.id]);
      const stars = await pool.query("select day::text, amount, reason from star_events where user_id = $1 and reason <> 'first_friend' order by reason", [
        who.id,
      ]);
      const page = (await call(who, "GET", `/v1/friends/${mom}`)).json<{ standing: object; onTime: object; lastCaughtUpOn: string }>();
      return {
        flame: board.streak.flame,
        days: board.streak.days,
        week: board.stars.week,
        stars: stars.rows as object[],
        misses: misses.rows as object[],
        standing: page.standing,
        onTime: page.onTime,
        lastCaughtUpOn: page.lastCaughtUpOn,
      };
    },
  };
}

describe("a late promise, done on an earlier day", () => {
  // Break: the call counted on Wednesday, so the miss stays and Tuesday never counts; or a day worked out in UTC.
  it.each([
    ["Asia/Tokyo", "03:00"],
    ["America/Los_Angeles", "20:00"],
  ])("Monday's call told on Wednesday reads as if told on Monday, and Undo puts it back, in %s", async (timeZone, noonInUtc) => {
    const late = await someone(timeZone, noonInUtc);
    const id = await late.promise("2026-12-28");
    late.at("2026-12-30");
    const before = await late.all();
    expect(before).toMatchObject({ flame: "paused", days: 20, misses: [{ day: "2026-12-28", ended_on: null }] });
    const answer = await late.done(id, "2026-12-28");
    expect(answer.statusCode).toBe(200);
    const after = await late.all();
    expect(after).toMatchObject({ flame: "going", days: 22, misses: [], lastCaughtUpOn: "2026-12-28", standing: { tag: "caught_up" } });

    const onTime = await someone(timeZone, noonInUtc);
    const same = await onTime.promise("2026-12-28");
    onTime.at("2026-12-28");
    expect((await onTime.done(same)).statusCode).toBe(200);
    onTime.at("2026-12-30");
    expect(await onTime.all()).toEqual(after);

    const { changeId } = answer.json<{ changeId: string }>();
    expect((await call(late.who, "POST", `/v1/bubbles/${id}/undo`, { changeId })).statusCode).toBe(200);
    expect(await late.all()).toEqual(before);
  });

  // "The miss goes if the day picked was on time. A day late, and the miss stays." Break: any earlier day clears it.
  it("Tuesday's call, a day late, keeps the miss and ends it on Tuesday", async () => {
    const a = await someone();
    const id = await a.promise("2026-12-28");
    a.at("2026-12-30");
    expect((await a.done(id, "2026-12-29")).statusCode).toBe(200);
    expect(await a.all()).toMatchObject({ misses: [{ day: "2026-12-28", ended_on: "2026-12-29" }], onTime: { good: 1, of: 2 } });
  });

  // "Today or one of the 6 days before." Break: a 7th day back or tomorrow taken, or a promise that isn't late moved.
  it("takes 6 days back, never 7, never tomorrow, and only once the promise is late", async () => {
    const a = await someone();
    const id = await a.promise("2026-12-24");
    const later = await a.promise("2027-01-02");
    a.at("2026-12-31");
    expect((await a.done(id, "2026-12-24")).statusCode).toBe(400);
    expect((await a.done(id, "2027-01-01")).statusCode).toBe(400);
    expect((await a.done(later, "2026-12-30")).statusCode).toBe(400);
    expect((await a.done(id, "2026-12-25")).statusCode).toBe(200);
  });

  // You promised it on Saturday, so nothing you did on Friday kept it. Break: Friday taken, or offered by Today.
  it("never takes a day before you made the promise, and Today says the first one it takes", async () => {
    const a = await someone();
    a.at("2026-12-26");
    const id = await a.promise("2026-12-28");
    const doneFrom = async () => (await a.today()).days.flatMap((d) => d.bubbles).find((b) => b.id === id)?.doneFrom;
    a.at("2026-12-28");
    expect(await doneFrom()).toBeUndefined();
    a.at("2026-12-30");
    expect(await doneFrom()).toBe("2026-12-26");
    expect((await a.done(id, "2026-12-25")).statusCode).toBe(400);
    expect((await a.done(id, "2026-12-26")).statusCode).toBe(200);
  });

  // Break: the other dates of "Call Mom, every day" ticked too, moved, or the repeat stopped.
  it("on a repeating promise answers only that date", async () => {
    const a = await someone();
    a.at("2026-12-28");
    const sent = { actionId: randomUUID(), makes: "promise", friendIds: [a.mom], text: "Call Mom", countsAs: "call" };
    const made = await call(a.who, "POST", "/v1/regulars", { ...sent, repeat: { every: "week", weekdays: [1, 2, 5], startsOn: "2026-12-28" } });
    expect(made.statusCode).toBe(201);
    a.at("2026-12-30");
    const dates = async () =>
      (await a.today()).days.flatMap((d) => d.bubbles).filter((b) => b.text === "Call Mom" && b.state === "open").sort((x, y) => x.day.localeCompare(y.day));
    const regulars = async () => (await call(a.who, "GET", "/v1/regulars")).json<object>();
    const [before, repeat] = [await dates(), await regulars()];
    expect(before.map((b) => b.day)).toEqual(["2026-12-28", "2026-12-29", "2027-01-01", "2027-01-04"]);
    expect((await a.done(before[0]?.id ?? "", "2026-12-28")).statusCode).toBe(200);
    expect(await dates()).toEqual(before.slice(1));
    expect(await regulars()).toEqual(repeat);
  });
});
