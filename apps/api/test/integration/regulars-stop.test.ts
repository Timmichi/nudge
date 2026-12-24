import { randomUUID } from "node:crypto";
import pg from "pg";
import { afterAll, beforeAll, beforeEach, describe, expect, it } from "vitest";
import { topUpDates } from "../../src/modules/regulars/dates.js";
import { testAccounts, type TestAccounts } from "../support/accounts.js";
import { promiseHelpers, type Signed } from "../support/promises.js";

// Stop repeating and its Undo (specs/016-repeats, 8), on the real database: it ends the rule and deletes its open
// reminders, today's too; finished ones stay as they are. Expected answers from the spec, on Tue Dec 15 2026 at 10 AM
// in New York.
const pool = new pg.Pool({ connectionString: process.env.DATABASE_URL, max: 4 });
let accounts: TestAccounts;
const at = (iso: string) => {
  accounts.clock.now = new Date(iso);
};
const { call, friend, signedUp } = promiseHelpers(() => accounts);

beforeAll(async () => {
  accounts = await testAccounts(pool);
});
beforeEach(() => {
  at("2026-12-14T15:00:00Z");
});
afterAll(async () => {
  await accounts.app.close();
  await pool.end();
});

interface Listed {
  id: string;
  what: string;
  day: string | null;
  done: boolean;
  repeat?: object;
}
const saved = async (who: Signed, body: object): Promise<string> => {
  const sent = { actionId: randomUUID(), makes: "reminder", friendIds: [], text: "Take vitamins", time: "11:00", ...body };
  return (await call(who, "POST", "/v1/regulars", sent)).json<{ regular: { id: string } }>().regular.id;
};
// "Take vitamins" at 11 AM from Mon Dec 14, every day unless it says otherwise, with Monday's done; it's Tuesday. The
// repeat's id.
const vitamins = async (who: Signed, body: { friendIds?: string[]; repeat?: object } = {}): Promise<string> => {
  const id = await saved(who, { repeat: { every: "day", startsOn: "2026-12-14" }, ...body });
  expect((await call(who, "POST", `/v1/reminders/${(await tray(who))[0]?.id ?? ""}/done`, { actionId: randomUUID() })).statusCode).toBe(200);
  at("2026-12-15T15:00:00Z");
  return id;
};
const tray = async (who: Signed) => (await call(who, "GET", "/v1/today")).json<{ reminders: Listed[] }>().reminders;
const deleted = async (who: Signed) =>
  (await call(who, "GET", "/v1/recently-deleted")).json<{ reminders: Listed[] }>().reminders;
// Every "Take vitamins" not in Recently deleted, with its day of the month.
const rows = async (who: Signed) =>
  (
    await pool.query<{ id: string; day: number }>(
      `select id, extract(day from day)::int as day from reminders
       where user_id = $1 and what = 'Take vitamins' and deleted_at is null order by day`,
      [who.id],
    )
  ).rows;
const live = async (who: Signed): Promise<number[]> => (await rows(who)).map((row) => row.day);
const end = (who: Signed, id: string) => call(who, "POST", `/v1/regulars/${id}/end`);
const undo = (who: Signed, id: string) => call(who, "POST", `/v1/regulars/${id}/undo`);
// Saved on the 14th, so made up to the 21st.
const WEEK = [14, 15, 16, 17, 18, 19, 20, 21];

describe("POST /v1/regulars/:id/end", () => {
  // Break: a later date left behind, a finished one deleted, or the hourly job making more.
  it("deletes today's open one and every later one, and makes no more", async () => {
    const a = await signedUp("America/New_York");
    // Another one goes on, so the hourly job still comes by.
    await saved(a, { text: "Water the plants", repeat: { every: "week", weekdays: [5], startsOn: "2026-12-18" } });
    const id = await vitamins(a);
    const [todays] = await tray(a);
    const ended = await end(a, id);
    expect(ended.statusCode).toBe(200);
    expect(ended.json()).toMatchObject({ regular: { next: null, endedAt: "2026-12-15T15:00:00.000Z" }, dates: [] });
    expect(await tray(a)).toEqual([]);
    expect(await live(a)).toEqual([14]);
    await topUpDates(pool, new Date("2026-12-16T15:00:00Z"), { pretendDays: false, onError: () => undefined });
    expect(await live(a)).toEqual([14]);
    // Sent again because its answer never came: the same.
    at("2026-12-15T15:00:05Z");
    expect((await end(a, id)).json()).toMatchObject({ regular: { endedAt: "2026-12-15T15:00:00.000Z" } });
    // Recently deleted holds today's, not the week of later ones; brought back, it no longer repeats.
    expect((await deleted(a)).map((reminder) => reminder.id)).toEqual([todays?.id]);
    expect((await call(a, "POST", `/v1/reminders/${todays?.id ?? ""}/restore`)).statusCode).toBe(200);
    const [back] = await tray(a);
    expect(back).toMatchObject({ what: "Take vitamins", day: "2026-12-15" });
    expect(back).not.toHaveProperty("repeat");
    expect((await call(a, "PATCH", `/v1/regulars/${id}`, { text: "Take iron" })).statusCode).toBe(404);
  });

  // "It comes back as a reminder that doesn't repeat", so like any reminder it's in the tray until it's done. Break: it
  // leaves both lists, because a date of a repeat goes when its day ends.
  it("puts today's back in the tray when you restore it the day after", async () => {
    const a = await signedUp("America/New_York");
    const id = await vitamins(a);
    const [todays] = await tray(a);
    await end(a, id);
    at("2026-12-16T15:00:00Z");
    expect((await call(a, "POST", `/v1/reminders/${todays?.id ?? ""}/restore`)).statusCode).toBe(200);
    expect((await tray(a)).map((reminder) => reminder.id)).toEqual([todays?.id]);
    expect(await deleted(a)).toEqual([]);
  });

  // "Just today's", restored once its day has ended, while the repeat goes on: it comes back the same way. Break: it
  // leaves Recently deleted and is in no list.
  it("puts one you deleted by itself back in the tray when you restore it the day after", async () => {
    const a = await signedUp("America/New_York");
    await vitamins(a);
    const [todays] = await tray(a);
    expect((await call(a, "DELETE", `/v1/reminders/${todays?.id ?? ""}`)).statusCode).toBeLessThan(300);
    at("2026-12-16T15:00:00Z");
    const [next] = await tray(a);
    const back = await call(a, "POST", `/v1/reminders/${todays?.id ?? ""}/restore`);
    expect(back.json()).not.toHaveProperty("repeat");
    expect((await tray(a)).map((reminder) => reminder.id)).toEqual([todays?.id, next?.id]);
  });

  // While they're in Recently deleted, so are their reminders. Break: a stopped repeat's week back with them, or Undo
  // bringing back reminders for someone you deleted.
  it("leaves a repeat alone while its friend is in Recently deleted", async () => {
    const a = await signedUp("America/New_York");
    const sam = await friend(a, "Sam");
    const id = await vitamins(a, { friendIds: [sam] });
    expect((await call(a, "DELETE", `/v1/friends/${sam}`)).statusCode).toBe(204);
    expect((await end(a, id)).statusCode).toBe(404);
    expect((await call(a, "POST", `/v1/friends/${sam}/restore`)).statusCode).toBe(200);
    // It goes on from the day they're restored: a week from Tuesday the 15th.
    expect(await live(a)).toEqual([...WEEK, 22]);
    expect((await end(a, id)).statusCode).toBe(200);
    expect((await call(a, "DELETE", `/v1/friends/${sam}`)).statusCode).toBe(204);
    expect((await undo(a, id)).statusCode).toBe(404);
    expect(await live(a)).toEqual([]);
  });
});

describe("POST /v1/regulars/:id/undo", () => {
  // "Undo brings all back", within 10 seconds. Break: one you had deleted by itself coming back too, or a moved one
  // back on its old day.
  it("brings every one back as it was, for 10 seconds", async () => {
    const a = await signedUp("America/New_York");
    // Mondays to Thursdays: the 16th's deleted, the 17th's moved to the 19th.
    const id = await vitamins(a, { repeat: { every: "week", weekdays: [1, 2, 3, 4], startsOn: "2026-12-14" } });
    const [, , wednesday, thursday] = await rows(a);
    at("2026-12-15T14:59:00Z");
    expect((await call(a, "DELETE", `/v1/reminders/${wednesday?.id ?? ""}`)).statusCode).toBe(204);
    const moved = { actionId: randomUUID(), day: "2026-12-19" };
    expect((await call(a, "POST", `/v1/reminders/${thursday?.id ?? ""}/new-day`, moved)).statusCode).toBe(200);
    at("2026-12-15T15:00:00Z");
    const before = await rows(a);
    expect(before.map((row) => row.day)).toEqual([14, 15, 19, 21]);
    await end(a, id);
    at("2026-12-15T15:00:10Z");
    const undone = await undo(a, id);
    expect(undone.statusCode).toBe(200);
    expect(undone.json()).toMatchObject({ regular: { next: "2026-12-15", endedAt: null } });
    expect(await rows(a)).toEqual(before);
    expect((await tray(a))[0]).toMatchObject({ day: "2026-12-15", repeat: { words: "Mon, Tue, Wed, Thu" } });
    // Sent again: answered as it is.
    expect((await undo(a, id)).statusCode).toBe(200);
    await end(a, id);
    at("2026-12-15T15:00:21Z");
    const late = await undo(a, id);
    expect([late.statusCode, late.json()]).toEqual([409, { error: "too_late" }]);
    expect(await live(a)).toEqual([14]);
  });

  // Two accounts. Break: B stopping A's repeat, or bringing it back.
  it("refuses what isn't yours", async () => {
    const [a, b] = [await signedUp("America/New_York"), await signedUp("America/New_York")];
    const id = await vitamins(a);
    expect((await end(b, id)).statusCode).toBe(404);
    expect(await live(a)).toEqual(WEEK);
    await end(a, id);
    expect((await undo(b, id)).statusCode).toBe(404);
    expect((await undo(a, "nope")).statusCode).toBe(404);
    expect(await live(a)).toEqual([14]);
  });
});
