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
const { call, signedUp } = promiseHelpers(() => accounts);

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
// "Take vitamins" every day at 11 AM from Mon Dec 14, with Monday's done; it's Tuesday. The repeat's id.
const vitamins = async (who: Signed): Promise<string> => {
  const sent = { actionId: randomUUID(), makes: "reminder", friendIds: [], text: "Take vitamins", time: "11:00", repeat: { every: "day", startsOn: "2026-12-14" } };
  const id = (await call(who, "POST", "/v1/regulars", sent)).json<{ regular: { id: string } }>().regular.id;
  expect((await call(who, "POST", `/v1/reminders/${(await tray(who))[0]?.id ?? ""}/done`, { actionId: randomUUID() })).statusCode).toBe(200);
  at("2026-12-15T15:00:00Z");
  return id;
};
const tray = async (who: Signed) => (await call(who, "GET", "/v1/today")).json<{ reminders: Listed[] }>().reminders;
const deleted = async (who: Signed) =>
  (await call(who, "GET", "/v1/recently-deleted")).json<{ reminders: Listed[] }>().reminders;
// Every reminder not in Recently deleted, by its day of the month.
const live = async (who: Signed): Promise<number[]> =>
  (
    await pool.query<{ day: number }>(
      "select extract(day from day)::int as day from reminders where user_id = $1 and deleted_at is null order by day",
      [who.id],
    )
  ).rows.map((row) => row.day);
const end = (who: Signed, id: string) => call(who, "POST", `/v1/regulars/${id}/end`);
const undo = (who: Signed, id: string) => call(who, "POST", `/v1/regulars/${id}/undo`);
// Saved on the 14th, so made up to the 21st.
const WEEK = [14, 15, 16, 17, 18, 19, 20, 21];

describe("POST /v1/regulars/:id/end", () => {
  // Break: a later date left behind, a finished one deleted, or the hourly job making more.
  it("deletes today's open one and every later one, and makes no more", async () => {
    const a = await signedUp("America/New_York");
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
});

describe("POST /v1/regulars/:id/undo", () => {
  // "Undo brings all back", within 10 seconds. Break: one you had deleted by itself coming back too, or a moved one
  // back on its old day.
  it("brings every one back as it was, for 10 seconds", async () => {
    const a = await signedUp("America/New_York");
    const id = await vitamins(a);
    const ids = (await pool.query<{ id: string }>("select id from reminders where user_id = $1 order by day", [a.id])).rows.map((row) => row.id);
    at("2026-12-15T14:59:00Z");
    expect((await call(a, "DELETE", `/v1/reminders/${ids[3] ?? ""}`)).statusCode).toBe(204);
    at("2026-12-15T15:00:00Z");
    const week = WEEK.filter((day) => day !== 17);
    expect(await live(a)).toEqual(week);
    await end(a, id);
    at("2026-12-15T15:00:10Z");
    const undone = await undo(a, id);
    expect(undone.statusCode).toBe(200);
    expect(undone.json()).toMatchObject({ regular: { next: "2026-12-15", endedAt: null } });
    expect(await live(a)).toEqual(week);
    expect((await tray(a))[0]).toMatchObject({ day: "2026-12-15", repeat: { words: "Every day" } });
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
