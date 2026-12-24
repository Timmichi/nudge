import { randomUUID } from "node:crypto";
import pg from "pg";
import { afterAll, beforeAll, beforeEach, describe, expect, it } from "vitest";
import { testAccounts, type TestAccounts } from "../support/accounts.js";
import { promiseHelpers, type Signed } from "../support/promises.js";

// Adding Repeats to a saved reminder (specs/016-repeats): it becomes the first date, never a second one beside it, on
// the real database. Expected answers from the spec, on Mon Dec 14 2026 in New York.
const pool = new pg.Pool({ connectionString: process.env.DATABASE_URL, max: 4 });
let accounts: TestAccounts;
const at = (iso: string) => {
  accounts.clock.now = new Date(iso);
};
const { call, signedUp } = promiseHelpers(() => accounts);

beforeAll(async () => {
  accounts = await testAccounts(pool);
});
// 8 AM.
beforeEach(() => {
  at("2026-12-14T13:00:00Z");
});
afterAll(async () => {
  await accounts.app.close();
  await pool.end();
});

const startsOn = "2026-12-14";
const reminder = async (who: Signed, body: object = {}): Promise<string> =>
  (await call(who, "POST", "/v1/reminders", { actionId: randomUUID(), what: "Take vitamins", ...body })).json<{ id: string }>().id;
const repeat = (who: Signed, fromReminderId: string, body: object = {}) =>
  call(who, "POST", "/v1/regulars", {
    actionId: randomUUID(),
    makes: "reminder",
    friendIds: [],
    text: "Take vitamins",
    time: "09:00",
    repeat: { every: "day", startsOn },
    fromReminderId,
    ...body,
  });
// Every reminder: "14 Take vitamins 09:00", with its pings, sent ones too.
const rows = async (who: Signed): Promise<{ id: string; line: string }[]> =>
  (
    await pool.query<{ id: string; line: string }>(
      `select r.id, concat_ws(' ', to_char(r.day, 'FMDD'), r.what,
         (select string_agg(to_char(p.time, 'HH24:MI'), ', ' order by p.day, p.time) from reminder_pings p where p.reminder_id = r.id)) as line
       from reminders r where r.user_id = $1 order by r.day`,
      [who.id],
    )
  ).rows;
const vitamins = (...days: number[]) => days.map((day) => `${String(day)} Take vitamins 09:00`);

describe("POST /v1/regulars with fromReminderId", () => {
  // Today's 9 AM one, made to repeat at 10 AM. Break: a second one today, or today's lost because its ping has passed.
  it("makes today's reminder the first date, also after its ping", async () => {
    const a = await signedUp("America/New_York");
    const id = await reminder(a, { happensOn: startsOn, pings: [{ day: startsOn, time: "09:00" }] });
    // As the ping job leaves it.
    await pool.query("update reminder_pings set sent_at = $2 where reminder_id = $1", [id, "2026-12-14T14:00:00Z"]);
    at("2026-12-14T15:00:00Z");
    const actionId = randomUUID();
    const answer = await repeat(a, id, { actionId });
    expect(answer.statusCode).toBe(201);
    expect(answer.json()).toMatchObject({ regular: { next: startsOn, repeat: { startsOn } } });
    const all = await rows(a);
    expect(all.map((row) => row.line)).toEqual(vitamins(14, 15, 16, 17, 18, 19, 20, 21));
    expect(all[0]?.id).toBe(id);
    const tray = (await call(a, "GET", "/v1/today")).json<{ reminders: object[] }>().reminders;
    expect(tray).toMatchObject([{ id, happensOn: null, repeat: { words: "Every day" } }]);
    // Sent again because its answer never came.
    expect((await repeat(a, id, { actionId })).statusCode).toBe(200);
    expect(await rows(a)).toHaveLength(8);
  });

  // One with No day yet, set to repeat on Thursdays with new words. Break: it staying in the tray beside Thursday's.
  it("moves one with no day to the repeat's first date, with its words and pings", async () => {
    const a = await signedUp("America/New_York");
    const id = await reminder(a);
    await repeat(a, id, { text: "Water plants", time: "18:00", repeat: { every: "week", weekdays: [4], startsOn } });
    expect(await rows(a)).toEqual([{ id, line: "17 Water plants 18:00" }]);
    expect((await call(a, "GET", "/v1/today")).json()).toMatchObject({ reminders: [] });
  });

  // Rent on Feb 1, made monthly, moved to Feb 3, then deleted. "One you moved by itself keeps its day", and a deleted
  // date isn't made again. Break: next is Feb 1, a day with nothing on it that is never made.
  it("says the day you moved the first one to is next, then the next month's", async () => {
    const a = await signedUp("America/New_York");
    const id = await reminder(a, { what: "Rent", happensOn: "2027-02-01" });
    const made = await repeat(a, id, { text: "Rent", repeat: { every: "month", monthDay: 1, startsOn: "2027-02-01" } });
    const regular = made.json<{ regular: { id: string; next: string } }>().regular;
    expect(regular.next).toBe("2027-02-01");
    const next = async () =>
      (await call(a, "PATCH", `/v1/regulars/${regular.id}`, { details: "By card" })).json<{ regular: { next: string } }>().regular.next;
    expect((await call(a, "POST", `/v1/reminders/${id}/new-day`, { actionId: randomUUID(), day: "2027-02-03" })).statusCode).toBe(200);
    expect(await next()).toBe("2027-02-03");
    expect((await call(a, "DELETE", `/v1/reminders/${id}`)).statusCode).toBe(204);
    expect(await next()).toBe("2027-03-01");
  });

  // Break: B's repeat taking A's reminder, or a finished or already repeating one taken.
  it("refuses one that isn't yours, is done or already repeats, and makes nothing", async () => {
    const [a, b] = [await signedUp("America/New_York"), await signedUp("America/New_York")];
    const id = await reminder(a, { happensOn: startsOn });
    expect((await repeat(b, id)).statusCode).toBe(404);
    expect(await rows(b)).toEqual([]);
    await call(a, "POST", `/v1/reminders/${id}/done`, { actionId: randomUUID() });
    expect((await repeat(a, id)).statusCode).toBe(400);
    expect(await rows(a)).toHaveLength(1);
    const other = await reminder(a, { happensOn: "2026-12-15" });
    expect((await repeat(a, other)).statusCode).toBe(201);
    const made = await rows(a);
    expect((await repeat(a, other)).statusCode).toBe(400);
    expect(await rows(a)).toEqual(made);
  });
});
