import { randomUUID } from "node:crypto";
import pg from "pg";
import { afterAll, beforeAll, beforeEach, describe, expect, it } from "vitest";
import { testAccounts, type TestAccounts } from "../support/accounts.js";
import { NOW, TODAY, look, promised, sentWith } from "../support/look-ups.js";
import { promiseHelpers, type Signed } from "../support/promises.js";

// The chat's days look-up (specs/010-nudge-agent/tools.md), on the real database. Expected answers from the spec, on
// Tuesday Dec 22 2026 at 10 AM in Los Angeles.
const pool = new pg.Pool({ connectionString: process.env.DATABASE_URL, max: 2 });
let accounts: TestAccounts;
const { call, signedUp, friend } = promiseHelpers(() => accounts);
let a: Signed;
let noah: string;
let priya: string;

interface Days {
  from: string;
  to: string;
  of: number;
  days: { day: string; items: { type: string; line: string; ref?: string; state: string; friends: string[] }[] }[];
}
const days = async (who: Signed, when = "", sent = sentWith()) => (await look(pool, who, "days", { when }, sent)) as Days;
const lines = (found: Days) => found.days.map((d) => `${d.day}: ${d.items.map((i) => `${i.type} ${i.line}`).join(", ")}`);
const remind = async (who: Signed, body: Record<string, unknown>) => {
  const made = await call(who, "POST", "/v1/reminders", { actionId: randomUUID(), ...body });
  expect(made.statusCode).toBe(201);
  return made.json<{ id: string }>().id;
};

beforeAll(async () => {
  accounts = await testAccounts(pool);
});
beforeEach(async () => {
  accounts.clock.now = NOW;
  a = await signedUp("America/Los_Angeles");
  noah = await friend(a, "Noah");
  priya = await friend(a, "Priya");
});
afterAll(async () => {
  await accounts.app.close();
  await pool.end();
});

describe("days", () => {
  // Break: a birthday or an undated reminder on the list, or the promise's own reminder beside it.
  it("lists promises, then reminders, and today's nudges, each with its friend's label", async () => {
    await promised(pool, a, "2026-12-26", "Dinner", [[priya, "open"]]);
    await promised(pool, a, "2026-12-22", "Text about the trip", [[noah, "open"]], { kind: "nudge", nudgeType: "rhythm" });
    await promised(pool, a, "2026-12-22", "Happy birthday", [[priya, "open"]], { kind: "nudge", nudgeType: "birthday" });
    await promised(pool, a, "2027-01-05", "Skiing", [[noah, "open"]]);
    await remind(a, { what: "Get a card", friendId: priya, happensOn: "2026-12-26", pings: [{ day: "2026-12-26", time: "09:00" }] });
    const found = await days(a, "", sentWith(["Noah", noah], ["Priya", priya]));
    expect(found).toMatchObject({ from: "2026-12-22", to: "2027-01-04", of: 3 });
    expect(lines(found)).toEqual(["2026-12-22: nudge Text Noah about the trip", "2026-12-26: promise Dinner with Priya, reminder Get a card with Priya"]);
    expect(found.days[1]?.items).toMatchObject([{ ref: "p1", state: "open", friends: ["f2"] }, { ref: "r1", friends: ["f2"] }]);
    expect(JSON.stringify(found)).not.toContain("09:00");
    expect(lines(await days(a, "this weekend"))).toHaveLength(1);
  });

  // Break: a busy stretch sending everything, or saying 30 is all there is.
  it("lists 30 things and says how many there are", async () => {
    for (let i = 0; i < 32; i++) await promised(pool, a, "2026-12-23", "Run", [[noah, "open"]]);
    const found = await days(a);
    expect(found.of).toBe(32);
    expect(found.days[0]?.items).toHaveLength(30);
  });
});

describe("what never comes back", () => {
  // Break: a query that forgets whose rows they are.
  it("gives B none of A's", async () => {
    await promised(pool, a, "2026-12-26", "Dinner", [[noah, "open"]]);
    await remind(a, { what: "Get a card", friendId: noah, happensOn: "2026-12-26" });
    await promised(pool, a, TODAY, "Text", [[noah, "open"]], { kind: "nudge", nudgeType: "rhythm" });
    const b = await signedUp("America/Los_Angeles");
    expect((await days(b)).of).toBe(0);
  });

  // Break: a thing in Recently deleted, or with a friend who is, read back as still on.
  it("leaves out what's in Recently deleted", async () => {
    const dinner = await promised(pool, a, "2026-12-26", "Dinner", [[noah, "open"]]);
    await promised(pool, a, "2026-12-27", "Lunch", [[priya, "open"]]);
    const card = await remind(a, { what: "Get a card", friendId: noah, happensOn: "2026-12-26" });
    await remind(a, { what: "Book flights", friendId: priya, happensOn: "2026-12-27" });
    expect((await call(a, "DELETE", `/v1/reminders/${card}`)).statusCode).toBeLessThan(300);
    expect((await call(a, "DELETE", `/v1/bubbles/${dinner}`)).statusCode).toBeLessThan(300);
    expect((await call(a, "DELETE", `/v1/friends/${priya}`)).statusCode).toBeLessThan(300);
    expect((await days(a)).of).toBe(0);
  });

  // Break: a phone number in a title, or a promise's details or place, sent to Anthropic.
  it("masks numbers, and never sends details or the place", async () => {
    const id = await promised(pool, a, "2026-12-26", "Call 415-555-0142", [[noah, "open"]]);
    await pool.query("update bubbles set details = 'gate code 4411', place = '12 Oak Street' where id = $1", [id]);
    const said = JSON.stringify(await days(a));
    expect(said).toContain("[phone 1]");
    expect(said).not.toMatch(/0142|4411|Oak/);
  });
});
