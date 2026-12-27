import { randomUUID } from "node:crypto";
import pg from "pg";
import { afterAll, beforeAll, beforeEach, describe, expect, it } from "vitest";
import { topUpDates } from "../../src/modules/regulars/dates.js";
import { testAccounts, type TestAccounts } from "../support/accounts.js";
import { promiseHelpers, type Signed } from "../support/promises.js";

// A repeating promise for a part of the day (specs/016-repeats, 7 and 11; specs/012-reminders, "Smaller rules"), on the
// real database. Expected answers from the spec, from Mon Dec 14 2026 at 10 AM in New York.
const pool = new pg.Pool({ connectionString: process.env.DATABASE_URL, max: 4 });
let accounts: TestAccounts;
const { call, signedUp, friend, make } = promiseHelpers(() => accounts);

beforeAll(async () => {
  accounts = await testAccounts(pool);
});
beforeEach(() => {
  accounts.clock.now = new Date("2026-12-14T15:00:00Z");
});
afterAll(async () => {
  await accounts.app.close();
  await pool.end();
});

const weekly = (...weekdays: number[]) => ({ every: "week", weekdays, startsOn: "2026-12-14" });
const save = async (who: Signed, body: object = {}) =>
  call(who, "POST", "/v1/regulars", {
    actionId: randomUUID(),
    makes: "promise",
    friendIds: [await friend(who, `Priya ${randomUUID().slice(0, 4)}`)],
    text: "Gym",
    countsAs: "meet_up",
    repeat: weekly(2, 4),
    partOfDay: "evening",
    ...body,
  });
// Gym every Tue and Thu evening unless it says otherwise; gives the repeat's id.
const gym = async (who: Signed, body: object = {}): Promise<string> => {
  const made = await save(who, body);
  expect(made.statusCode).toBe(201);
  return made.json<{ regular: { id: string } }>().regular.id;
};
const change = (who: Signed, id: string, body: object) => call(who, "PATCH", `/v1/regulars/${id}`, body);
interface Shown {
  id: string;
  day: string;
  time: string | null;
  partOfDay: string | null;
  reminder: { id: string; on: boolean; pings: { day: string; time: string }[] } | null;
}
const shown = async (who: Signed) =>
  (await call(who, "GET", "/v1/today")).json<{ days: { bubbles: Shown[] }[] }>().days.flatMap((day) => day.bubbles);
// Each date: "15 evening, on: 15 17:00".
const dates = async (who: Signed) =>
  (await shown(who)).map(
    ({ day, time, partOfDay, reminder }) =>
      `${day.slice(8)} ${time ?? partOfDay ?? "any time"}, ${reminder?.on ? "on" : "off"}:${(reminder?.pings ?? []).map((p) => ` ${p.day.slice(8)} ${p.time}`).join("")}`,
  );
const after = async (who: Signed, id: string, body: object) => {
  const answer = await change(who, id, body);
  expect(answer.statusCode).toBe(200);
  return { rule: answer.json<{ regular: { time: string | null; partOfDay: string | null; remind: object } }>().regular, dates: await dates(who) };
};

describe("a repeating promise for a part of the day", () => {
  // Break: the part on the rule and not on its dates, or a date the job makes later without it.
  it("gives every date the evening and its reminder, later ones too", async () => {
    const a = await signedUp("America/New_York");
    const made = (await save(a)).json<{ regular: object }>();
    expect(made.regular).toMatchObject({ time: null, partOfDay: "evening", remind: { on: true, pings: null } });
    expect(await dates(a)).toEqual(["15 evening, on: 15 17:00", "17 evening, on: 17 17:00"]);
    const now = new Date("2026-12-16T15:00:00Z");
    await topUpDates(pool, now, { pretendDays: false, onError: () => undefined });
    accounts.clock.now = now;
    expect((await dates(a)).at(-1)).toBe("22 evening, on: 22 17:00");
  });

  // Break: both saved, or a part on a reminder's repeat.
  it("refuses both, and a part on a repeating reminder", async () => {
    const a = await signedUp("America/New_York");
    const both = { time: "19:00", partOfDay: "evening" };
    expect((await save(a, both)).json()).toEqual({ error: "bad_request" });
    expect((await change(a, await gym(a), both)).json()).toEqual({ error: "bad_request" });
    const vitamins = { actionId: randomUUID(), makes: "reminder", friendIds: [], text: "Take vitamins", repeat: weekly(2) };
    expect((await call(a, "POST", "/v1/regulars", { ...vitamins, partOfDay: "evening" })).statusCode).toBe(400);
    const reminder = (await call(a, "POST", "/v1/regulars", vitamins)).json<{ regular: { id: string } }>().regular.id;
    expect((await change(a, reminder, { partOfDay: "evening" })).statusCode).toBe(400);
  });

  // "A new time or part of the day reaches every date already made, one with its own included." Break: Tuesday, set to
  // 8 PM by itself, stuck there, or keeping both.
  it("changes every open date, one changed by itself too", async () => {
    const a = await signedUp("America/New_York");
    const id = await gym(a);
    const tuesday = (await shown(a))[0]?.id ?? "";
    expect((await call(a, "PATCH", `/v1/bubbles/${tuesday}`, { time: "20:00" })).statusCode).toBe(200);
    expect(await dates(a)).toEqual(["15 20:00, on: 15 19:00", "17 evening, on: 17 17:00"]);
    const morning = await after(a, id, { partOfDay: "morning" });
    expect(morning.rule).toMatchObject({ time: null, partOfDay: "morning" });
    expect(morning.dates).toEqual(["15 morning, on: 15 09:00", "17 morning, on: 17 09:00"]);
    expect((await call(a, "PATCH", `/v1/bubbles/${tuesday}`, { partOfDay: "evening" })).statusCode).toBe(200);
    const at6 = await after(a, id, { time: "18:00" });
    expect(at6.rule).toMatchObject({ time: "18:00", partOfDay: null });
    expect(at6.dates).toEqual(["15 18:00, on: 15 17:00", "17 18:00, on: 17 17:00"]);
    expect((await after(a, id, { partOfDay: "afternoon" })).dates).toEqual(["15 afternoon, on: 15 13:00", "17 afternoon, on: 17 13:00"]);
    const none = await after(a, id, { remove: ["partOfDay"] });
    expect(none.rule).toMatchObject({ time: null, partOfDay: null, remind: { on: false } });
    expect(none.dates).toEqual(["15 any time, off: 15 09:00", "17 any time, off: 17 09:00"]);
  });

  // An app from before parts. Break: the rule or its dates losing the evening when it changes the words or says no time.
  it("keeps the evening when an older app changes something else", async () => {
    const a = await signedUp("America/New_York");
    const id = await gym(a);
    const evenings = ["15 evening, on: 15 17:00", "17 evening, on: 17 17:00"];
    for (const body of [{ text: "Swim" }, { remove: ["time"] }]) {
      const { rule, dates: all } = await after(a, id, body);
      expect(rule).toMatchObject({ time: null, partOfDay: "evening" });
      expect(all).toEqual(evenings);
    }
  });

  // "A reminder you changed by hand is never changed by code", on one date and on the rule. Break: 6 PM put back to the
  // new part's time.
  it("leaves reminders changed by hand", async () => {
    const [a, b] = [await signedUp("America/New_York"), await signedUp("America/New_York")];
    const id = await gym(a);
    const tuesday = (await shown(a))[0]?.reminder?.id ?? "";
    expect((await call(a, "PATCH", `/v1/reminders/${tuesday}`, { pings: [{ day: "2026-12-15", time: "18:00" }] })).statusCode).toBe(200);
    expect((await after(a, id, { partOfDay: "morning" })).dates).toEqual(["15 morning, on: 15 18:00", "17 morning, on: 17 09:00"]);
    const own = await gym(b, { remind: { on: true, pings: [{ daysBefore: 0, time: "16:00" }] } });
    const kept = await after(b, own, { partOfDay: "morning" });
    expect(kept.dates).toEqual(["15 morning, on: 15 16:00", "17 morning, on: 17 16:00"]);
    // Turned off for the whole repeat, a new part leaves it off.
    await after(b, own, { remind: { on: false } });
    expect((await after(b, own, { partOfDay: "evening" })).rule).toMatchObject({ remind: { on: false } });
  });

  // Set to 6 PM and back to its usual 5 PM, for every date or on Tuesday alone, it's the usual one again (Tim,
  // 2026-12-27). Break: 5 PM kept on a Morning, or Tuesday's own 6 PM moved with the rest.
  it("moves a reminder put back to its usual time", async () => {
    const [a, b, c] = [await signedUp("America/New_York"), await signedUp("America/New_York"), await signedUp("America/New_York")];
    const everyDate = (time: string) => ({ remind: { on: true, pings: [{ daysBefore: 0, time }] } });
    const tuesdayAt = async (who: Signed, time: string) => {
      const reminder = (await shown(who))[0]?.reminder?.id ?? "";
      expect((await call(who, "PATCH", `/v1/reminders/${reminder}`, { pings: [{ day: "2026-12-15", time }] })).statusCode).toBe(200);
    };
    const id = await gym(a);
    await after(a, id, everyDate("18:00"));
    expect((await after(a, id, everyDate("17:00"))).dates).toEqual(["15 evening, on: 15 17:00", "17 evening, on: 17 17:00"]);
    await tuesdayAt(a, "18:00");
    expect((await after(a, id, { partOfDay: "morning" })).dates).toEqual(["15 morning, on: 15 18:00", "17 morning, on: 17 09:00"]);
    const none = await after(a, id, { remove: ["partOfDay"] });
    expect(none.rule).toMatchObject({ remind: { on: false } });
    expect(none.dates.at(-1)).toBe("17 any time, off: 17 09:00");

    const one = await gym(b);
    await tuesdayAt(b, "18:00");
    await tuesdayAt(b, "17:00");
    expect((await after(b, one, { partOfDay: "morning" })).dates).toEqual(["15 morning, on: 15 09:00", "17 morning, on: 17 09:00"]);

    // At a time: an hour before 7 PM is its usual one, 7 PM itself is yours.
    const timed = await gym(c, { time: "19:00", partOfDay: undefined, ...everyDate("18:00") });
    expect((await after(c, timed, { partOfDay: "morning" })).dates).toEqual(["15 morning, on: 15 09:00", "17 morning, on: 17 09:00"]);
    await after(c, timed, { time: "19:00", ...everyDate("19:00") });
    expect((await after(c, timed, { partOfDay: "morning" })).rule).toMatchObject({ remind: { on: true, pings: [{ daysBefore: 0, time: "19:00" }] } });
  });

  // A repeat made from a saved promise holds that promise's usual reminder as its own (RepeatTray). Break: Tuesday, moved
  // to 8 PM and back to Evening for every date, still reminding at 7 PM; or Evening bringing no reminder to a promise
  // that had no time and so was off.
  it("counts the usual reminder a repeat was made with as the usual one", async () => {
    const [a, b] = [await signedUp("America/New_York"), await signedUp("America/New_York")];
    const usual = (on: boolean, time: string) => ({ remind: { on, pings: [{ daysBefore: 0, time }] } });
    const id = await gym(a, usual(true, "17:00"));
    const tuesday = (await shown(a))[0]?.id ?? "";
    expect((await call(a, "PATCH", `/v1/bubbles/${tuesday}`, { time: "20:00" })).statusCode).toBe(200);
    expect((await after(a, id, { partOfDay: "evening" })).dates).toEqual(["15 evening, on: 15 17:00", "17 evening, on: 17 17:00"]);

    const untimed = await gym(b, { partOfDay: undefined, ...usual(false, "09:00") });
    expect((await after(b, untimed, { partOfDay: "evening" })).dates).toEqual(["15 evening, on: 15 17:00", "17 evening, on: 17 17:00"]);
  });

  // Break: Repeats added to an evening promise giving the first date back its old time, or later dates none.
  it("starts from a promise already made", async () => {
    const a = await signedUp("America/New_York");
    const sam = await friend(a, "Sam");
    const made = (await make(a, { day: "2026-12-15", time: "19:00", friendIds: [sam] })).json<Shown>();
    await gym(a, { fromBubbleId: made.id, friendIds: [sam] });
    expect((await shown(a))[0]?.id).toBe(made.id);
    expect(await dates(a)).toEqual(["15 evening, on: 15 17:00", "17 evening, on: 17 17:00"]);
  });
});
