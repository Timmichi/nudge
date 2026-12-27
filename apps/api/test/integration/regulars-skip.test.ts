import { randomUUID } from "node:crypto";
import pg from "pg";
import { afterAll, beforeAll, beforeEach, describe, expect, it } from "vitest";
import { topUpDates } from "../../src/modules/regulars/dates.js";
import { testAccounts, type TestAccounts } from "../support/accounts.js";
import { promiseHelpers, type Signed } from "../support/promises.js";

// Skipping one date of a repeating promise (specs/016-repeats, 6), on the real database: free before its day, and the
// second in a row asks "Stop repeating Gym with June?". Expected answers from the spec, for "Gym with June, every Tue"
// saved on Mon Dec 14 2026 at 10 AM in New York.
const pool = new pg.Pool({ connectionString: process.env.DATABASE_URL, max: 4 });
let accounts: TestAccounts;
const { call, signedUp, friend } = promiseHelpers(() => accounts);
const at = (iso: string) => {
  accounts.clock.now = new Date(iso);
};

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

const weekly = (...weekdays: number[]) => ({ every: "week", weekdays, startsOn: "2026-12-14" });
const gym = async (who: Signed, friendIds: string[], repeat: object = weekly(2)): Promise<string> => {
  const sent = { actionId: randomUUID(), makes: "promise", friendIds, text: "Gym", countsAs: "meet_up", time: "18:00", repeat };
  const made = await call(who, "POST", "/v1/regulars", sent);
  expect(made.statusCode).toBe(201);
  return made.json<{ regular: { id: string } }>().regular.id;
};
const skip = (who: Signed, id: string, day: string, actionId = randomUUID()) =>
  call(who, "POST", `/v1/regulars/${id}/skip`, { actionId, day });
const callOff = (who: Signed, id: string, body: object = {}) =>
  call(who, "POST", `/v1/bubbles/${id}/call-off`, { actionId: randomUUID(), ...body });
interface Shown {
  id: string;
  day: string;
}
const shown = async (who: Signed): Promise<Shown[]> =>
  (await call(who, "GET", "/v1/today")).json<{ days: { bubbles: Shown[] }[] }>().days.flatMap((day) => day.bubbles);
const days = async (who: Signed) => (await shown(who)).map((bubble) => bubble.day);
const idOn = async (who: Signed, day: string) => (await shown(who)).find((bubble) => bubble.day === day)?.id ?? "";
// The day starts: the job has run at 2:05 AM, and it's 10 AM.
const morningOf = async (day: string): Promise<void> => {
  await topUpDates(pool, new Date(`${day}T07:05:00Z`), { pretendDays: false, onError: () => undefined });
  at(`${day}T15:00:00Z`);
};

describe("POST /v1/regulars/:id/skip", () => {
  // Break: the first skip asking, the second not, a call-off left out of the count, or one you took back still in it.
  it("calls the date off for free, and asks at the second in a row", async () => {
    const a = await signedUp("America/New_York");
    const id = await gym(a, [await friend(a, "June")]);
    const first = await skip(a, id, "2026-12-15");
    expect([first.statusCode, first.json()]).toMatchObject([200, { askToEnd: false }]);
    expect(await days(a)).toEqual([]);
    await morningOf("2026-12-16");
    const second = await callOff(a, await idOn(a, "2026-12-22"));
    expect(second.json()).toMatchObject({ bubble: { state: "cancelled", day: "2026-12-22" }, askToEnd: true });
    const changeId = second.json<{ changeId: string }>().changeId;
    const undone = await call(a, "POST", `/v1/bubbles/${second.json<{ bubble: Shown }>().bubble.id}/undo`, { changeId });
    expect(undone.statusCode).toBe(200);
    await morningOf("2026-12-23");
    expect((await skip(a, id, "2026-12-29")).json()).toMatchObject({ askToEnd: false });
    // Nothing was broken: Dec 22 waits in the check-in, and the two skipped ones don't.
    const waiting = (await call(a, "GET", "/v1/check-in")).json<{ days: { day: string }[] }>().days;
    expect(waiting.map((day) => day.day)).toEqual(["2026-12-22"]);
  });

  // Coming up shows a monthly one's next date weeks before the job makes it. Break: it can't be skipped, it's still
  // the next one after, the job makes it again, or a refused skip leaves March's promise saved weeks early.
  it("skips a date that isn't made yet", async () => {
    const a = await signedUp("America/New_York");
    const june = await friend(a, "June");
    const id = await gym(a, [june], { every: "month", monthDay: 20, startsOn: "2026-12-14" });
    const next = async () =>
      (await call(a, "GET", `/v1/regulars?friendId=${june}`)).json<{ regulars: { next: string }[] }>().regulars.map((one) => one.next);
    expect((await skip(a, id, "2026-12-20")).json()).toMatchObject({ askToEnd: false });
    expect(await next()).toEqual(["2027-01-20"]);
    // Two ahead: the one between them is still on.
    expect((await skip(a, id, "2027-02-20")).json()).toMatchObject({ askToEnd: false });
    const actionId = randomUUID();
    expect((await skip(a, id, "2027-01-20", actionId)).json()).toMatchObject({ askToEnd: true });
    // Its answer never came, so the app sends it again.
    expect((await skip(a, id, "2027-01-20", actionId)).json()).toMatchObject({ askToEnd: true });
    expect(await next()).toEqual(["2027-03-20"]);
    await morningOf("2027-01-14");
    expect(await days(a)).toEqual([]);
    // An actionId that skipped another date.
    expect((await skip(a, id, "2027-03-20", actionId)).statusCode).toBe(400);
    expect((await call(a, "PATCH", `/v1/regulars/${id}`, { text: "Gym" })).json()).toMatchObject({ dates: ["2027-01-20", "2027-02-20"] });
    // Not one of its dates, or one that has gone by.
    expect((await skip(a, id, "2027-03-21")).statusCode).toBe(404);
    expect((await skip(a, id, "2026-11-20")).statusCode).toBe(404);
  });

  // "Skipped · Undo" in Coming up, where a date not made yet has no id of its own. Break: the answer without the ids Undo
  // needs, other ids on a resend, or a date that stays called off, or is there twice, after Undo.
  it("gives what Undo needs, also for a date that wasn't made yet", async () => {
    const a = await signedUp("America/New_York");
    const id = await gym(a, [await friend(a, "June")], { every: "month", monthDay: 20, startsOn: "2026-12-14" });
    const onJan20 = async () => {
      const { months } = (await call(a, "GET", "/v1/coming-up")).json<{ months: { days: { date: string; items: { type: string }[] }[] }[] }>();
      return months.flatMap((month) => month.days).flatMap((day) => (day.date === "2027-01-20" ? day.items.map((item) => item.type) : []));
    };
    await skip(a, id, "2026-12-20");
    expect(await onJan20()).toEqual(["repeat"]);
    const actionId = randomUUID();
    const skipped = await skip(a, id, "2027-01-20", actionId);
    const { bubbleId, changeId } = skipped.json<{ bubbleId: string; changeId: string }>();
    expect((await skip(a, id, "2027-01-20", actionId)).json()).toMatchObject({ bubbleId, changeId });
    expect(await onJan20()).toEqual([]);
    const undone = await call(a, "POST", `/v1/bubbles/${bubbleId}/undo`, { changeId });
    expect([undone.statusCode, undone.json()]).toMatchObject([200, { state: "open", day: "2027-01-20" }]);
    expect(await onJan20()).toEqual(["promise"]);
  });

  // rules/promises.ts: from its day on, calling it off breaks it, so the app has to say so first. Break: today's
  // promise skipped for free, or broken without a word.
  it("leaves a date from its day on, as calling off does", async () => {
    const a = await signedUp("America/New_York");
    const id = await gym(a, [await friend(a, "June")], weekly(2, 3));
    await skip(a, id, "2026-12-16");
    expect((await skip(a, id, "2026-12-16")).json()).toEqual({ error: "not_open" });
    await morningOf("2026-12-15");
    const today = await skip(a, id, "2026-12-15");
    expect([today.statusCode, today.json()]).toEqual([409, { error: "would_break" }]);
    expect(await days(a)).toEqual(["2026-12-15"]);
    // Broken on its day isn't a skip, so the free one after it is still the first.
    const broken = await callOff(a, await idOn(a, "2026-12-15"), { countsAsBroken: true });
    expect(broken.json()).toMatchObject({ bubble: { state: "missed" }, askToEnd: false });
    expect((await skip(a, id, "2026-12-15")).json()).toEqual({ error: "not_open" });
  });

  // Break: only the date before the one you skip looked at.
  it("asks when you skip the later date first", async () => {
    const a = await signedUp("America/New_York");
    const id = await gym(a, [await friend(a, "June")]);
    expect((await skip(a, id, "2026-12-22")).json()).toMatchObject({ askToEnd: false });
    expect((await skip(a, id, "2026-12-15")).json()).toMatchObject({ askToEnd: true });
  });

  // Tuesday the 15th skipped, and on Friday it becomes Tuesdays and Thursdays. The 17th had gone by, so it never was
  // one. Break: the 17th counted as still on between the two, so the second skip doesn't ask.
  it("doesn't count a day that had gone by when the repeat changed", async () => {
    const a = await signedUp("America/New_York");
    const id = await gym(a, [await friend(a, "June")]);
    await skip(a, id, "2026-12-15");
    await morningOf("2026-12-18");
    expect((await call(a, "PATCH", `/v1/regulars/${id}`, { repeat: weekly(2, 4) })).statusCode).toBe(200);
    expect((await skip(a, id, "2026-12-22")).json()).toMatchObject({ askToEnd: true });
    // Thursday the 24th is still on.
    expect((await skip(a, id, "2026-12-29")).json()).toMatchObject({ askToEnd: false });
  });

  // Break: one friend's part off counted as a skipped Tuesday, a one-time promise asking to stop repeating, or a date
  // you deleted keeping two skips apart.
  it("counts only whole dates of the same repeat", async () => {
    const a = await signedUp("America/New_York");
    const [june, noah] = [await friend(a, "June"), await friend(a, "Noah")];
    const id = await gym(a, [june, noah], weekly(2, 3, 4, 5));
    await skip(a, id, "2026-12-15");
    const wednesday = await idOn(a, "2026-12-16");
    expect((await callOff(a, wednesday, { friendIds: [june] })).json()).toMatchObject({ bubble: { state: "open" }, askToEnd: false });
    expect((await callOff(a, wednesday, { friendIds: [noah] })).json()).toMatchObject({ askToEnd: true });
    expect((await call(a, "DELETE", `/v1/bubbles/${await idOn(a, "2026-12-17")}`)).statusCode).toBe(204);
    expect((await skip(a, id, "2026-12-17")).statusCode).toBe(404);
    expect((await skip(a, id, "2026-12-18")).json()).toMatchObject({ askToEnd: true });
    const once = { id: randomUUID(), text: "Lunch", countsAs: "meet_up", day: "2026-12-18", friendIds: [june] };
    expect((await call(a, "POST", "/v1/bubbles", once)).statusCode).toBe(201);
    expect((await callOff(a, once.id)).json()).not.toHaveProperty("askToEnd");
  });

  // Two accounts. Break: B calling off A's promise, or a day at the end of 9999 keeping the server counting days for ever.
  // A reminder's date is marked done instead, and a stopped one has no more dates to skip.
  it("refuses what isn't yours, a reminder's repeat and a stopped one", async () => {
    const [a, b] = [await signedUp("America/New_York"), await signedUp("America/New_York")];
    const id = await gym(a, [await friend(a, "June")]);
    expect((await skip(b, id, "2026-12-15")).statusCode).toBe(404);
    expect((await skip(b, "nonsense", "2026-12-15")).statusCode).toBe(404);
    expect((await skip(a, id, "Tuesday")).statusCode).toBe(400);
    expect((await skip(a, id, "9999-12-31")).statusCode).toBe(400);
    expect(await days(a)).toEqual(["2026-12-15"]);
    const sent = { actionId: randomUUID(), makes: "reminder", friendIds: [], text: "Vitamins", repeat: weekly(2) };
    const vitamins = (await call(a, "POST", "/v1/regulars", sent)).json<{ regular: { id: string } }>().regular.id;
    expect((await skip(a, vitamins, "2026-12-15")).statusCode).toBe(404);
    expect((await call(a, "POST", `/v1/regulars/${id}/end`)).statusCode).toBe(200);
    expect((await skip(a, id, "2026-12-15")).statusCode).toBe(404);
    expect((await skip(a, id, "2026-12-22")).statusCode).toBe(404);
  });
});
