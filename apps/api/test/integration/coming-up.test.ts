import { randomUUID } from "node:crypto";
import pg from "pg";
import { afterAll, beforeAll, describe, expect, it } from "vitest";
import { testAccounts, type TestAccounts } from "../support/accounts.js";
import { promiseHelpers, type Signed } from "../support/promises.js";

// GET /v1/coming-up (specs/005-promises, "Coming up"). Expected from the spec: the 14 days start tomorrow, months hold
// only what's after them, no nudges, nothing deleted, kept or called off, nobody else's, and within a day a time
// before none, earliest first, then the one made first.
const pool = new pg.Pool({ connectionString: process.env.DATABASE_URL, max: 2 });
let accounts: TestAccounts;
const { call, signedUp, friend, make } = promiseHelpers(() => accounts);

interface Answer {
  days: { date: string; name: string; items: { type: string; promise?: { text: string } }[] }[];
  months: { month: string; name: string; count: number; days: { date: string; items: { promise?: { text: string } }[] }[] }[];
}
const comingUp = async (who: Signed) => (await call(who, "GET", "/v1/coming-up")).json<Answer>();
// The promises' words; reminders have their own tests (coming-up-reminders.test.ts).
const texts = (day: { items: { promise?: { text: string } }[] } | undefined) =>
  day?.items.flatMap((i) => (i.promise ? [i.promise.text] : []));

beforeAll(async () => {
  accounts = await testAccounts(pool);
});

afterAll(async () => {
  await accounts.app.close();
  await pool.end();
});

// Thursday 10 December 2026 in Los Angeles: tomorrow is Fri the 11th, the 14th day is Thu the 24th.
const thursday = new Date("2026-12-10T18:00:00Z");

describe("GET /v1/coming-up", () => {
  // Break: today in the list, the 14 days starting today, a month holding days already listed, or the order.
  it("lists the 14 days from tomorrow, then each later month with what's in it, in order", async () => {
    accounts.clock.now = thursday;
    const a = await signedUp("America/Los_Angeles");
    const sam = await friend(a, "Sam");
    const p = (text: string, day: string, time?: string) => make(a, { text, day, friendIds: [sam], ...(time ? { time } : {}) });
    await p("Today's", "2026-12-10");
    await p("Untimed", "2026-12-11");
    await p("Evening", "2026-12-11", "18:00");
    await p("Morning", "2026-12-11", "08:00");
    await p("Untimed, made later", "2026-12-11");
    await p("Day 14", "2026-12-24");
    await p("Day 15", "2026-12-25");
    await p("New Year", "2027-01-01");
    await p("Next winter", "2027-12-05");

    const { days, months } = await comingUp(a);
    expect(days.map((d) => [d.date, d.name])).toEqual([["2026-12-11", "Fri"], ["2026-12-24", "Thu"]]);
    expect(texts(days[0])).toEqual(["Morning", "Evening", "Untimed", "Untimed, made later"]);
    expect(days[0]?.items[0]?.type).toBe("promise");
    expect(months.map((m) => [m.month, m.name, m.count, m.days.map((d) => d.date)])).toEqual([
      ["2026-12", "December", 1, ["2026-12-25"]],
      ["2027-01", "January", 1, ["2027-01-01"]],
      ["2027-12", "December 2027", 1, ["2027-12-05"]],
    ]);
  });

  // Break: a nudge, a deleted, kept or called-off promise, or another account's, in the list.
  it("leaves out nudges, deleted, kept and called-off promises, and anyone else's", async () => {
    accounts.clock.now = thursday;
    const a = await signedUp("America/Los_Angeles");
    const b = await signedUp("America/Los_Angeles");
    const sam = await friend(a, "Sam");
    const id = async (text: string) => {
      const made = await make(a, { text, day: "2026-12-12", friendIds: [sam] });
      expect(made.statusCode).toBe(201);
      return made.json<{ id: string }>().id;
    };
    await id("Stays");
    expect((await call(a, "DELETE", `/v1/bubbles/${await id("Deleted")}`)).statusCode).toBe(204);
    expect((await call(a, "POST", `/v1/bubbles/${await id("Kept early")}/done`, { actionId: randomUUID() })).statusCode).toBe(200);
    expect((await call(a, "POST", `/v1/bubbles/${await id("Called off")}/call-off`, { actionId: randomUUID() })).statusCode).toBe(200);
    const nudge = await pool.query<{ id: string }>(
      "insert into bubbles (kind, nudge_type, text, counts_as, day, due_on) values ('nudge', 'rhythm', 'A nudge', 'text', '2026-12-12', '2026-12-12') returning id",
    );
    await pool.query("insert into bubble_members (bubble_id, user_id, friend_id) values ($1, $2, $3)", [nudge.rows[0]?.id, a.id, sam]);
    const { days } = await comingUp(a);
    expect(days.map(texts)).toEqual([["Stays"]]);
    expect(await comingUp(b)).toEqual({ days: [], months: [], noDayYet: [], repeating: [] });
  });
});
