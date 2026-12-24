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
  // Break: an undated reminder on the list, or the promise's own reminder beside it. Birthday nudges are listed since
  // 2026-12-23, when birthdays began to go to the AI (docs/decisions/2026-12-23-the-chat-knows-what-is-saved.md).
  it("lists promises, then reminders, and today's nudges, each with its friend's label", async () => {
    await promised(pool, a, "2026-12-26", "Dinner", [[priya, "open"]]);
    await promised(pool, a, "2026-12-22", "Text about the trip", [[noah, "open"]], { kind: "nudge", nudgeType: "rhythm" });
    await promised(pool, a, "2026-12-22", "Happy birthday", [[priya, "open"]], { kind: "nudge", nudgeType: "birthday" });
    await promised(pool, a, "2027-01-05", "Skiing", [[noah, "open"]]);
    await remind(a, { what: "Get a card", friendId: priya, happensOn: "2026-12-26", pings: [{ day: "2026-12-26", time: "09:00" }] });
    const found = await days(a, "", sentWith(["Noah", noah], ["Priya", priya]));
    expect(found).toMatchObject({ from: "2026-12-22", to: "2027-01-04", of: 4 });
    const today = found.days[0]?.items.map((i) => `${i.type} ${i.line}`).sort();
    expect(today).toEqual(["nudge Happy birthday with Priya", "nudge Text Noah about the trip"]);
    expect(lines(found).slice(1)).toEqual(["2026-12-26: promise Dinner with Priya, reminder Get a card with Priya"]);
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

describe("birthdays", () => {
  const birthday = async (id: string, month: number, day: number, more: Record<string, unknown> = {}) => {
    const saved = await call(a, "PATCH", `/v1/friends/${id}`, { birthday: { month, day }, ...more });
    expect(saved.statusCode).toBe(200);
  };

  // tools.md, "days" (Tim, 2026-12-23): "Whose birthday is coming up?" names no days, so birthdays reach 92 days ahead
  // while the rest stays at 14. Break: Leo's Feb 5 missed, or a promise that far ahead listed too.
  it("lists the birthdays of the next 92 days when no days are named", async () => {
    await birthday(noah, 2, 5);
    // 92 days from Tue Dec 22 end on Tue Mar 23.
    await birthday(priya, 3, 23);
    const mia = await friend(a, "Mia");
    await birthday(mia, 5, 16);
    await promised(pool, a, "2027-01-05", "Skiing", [[noah, "open"]]);
    const found = await days(a, "", sentWith(["Noah", noah], ["Priya", priya], ["Mia", mia]));
    expect(found).toMatchObject({ from: "2026-12-22", to: "2027-01-04", birthdaysTo: "2027-03-23", of: 2 });
    expect(found.days).toEqual([
      { day: "2027-02-05", items: [{ type: "birthday", line: "Noah's birthday", friends: ["f1"] }] },
      { day: "2027-03-23", items: [{ type: "birthday", line: "Priya's birthday", friends: ["f2"] }] },
    ]);
  });

  // Break: a birthday outside the days asked for, one gone by left out, or one over New Year read in the wrong year.
  it("lists only those on the days named, past or ahead, on a break or not", async () => {
    await birthday(noah, 12, 19);
    await birthday(priya, 1, 2);
    expect((await call(a, "PUT", `/v1/friends/${priya}/break`, { until: "2027-03-01" })).statusCode).toBe(200);
    expect(lines(await days(a, "last weekend"))).toEqual(["2026-12-19: birthday Noah's birthday"]);
    const found = await days(a, "in January");
    expect(lines(found)).toEqual(["2027-01-02: birthday Priya's birthday"]);
    expect(found).not.toHaveProperty("birthdaysTo");
  });

  // Decision 11: a friend saved with a number in their name goes by the name alone. Break: the number sent, or a friend in
  // Recently deleted still having a birthday.
  it("hides a number in a name, and leaves out friends in Recently deleted", async () => {
    await birthday(noah, 1, 1);
    await birthday(priya, 1, 2, { firstName: "Priya 415-555-0142" });
    expect((await call(a, "DELETE", `/v1/friends/${noah}`)).statusCode).toBeLessThan(300);
    const found = await days(a);
    expect(found.of).toBe(1);
    expect(JSON.stringify(found)).not.toContain("0142");
  });
});

describe("what never comes back", () => {
  // Break: a query that forgets whose rows they are.
  it("gives B none of A's", async () => {
    await call(a, "PATCH", `/v1/friends/${noah}`, { birthday: { month: 1, day: 1 } });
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
