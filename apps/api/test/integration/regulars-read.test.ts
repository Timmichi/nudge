import { randomUUID } from "node:crypto";
import pg from "pg";
import { afterAll, beforeAll, beforeEach, describe, expect, it } from "vitest";
import { testAccounts, type TestAccounts } from "../support/accounts.js";
import { promiseHelpers, type Signed } from "../support/promises.js";

// GET /v1/regulars, a friend's repeats, and how each is going (specs/016-repeats, 4 and 9), on the real database.
// Expected answers from the spec, from Mon Dec 14 2026 in New York.
const pool = new pg.Pool({ connectionString: process.env.DATABASE_URL, max: 4 });
let accounts: TestAccounts;
const { call, signedUp, friend } = promiseHelpers(() => accounts);
// 10 AM on this day of December.
const on = (day: number) => {
  accounts.clock.now = new Date(`2026-12-${String(day)}T15:00:00Z`);
};

beforeAll(async () => {
  accounts = await testAccounts(pool);
});
beforeEach(() => {
  on(14);
});
afterAll(async () => {
  await accounts.app.close();
  await pool.end();
});

interface Listed {
  id: string;
  text: string;
  next: string;
  recent: { done: number; of: number } | null;
}
const EVERY_DAY = { every: "day", startsOn: "2026-12-14" };
const make = async (who: Signed, friendIds: string[], text: string, repeat: object): Promise<string> => {
  const made = await call(who, "POST", "/v1/regulars", { actionId: randomUUID(), makes: "reminder", friendIds, text, time: "11:00", repeat });
  expect(made.statusCode).toBe(201);
  return made.json<{ regular: { id: string } }>().regular.id;
};
const list = (who: Signed, friendId: string) => call(who, "GET", `/v1/regulars?friendId=${friendId}`);
const listed = async (who: Signed, friendId: string) => (await list(who, friendId)).json<{ regulars: Listed[] }>().regulars;
const recent = async (who: Signed, friendId: string) => (await listed(who, friendId))[0]?.recent;
const todays = async (who: Signed) => (await call(who, "GET", "/v1/today")).json<{ reminders: { id: string }[] }>().reminders[0]?.id ?? "";
const done = async (who: Signed) => {
  expect((await call(who, "POST", `/v1/reminders/${await todays(who)}/done`, { actionId: randomUUID() })).statusCode).toBe(200);
};

describe("GET /v1/regulars", () => {
  // Break: another friend's, a stopped or an ended one in the list, or another account's friend answered.
  it("lists the repeats for one friend that go on, soonest first", async () => {
    const [a, b] = [await signedUp("America/New_York"), await signedUp("America/New_York")];
    const [june, noah] = [await friend(a, "June"), await friend(a, "Noah")];
    await make(a, [june], "Call June", { every: "week", weekdays: [3], startsOn: "2026-12-14" });
    await make(a, [june], "Text June", EVERY_DAY);
    await make(a, [june], "Water June's plants", { ...EVERY_DAY, endsOn: "2026-12-14" });
    const stopped = await make(a, [june], "Send June a photo", EVERY_DAY);
    await make(a, [noah], "Text Noah", EVERY_DAY);
    await make(a, [], "Take vitamins", EVERY_DAY);
    expect((await call(a, "POST", `/v1/regulars/${stopped}/end`)).statusCode).toBe(200);
    on(15);
    expect((await listed(a, june)).map(({ text, next }) => [text, next])).toEqual([
      ["Text June", "2026-12-15"],
      ["Call June", "2026-12-16"],
    ]);
    expect((await list(b, june)).statusCode).toBe(404);
    expect((await call(a, "DELETE", `/v1/friends/${june}`)).statusCode).toBeLessThan(300);
    expect((await list(a, june)).statusCode).toBe(404);
  });

  // The spec's "Done 5 of the last 7 days". Break: today counted as missed while it's still open, days to come counted,
  // or more than the last 7.
  it("counts the last 7 days whose day has ended, and today's once it's done", async () => {
    const a = await signedUp("America/New_York");
    const june = await friend(a, "June");
    await make(a, [june], "Text June", EVERY_DAY);
    expect(await recent(a, june)).toBeNull();
    for (const day of [15, 16, 18, 19, 20]) {
      on(day);
      await done(a);
    }
    on(21);
    expect(await recent(a, june)).toEqual({ done: 5, of: 7 });
    await done(a);
    expect(await recent(a, june)).toEqual({ done: 6, of: 7 });
  });

  // The spec's "Done 3 of the last 4 times". Break: the days between its dates counted as missed.
  it("counts times, not days, for one that isn't daily", async () => {
    const a = await signedUp("America/New_York");
    const june = await friend(a, "June");
    await make(a, [june], "Text June", { every: "week", weekdays: [1, 3, 5], startsOn: "2026-12-14" });
    for (const day of [14, 18, 21]) {
      on(day);
      await done(a);
    }
    expect(await recent(a, june)).toEqual({ done: 3, of: 4 });
  });

  // "Counting only dates whose day has ended": Monday's moved to Wednesday isn't over on Tuesday. Break: it counted as
  // missed from its first day, or one you deleted counted as missed.
  it("leaves out one moved to a later day and one you deleted", async () => {
    const a = await signedUp("America/New_York");
    const june = await friend(a, "June");
    await make(a, [june], "Text June", { every: "week", weekdays: [1, 4, 5], startsOn: "2026-12-14" });
    const moved = await todays(a);
    expect((await call(a, "POST", `/v1/reminders/${moved}/new-day`, { day: "2026-12-16", actionId: randomUUID() })).statusCode).toBe(200);
    on(15);
    expect(await recent(a, june)).toBeNull();
    on(17);
    expect(await recent(a, june)).toEqual({ done: 0, of: 1 });
    expect((await call(a, "DELETE", `/v1/reminders/${await todays(a)}`)).statusCode).toBeLessThan(300);
    on(18);
    expect(await recent(a, june)).toEqual({ done: 0, of: 1 });
  });

  // "Each rule once, with who, its repeat and its next date", the day it's on now. Break: `next` as the date a moved one
  // was made for, the repeat gone from the list before its last one's new day, or a far one hiding a nearer date.
  it("says a moved one's new day is next, unless another date comes first", async () => {
    const a = await signedUp("America/New_York");
    const [june, noah] = [await friend(a, "June"), await friend(a, "Noah")];
    const move = async (day: string) => {
      expect((await call(a, "POST", `/v1/reminders/${await todays(a)}/new-day`, { day, actionId: randomUUID() })).statusCode).toBe(200);
    };
    await make(a, [june], "Call June", { every: "week", weekdays: [1], startsOn: "2026-12-14", endsOn: "2026-12-14" });
    await move("2026-12-16");
    await make(a, [noah], "Call Noah", { every: "month", monthDay: 14, startsOn: "2026-12-14" });
    await move("2027-01-20");
    expect((await listed(a, noah)).map(({ next }) => next)).toEqual(["2027-01-14"]);
    on(15);
    expect((await listed(a, june)).map(({ next }) => next)).toEqual(["2026-12-16"]);
    on(17);
    expect(await listed(a, june)).toEqual([]);
  });
});
