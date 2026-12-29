import { randomUUID } from "node:crypto";
import pg from "pg";
import { afterAll, beforeAll, describe, expect, it } from "vitest";
import { testAccounts, type TestAccounts } from "../support/accounts.js";
import { promiseHelpers } from "../support/promises.js";

// madeAt on what you make and change: made with no connection and sent later (specs/020-offline "Saving": "A promise that
// arrives after its day saves as late. A ping whose time has passed is left out, and the reminder saves"). The expected
// answer is what the same tap leaves when it gets here at once.
const pool = new pg.Pool({ connectionString: process.env.DATABASE_URL, max: 2 });
let accounts: TestAccounts;
const { call, signedUp, friend, make } = promiseHelpers(() => accounts);

beforeAll(async () => {
  accounts = await testAccounts(pool);
});
afterAll(async () => {
  accounts.clock.now = null;
  await accounts.app.close();
  await pool.end();
});

// Los Angeles (UTC-8). 1 AM on Wednesday is still Tuesday, December 29.
const la = (local: string) => new Date(new Date(`${local}Z`).getTime() + 8 * 3600_000);
const TAPPED = la("2026-12-30T01:00:00");
const WEDNESDAY = la("2026-12-30T12:00:00");
const TUESDAY = "2026-12-29";
const PASSED = { day: "2026-12-30", time: "09:00" };
const TO_COME = { day: "2026-12-31", time: "09:00" };

// On Monday: a promise for Thursday, one called off, a nudge for Tuesday only, and a reminder for Thursday.
async function monday() {
  accounts.clock.now = la("2026-12-28T12:00:00");
  const who = await signedUp("America/Los_Angeles");
  const mom = await friend(who, "Mom");
  const post = async (path: string, body: object) => (await call(who, "POST", path, body)).json<{ id: string }>().id;
  const promise = (await make(who, { friendIds: [mom], day: "2026-12-31", text: "Call Mom", countsAs: "call" })).json<{ id: string }>().id;
  const off = (await make(who, { friendIds: [mom], day: "2026-12-31", text: "Dinner", countsAs: "meet_up" })).json<{ id: string }>().id;
  await call(who, "POST", `/v1/bubbles/${off}/call-off`, { actionId: randomUUID() });
  const reminder = await post("/v1/reminders", { actionId: randomUUID(), what: "Buy stamps", happensOn: "2026-12-31" });
  const made = await pool.query<{ id: string }>(
    `insert into bubbles (kind, nudge_type, text, counts_as, day) values ('nudge', 'just_in_time', 'Ask about the trip', 'text', $1) returning id`,
    [TUESDAY],
  );
  const nudge = made.rows[0]?.id ?? "";
  await pool.query("insert into bubble_members (bubble_id, user_id, friend_id, state) values ($1, $2, $3, 'open')", [nudge, who.id, mom]);
  const rows = async (sql: string) => (await pool.query<object>(sql, [who.id])).rows;
  return {
    mom,
    promise,
    off,
    nudge,
    reminder,
    send: (method: "POST" | "PATCH", path: string, body: object, madeAt?: Date) =>
      call(who, method, path, { ...body, ...(madeAt === undefined ? {} : { madeAt: madeAt.toISOString() }) }),
    today: () => call(who, "GET", "/v1/today"),
    remindMe: async (promiseId: string) => {
      const row = await pool.query<{ id: string; on: boolean; pings: string[] }>(
        `select r.id, r.switched_off_at is null as on,
                coalesce((select json_agg(p.day || ' ' || to_char(p.time, 'HH24:MI') order by p.day) from reminder_pings p where p.reminder_id = r.id), '[]') as pings
         from reminders r where r.promise_id = $1`,
        [promiseId],
      );
      if (row.rows[0] === undefined) throw new Error("the promise has no reminder");
      return row.rows[0];
    },
    promises: () =>
      rows(`select b.kind, b.text, b.day::text, b.first_day::text, b.time::text, p.state, p.promised_on::text
            from bubble_members p join bubbles b on b.id = p.bubble_id where p.user_id = $1 order by b.text, b.day, p.state`),
    reminders: () =>
      rows(`select r.what, r.day::text, r.happens_on::text, r.switched_off_at is null as on,
              coalesce((select json_agg(p.day || ' ' || to_char(p.time, 'HH24:MI') order by p.day) from reminder_pings p where p.reminder_id = r.id), '[]') as pings
            from reminders r where r.user_id = $1 and r.promise_id is null order by r.what`),
  };
}
type Someone = Awaited<ReturnType<typeof monday>>;
type Tap = (s: Someone, madeAt?: Date) => ReturnType<Someone["send"]>;

const newPromise = (s: Someone, day: string, more: object = {}) => ({ id: randomUUID(), text: "Coffee", countsAs: "meet_up", day, friendIds: [s.mom], ...more });
const newReminder = (more: object) => ({ actionId: randomUUID(), what: "Water the plants", ...more });

// Everything that can land on Tuesday, tapped on Tuesday.
const FOR_TUESDAY: [string, Tap][] = [
  ["a new promise", (s, at) => s.send("POST", "/v1/bubbles", newPromise(s, TUESDAY), at)],
  ["a promise moved to that day", (s, at) => s.send("PATCH", `/v1/bubbles/${s.promise}`, { actionId: randomUUID(), day: TUESDAY }, at)],
  ["a nudge promised for that day", (s, at) => s.send("POST", `/v1/bubbles/${s.nudge}/promise`, { actionId: randomUUID(), day: TUESDAY }, at)],
  ["a nudge promised for Saturday", (s, at) => s.send("POST", `/v1/bubbles/${s.nudge}/promise`, { actionId: randomUUID(), day: "2027-01-02" }, at)],
  ["Pick a new day", (s, at) => s.send("POST", `/v1/bubbles/${s.off}/new-day`, { id: randomUUID(), day: TUESDAY }, at)],
  ["a new reminder", (s, at) => s.send("POST", "/v1/reminders", newReminder({ happensOn: TUESDAY }), at)],
  ["a reminder moved to that day", (s, at) => s.send("PATCH", `/v1/reminders/${s.reminder}`, { actionId: randomUUID(), happensOn: TUESDAY }, at)],
  ["New day on a reminder", (s, at) => s.send("POST", `/v1/reminders/${s.reminder}/new-day`, { actionId: randomUUID(), day: TUESDAY }, at)],
];

describe("tapped on Tuesday night and sent on Wednesday", () => {
  // Break: refusing it for a day that has passed, promising it on Wednesday (the Kept your word bonus), or refusing to
  // promise a nudge because it ended at 3 AM.
  it.each(FOR_TUESDAY)("%s leaves what it leaves when it's sent at once", async (_name, tap) => {
    const live = await monday();
    accounts.clock.now = TAPPED;
    expect((await tap(live)).statusCode).toBeLessThan(300);
    const late = await monday();
    accounts.clock.now = WEDNESDAY;
    // Wednesday's Today is read first, which settles Tuesday.
    await late.today();
    expect((await tap(late, TAPPED)).statusCode).toBeLessThan(300);
    // Wednesday's Today again: the nudge as promised is still there.
    await late.today();
    accounts.clock.now = TAPPED;
    // What wasn't tapped ends with Tuesday either way.
    const settled = (rows: object[]) => JSON.parse(JSON.stringify(rows).replaceAll('"expired"', '"open"')) as object[];
    expect(settled(await late.promises())).toEqual(await live.promises());
    expect(await late.reminders()).toEqual(await live.reminders());
  });

  // Break: letting a day that had already passed at the tap in.
  it("a day before the tap is refused", async () => {
    const s = await monday();
    accounts.clock.now = WEDNESDAY;
    expect((await s.send("POST", "/v1/bubbles", newPromise(s, "2026-12-28"), TAPPED)).json()).toEqual({ error: "past_day" });
    expect((await s.send("POST", "/v1/reminders", newReminder({ happensOn: "2026-12-28" }), TAPPED)).statusCode).toBe(400);
  });
});

describe("a ping whose time passed before it was sent", () => {
  // Break: refusing the reminder for it, sending it late, or losing the reminder's day with it.
  it("is left out, and the reminder keeps its day", async () => {
    const s = await monday();
    accounts.clock.now = WEDNESDAY;
    expect((await s.send("POST", "/v1/reminders", newReminder({ pings: [PASSED] }), TAPPED)).statusCode).toBe(201);
    expect((await s.send("PATCH", `/v1/reminders/${s.reminder}`, { actionId: randomUUID(), pings: [PASSED, TO_COME] }, TAPPED)).statusCode).toBe(200);
    expect(await s.reminders()).toMatchObject([
      { what: "Buy stamps", day: "2026-12-31", pings: ["2026-12-31 09:00"] },
      { what: "Water the plants", day: "2026-12-30", pings: [] },
    ]);
  });

  // Break: refusing the promise for it, or its Remind me on with nothing left to ping.
  it("is left out of a promise's, which is off when none is left", async () => {
    const s = await monday();
    accounts.clock.now = WEDNESDAY;
    const remindMe = async (pings: object[]) => {
      const sent = await s.send("POST", "/v1/bubbles", newPromise(s, "2027-01-02", { reminder: { on: true, pings } }), TAPPED);
      return sent.json<{ reminder: { on: boolean; pings: object[] } }>().reminder;
    };
    expect(await remindMe([PASSED, TO_COME])).toMatchObject({ on: true, pings: [TO_COME] });
    expect(await remindMe([PASSED])).toMatchObject({ on: false, pings: [] });
  });

  // Break: taking a ping that had already passed when it was picked.
  it("is refused when it had passed at the tap", async () => {
    const s = await monday();
    accounts.clock.now = WEDNESDAY;
    const gone = [{ day: TUESDAY, time: "09:00" }];
    expect((await s.send("POST", "/v1/reminders", newReminder({ pings: gone }), TAPPED)).json()).toEqual({ error: "past_ping" });
    expect((await s.send("POST", "/v1/bubbles", newPromise(s, "2027-01-02", { reminder: { on: true, pings: gone } }), TAPPED)).statusCode).toBe(400);
  });
});

// A promise's Remind me changed on Tuesday, after its last ping could still come, and sent on Wednesday.
describe("a promise's Remind me with every ping passed since the tap", () => {
  const promiseWith = async (s: Someone, more: object) => {
    const sent = await s.send("POST", "/v1/bubbles", newPromise(s, TUESDAY, more));
    expect(sent.statusCode).toBe(201);
    return sent.json<{ id: string }>().id;
  };

  // Break: the row left on with nothing to ping.
  it("is off when only its times were changed", async () => {
    const s = await monday();
    const id = await promiseWith(s, { day: "2027-01-02", reminder: { on: true, pings: [TO_COME] } });
    accounts.clock.now = WEDNESDAY;
    const row = await s.remindMe(id);
    expect((await s.send("PATCH", `/v1/reminders/${row.id}`, { pings: [PASSED] }, TAPPED)).statusCode).toBe(200);
    expect(await s.remindMe(id)).toMatchObject({ on: false, pings: [] });
  });

  // Break: turning it off for you counted as you switching it off, so the promise's next day never pings.
  it("is on again when the promise moves to a later day", async () => {
    const s = await monday();
    const id = await promiseWith(s, { day: "2027-01-02", partOfDay: "evening" });
    accounts.clock.now = WEDNESDAY;
    await s.send("PATCH", `/v1/reminders/${(await s.remindMe(id)).id}`, { pings: [PASSED] }, TAPPED);
    expect(await s.remindMe(id)).toMatchObject({ on: false });
    expect((await s.send("PATCH", `/v1/bubbles/${id}`, { actionId: randomUUID(), day: "2027-01-05" })).statusCode).toBe(200);
    expect(await s.remindMe(id)).toMatchObject({ on: true, pings: [expect.stringContaining("2027-01-05")] });
  });

  // Break: a new ping an hour after it was sent, about a promise whose day is over.
  it("is off when the promise moved to a day that's over", async () => {
    const s = await monday();
    const id = await promiseWith(s, { day: "2026-12-31", partOfDay: "evening" });
    expect(await s.remindMe(id)).toMatchObject({ on: true });
    accounts.clock.now = la("2026-12-28T12:01:00");
    await s.send("PATCH", `/v1/reminders/${(await s.remindMe(id)).id}`, { on: true });
    accounts.clock.now = WEDNESDAY;
    expect((await s.send("PATCH", `/v1/bubbles/${id}`, { actionId: randomUUID(), day: TUESDAY, remove: ["partOfDay"] }, TAPPED)).statusCode).toBe(200);
    expect(await s.remindMe(id)).toMatchObject({ on: false, pings: [] });
  });

  // Break: the same, for one switched on; or refusing it because no ping is left now.
  it.each([
    ["with no time, its day over", {}, TAPPED, WEDNESDAY],
    ["at 2 PM, tapped at 1:30 and sent at 3", { day: "2026-12-30", time: "14:00", reminder: { on: false } }, la("2026-12-30T13:30:00"), la("2026-12-30T15:00:00")],
  ])("is off when it was switched on for a promise %s", async (_name, more, tapped, sent) => {
    const s = await monday();
    const id = await promiseWith(s, more);
    accounts.clock.now = sent;
    expect((await s.send("PATCH", `/v1/reminders/${(await s.remindMe(id)).id}`, { on: true }, tapped)).statusCode).toBe(200);
    expect(await s.remindMe(id)).toMatchObject({ on: false, pings: [] });
  });
});

describe("more than 6 days later", () => {
  // Break: losing a promise or reminder for a day still to come because the nudge it came from ended long ago, or taking
  // a nudge that had already ended at the tap.
  it.each<[string, Tap]>([
    ["a nudge promised", (s, at) => s.send("POST", `/v1/bubbles/${s.nudge}/promise`, { actionId: randomUUID(), day: "2027-01-10" }, at)],
    ["Remind me instead", (s, at) => s.send("POST", "/v1/reminders", newReminder({ happensOn: "2027-01-10", fromBubbleId: s.nudge }), at)],
  ])("%s saves when the nudge was still there at the tap", async (_name, tap) => {
    const s = await monday();
    accounts.clock.now = la("2027-01-07T12:00:00");
    await s.today();
    expect((await tap(s, WEDNESDAY)).json()).toEqual({ error: "not_open" });
    expect((await tap(s, TAPPED)).statusCode).toBeLessThan(300);
  });

  // Break: refusing a promise or reminder whose day is still to come, or taking one whose day has passed. Tuesday to the
  // next Tuesday is 7 days.
  it("saves when its day hasn't passed, and only then", async () => {
    const s = await monday();
    accounts.clock.now = la("2027-01-05T12:00:00");
    const promise = (day: string) => s.send("POST", "/v1/bubbles", newPromise(s, day), TAPPED);
    const reminder = (more: object) => s.send("POST", "/v1/reminders", newReminder(more), TAPPED);
    expect((await promise("2027-01-05")).statusCode).toBe(201);
    expect((await promise("2027-01-04")).json()).toEqual({ error: "past_day" });
    expect((await reminder({ happensOn: "2027-01-05", pings: [PASSED] })).statusCode).toBe(201);
    expect((await reminder({ happensOn: "2027-01-04" })).statusCode).toBe(400);
    expect((await reminder({ pings: [PASSED] })).statusCode).toBe(400);
    expect((await s.send("PATCH", `/v1/reminders/${s.reminder}`, { actionId: randomUUID(), remove: ["happensOn"], pings: [PASSED] }, TAPPED)).statusCode).toBe(400);
  });
});
