import { randomUUID } from "node:crypto";
import pg from "pg";
import { afterAll, beforeAll, beforeEach, describe, expect, it } from "vitest";
import { testAccounts, type TestAccounts } from "../support/accounts.js";
import { promiseHelpers, type Signed } from "../support/promises.js";

// Reminders in GET /v1/coming-up (specs/012-reminders, spec 6 and decision 5; plan.md "Changed"), on the real
// database. Expected answers from the spec, on Thu Dec 10 2026 at 10 AM in Los Angeles: tomorrow is Fri the 11th, the
// 14th day is Thu the 24th.
const pool = new pg.Pool({ connectionString: process.env.DATABASE_URL, max: 2 });
let accounts: TestAccounts;
const { call, signedUp, friend, make } = promiseHelpers(() => accounts);
const THU_10AM = new Date("2026-12-10T18:00:00Z");

beforeAll(async () => {
  accounts = await testAccounts(pool);
});
beforeEach(() => {
  accounts.clock.now = THU_10AM;
});
afterAll(async () => {
  await accounts.app.close();
  await pool.end();
});

type Item = { type: string; promise?: { text: string }; reminder?: { what: string; friendId: string | null } };
interface Answer {
  days: { date: string; items: Item[] }[];
  months: { month: string; count: number; days: { date: string; items: Item[] }[] }[];
  noDayYet: { what: string; day: string | null; pings: unknown[] }[];
}
const comingUp = async (who: Signed): Promise<Answer> => {
  const read = await call(who, "GET", "/v1/coming-up");
  expect(read.statusCode).toBe(200);
  return read.json<Answer>();
};
// Each day as "date: what, what", a promise's words or a reminder's.
const listed = (days: { date: string; items: Item[] }[]) =>
  days.map((d) => `${d.date}: ${d.items.map((i) => `${i.type} ${i.promise?.text ?? i.reminder?.what ?? "?"}`).join(", ")}`);

const remind = async (who: Signed, body: Record<string, unknown>): Promise<string> => {
  const made = await call(who, "POST", "/v1/reminders", { actionId: randomUUID(), ...body });
  expect(made.statusCode).toBe(201);
  return made.json<{ id: string }>().id;
};

describe("reminders in Coming up", () => {
  // Spec 6 and decision 5: each reminder on its day (WHEN IT HAPPENS, or with none its last ping's day), after the
  // day's promises, by next ping; a later month counts them; today's isn't listed (Today has it). Break: a reminder
  // on its first ping's day, listed today, before the promises, or left out of a month's count.
  it("puts each reminder on its day, after that day's promises, by next ping", async () => {
    const a = await signedUp("America/Los_Angeles");
    const sam = await friend(a, "Sam");
    await make(a, { text: "Dinner", day: "2026-12-12", time: "19:00", friendIds: [sam] });
    // Tim's Sunday example: a ping Friday, its day Sunday.
    await remind(a, {
      friendId: sam,
      what: "Send Sam the photos",
      happensOn: "2026-12-13",
      pings: [{ day: "2026-12-11", time: "09:00" }],
    });
    await remind(a, { what: "Take the bins out", pings: [{ day: "2026-12-12", time: "20:00" }] });
    await remind(a, { what: "Call the dentist", pings: [{ day: "2026-12-12", time: "08:00" }] });
    await remind(a, { what: "Water the plants", pings: [{ day: "2026-12-10", time: "16:00" }] });
    await remind(a, { what: "Book flights", pings: [{ day: "2027-03-01", time: "09:00" }] });

    const { days, months } = await comingUp(a);
    expect(listed(days)).toEqual([
      "2026-12-12: promise Dinner, reminder Call the dentist, reminder Take the bins out",
      "2026-12-13: reminder Send Sam the photos",
    ]);
    expect(days[1]?.items[0]?.reminder).toMatchObject({ friendId: sam });
    expect(listed(months[0]?.days ?? [])).toEqual(["2027-03-01: reminder Book flights"]);
  });

  // /code-review: a month's count is its promises ("March · 2" opens to promises, and the header says "2 promises
  // ahead"), so reminders don't add to it. Break: the count adds a month's reminders, so "March · 2" opens to one.
  it("counts only promises in a later month", async () => {
    const a = await signedUp("America/Los_Angeles");
    const sam = await friend(a, "Sam");
    expect((await make(a, { text: "Trip", day: "2027-01-12", friendIds: [sam] })).statusCode).toBe(201);
    await remind(a, { what: "Book flights", pings: [{ day: "2027-01-10", time: "09:00" }] });
    await remind(a, { what: "Renew passport", pings: [{ day: "2027-02-05", time: "09:00" }] });

    const { months } = await comingUp(a);
    expect(months.map((m) => [m.month, m.count])).toEqual([
      ["2027-01", 1],
      ["2027-02", 0],
    ]);
  });

  // Spec 6 and "Smaller rules": a reminder with No day yet is in its own list, newest first, never on a day. Break:
  // No day yet left out, or shown on a day.
  it("lists No day yet on its own, newest first", async () => {
    const a = await signedUp("America/Los_Angeles");
    await remind(a, { what: "Find a new dentist", pings: [] });
    await remind(a, { what: "Fix the bike", pings: [] });

    const answer = await comingUp(a);
    expect(answer.noDayYet.map((r) => [r.what, r.day, r.pings])).toEqual([
      ["Fix the bike", null, []],
      ["Find a new dentist", null, []],
    ]);
    expect(answer.days).toEqual([]);
  });

  // Spec 4, 11 and decision 2: done, deleted, a deleted friend's, another account's and a promise's own reminder
  // aren't listed. Break: Coming up reading done_at, deleted_at or the friend wrong, or listing every promise twice.
  it("leaves out done, deleted, a deleted friend's, a promise's own and anyone else's", async () => {
    const a = await signedUp("America/Los_Angeles");
    const b = await signedUp("America/Los_Angeles");
    const sam = await friend(a, "Sam");
    const leo = await friend(a, "Leo");
    const ping = [{ day: "2026-12-12", time: "09:00" }];
    await remind(a, { what: "Stays", pings: ping });
    const done = await remind(a, { what: "Done", pings: ping });
    expect((await call(a, "POST", `/v1/reminders/${done}/done`, { actionId: randomUUID() })).statusCode).toBe(200);
    const deleted = await remind(a, { what: "Deleted", pings: ping });
    expect((await call(a, "DELETE", `/v1/reminders/${deleted}`)).statusCode).toBe(204);
    await remind(a, { friendId: leo, what: "Leo's", pings: ping });
    expect((await call(a, "DELETE", `/v1/friends/${leo}`)).statusCode).toBe(204);
    const noDayDone = await remind(a, { what: "No day, done", pings: [] });
    expect((await call(a, "POST", `/v1/reminders/${noDayDone}/done`, { actionId: randomUUID() })).statusCode).toBe(200);
    // Its reminder is on by default (spec 7): the promise shows, its reminder doesn't.
    await make(a, { text: "Dinner", day: "2026-12-12", time: "19:00", friendIds: [sam] });
    // Kept early with a ping still to come: its pings stop with it, and it never becomes a reminder of its own (Tim,
    // 2026-12-22).
    const lunch = await make(a, { text: "Lunch", day: "2026-12-12", time: "13:00", friendIds: [sam] });
    const kept = await call(a, "POST", `/v1/bubbles/${lunch.json<{ id: string }>().id}/done`, { actionId: randomUUID() });
    expect(kept.statusCode).toBe(200);

    const answer = await comingUp(a);
    expect(listed(answer.days)).toEqual(["2026-12-12: promise Dinner, reminder Stays"]);
    expect(answer.noDayYet).toEqual([]);
    expect(await comingUp(b)).toEqual({ days: [], months: [], noDayYet: [], repeating: [] });
  });
});
