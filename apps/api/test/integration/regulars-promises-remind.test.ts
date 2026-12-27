import { randomUUID } from "node:crypto";
import pg from "pg";
import { afterAll, beforeAll, beforeEach, describe, expect, it } from "vitest";
import { topUpDates } from "../../src/modules/regulars/dates.js";
import { testAccounts, type TestAccounts } from "../support/accounts.js";
import { promiseHelpers, type Signed } from "../support/promises.js";

// Each date of a repeating promise has its own reminder, from the repeat's Remind me (specs/016-repeats, 11), on the real
// database. Expected answers from the spec and a one-time promise's Remind me (specs/012-reminders), from Mon Dec 14 2026
// at 10 AM in New York.
const pool = new pg.Pool({ connectionString: process.env.DATABASE_URL, max: 4 });
let accounts: TestAccounts;
const { call, signedUp, friend } = promiseHelpers(() => accounts);
// The time on this day of December.
const at = (day: number, time: string) => {
  accounts.clock.now = new Date(`2026-12-${String(day)}T${time}:00-05:00`);
};

beforeAll(async () => {
  accounts = await testAccounts(pool);
});
beforeEach(() => {
  at(14, "10:00");
});
afterAll(async () => {
  await accounts.app.close();
  await pool.end();
});

const startsOn = "2026-12-14";
const weekly = (...weekdays: number[]) => ({ every: "week", weekdays, startsOn });
// Saves "Gym with June" and gives the repeat's id.
const gym = async (who: Signed, body: object): Promise<string> => {
  const sent = { actionId: randomUUID(), makes: "promise", friendIds: [await friend(who, "June")], text: "Gym", countsAs: "meet_up", ...body };
  const made = await call(who, "POST", "/v1/regulars", sent);
  expect(made.statusCode).toBe(201);
  return made.json<{ regular: { id: string } }>().regular.id;
};
interface Shown {
  id: string;
  day: string;
  reminder: { on: boolean; pings: { day: string; time: string; sent: boolean }[] } | null;
}
const shown = async (who: Signed) =>
  (await call(who, "GET", "/v1/today")).json<{ days: { bubbles: Shown[] }[] }>().days.flatMap((day) => day.bubbles);
// Each date's reminder: "15 on: 15 17:00".
const reminders = async (who: Signed) =>
  (await shown(who)).map(({ day, reminder }) =>
    [`${day.slice(8)} ${reminder?.on ? "on" : "off"}:`, ...(reminder?.pings ?? []).map((p) => `${p.day.slice(8)} ${p.time}${p.sent ? " sent" : ""}`)].join(" "),
  );
const remind = (who: Signed, id: string, to: object) => call(who, "PATCH", `/v1/regulars/${id}`, { remind: to });

describe("a repeating promise's reminders", () => {
  // Break: a date made with no reminder, now or by the job, or one that pings when the same one-time promise wouldn't: a
  // week early at 9 AM, as one saved more than 7 days ahead does.
  it("gives each date the reminder a one-time promise has", async () => {
    const [a, b] = [await signedUp("America/New_York"), await signedUp("America/New_York")];
    await gym(a, { repeat: weekly(2, 4), time: "18:00" });
    expect(await reminders(a)).toEqual(["15 on: 15 17:00", "17 on: 17 17:00"]);
    const failed: string[] = [];
    // The run that makes Dec 22's: 2:05 AM on Dec 15, an hour before its day starts.
    await topUpDates(pool, new Date("2026-12-15T07:05:00Z"), { pretendDays: false, onError: (_, userId) => failed.push(userId) });
    expect(failed).not.toContain(a.id);
    at(16, "10:00");
    expect(await reminders(a)).toEqual(["15 on: 15 17:00", "17 on: 17 17:00", "22 on: 22 17:00"]);
    // With no time it starts off, keeping 9 AM for when it's switched on.
    at(14, "10:00");
    await gym(b, { repeat: weekly(2) });
    expect(await reminders(b)).toEqual(["15 off: 15 09:00"]);
  });

  // Break: the repeat's own pings on the wrong day, one that has passed sent late, or Remind me off still pinging.
  it("uses the repeat's own pings and switch", async () => {
    const [a, b] = [await signedUp("America/New_York"), await signedUp("America/New_York")];
    const pings = [{ daysBefore: 1, time: "20:00" }, { daysBefore: 0, time: "09:00" }];
    await gym(a, { repeat: weekly(1, 2), remind: { on: true, pings } });
    // Monday's have both passed: off, with nothing to send.
    expect(await reminders(a)).toEqual(["14 off:", "15 on: 14 20:00 15 09:00"]);
    await gym(b, { repeat: weekly(2), time: "18:00", remind: { on: false } });
    expect(await reminders(b)).toEqual(["15 off: 15 17:00"]);
  });
});

describe("PATCH /v1/regulars/:id, a promise's Remind me", () => {
  // "Switching it off stops the pings of every date from now, made ones included; on again brings them back." Break: only
  // later dates changed, a kept one changed too, or another account's repeat found.
  it("switches every open date off, and on again", async () => {
    const [a, b] = [await signedUp("America/New_York"), await signedUp("America/New_York")];
    const id = await gym(a, { repeat: weekly(1, 2, 4), time: "18:00" });
    const monday = (await shown(a))[0]?.id ?? "";
    expect((await call(a, "POST", `/v1/bubbles/${monday}/done`, { actionId: randomUUID() })).statusCode).toBe(200);
    expect((await remind(b, id, { on: false })).statusCode).toBe(404);
    const off = await remind(a, id, { on: false });
    expect(off.statusCode).toBe(200);
    expect(off.json<{ regular: object }>().regular).toMatchObject({ remind: { on: false, pings: null } });
    expect(await reminders(a)).toEqual(["14 on: 14 17:00", "15 off: 15 17:00", "17 off: 17 17:00"]);
    expect((await remind(a, id, { on: true })).statusCode).toBe(200);
    expect(await reminders(a)).toEqual(["14 on: 14 17:00", "15 on: 15 17:00", "17 on: 17 17:00"]);
  });

  // Break: new pings on later dates only, today's own ping sent a second time once it's switched off and on, or a date
  // you set by itself changed back by the same change sent again.
  it("gives the open dates its new pings, and never repeats one already sent", async () => {
    const a = await signedUp("America/New_York");
    const id = await gym(a, { repeat: weekly(1, 2), time: "18:00" });
    const [monday, tuesday] = await shown(a);
    at(14, "17:30");
    await pool.query("update reminder_pings set sent_at = $1 where day = '2026-12-14' and reminder_id in (select r.id from reminders r where r.promise_id = $2)", [
      accounts.clock.now,
      monday?.id,
    ]);
    await remind(a, id, { on: false });
    await remind(a, id, { on: true });
    expect(await reminders(a)).toEqual(["14 off: 14 17:00 sent", "15 on: 15 17:00"]);
    const pings = [{ daysBefore: 0, time: "17:45" }];
    await remind(a, id, { on: true, pings });
    expect(await reminders(a)).toEqual(["14 on: 14 17:00 sent 14 17:45", "15 on: 15 17:45"]);
    const own = (await pool.query<{ id: string }>("select id from reminders where promise_id = $1", [tuesday?.id])).rows[0]?.id ?? "";
    expect((await call(a, "PATCH", `/v1/reminders/${own}`, { on: false })).statusCode).toBe(200);
    await remind(a, id, { on: true, pings });
    expect((await reminders(a))[1]).toBe("15 off: 15 17:45");
  });
});
