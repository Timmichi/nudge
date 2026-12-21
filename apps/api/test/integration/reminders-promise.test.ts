import { randomUUID } from "node:crypto";
import pg from "pg";
import { afterAll, beforeAll, describe, expect, it } from "vitest";
import { testAccounts, type TestAccounts } from "../support/accounts.js";
import { promiseHelpers, type Signed } from "../support/promises.js";

// A promise's reminder, made with the promise (specs/012-reminders, spec 7 "Every promise reminds you"; tasks S4), on
// the real database. Expected answers from the spec, on Mon Dec 14 2026 at 10 AM in New York.
const pool = new pg.Pool({ connectionString: process.env.DATABASE_URL, max: 2 });
let accounts: TestAccounts;
const { call, signedUp, friend, make } = promiseHelpers(() => accounts);

beforeAll(async () => {
  accounts = await testAccounts(pool);
  accounts.clock.now = new Date("2026-12-14T15:00:00Z");
});
afterAll(async () => {
  await accounts.app.close();
  await pool.end();
});

interface Reminder {
  on: boolean;
  pings: { day: string; time: string; sent: boolean }[];
}
interface Bubble {
  id: string;
  reminder: Reminder | null;
}
interface ComingUp {
  days: { date: string; items: { promise: Bubble }[] }[];
}

// The promise as Coming up reads it back.
async function readBack(who: Signed, id: string): Promise<Bubble | undefined> {
  const comingUp = (await call(who, "GET", "/v1/coming-up")).json<ComingUp>();
  return comingUp.days.flatMap((d) => d.items.map((i) => i.promise)).find((b) => b.id === id);
}

describe("POST /v1/bubbles makes the promise's reminder", () => {
  // Spec 7: "Dinner with Noah, Fri 7 PM" pings Fri 6 PM, and "for all scenarios, it's always switched on" (Q33).
  // Break: the reminder not made with the promise, or not read back with it.
  it("is on by default, an hour before its time", async () => {
    const a = await signedUp("America/New_York");
    const noah = await friend(a, "Noah");
    const dinner = await make(a, { text: "Dinner with Noah", friendIds: [noah], day: "2026-12-18", time: "19:00" });
    expect(dinner.statusCode).toBe(201);
    const pings = [{ day: "2026-12-18", time: "18:00", sent: false }];
    expect(dinner.json<Bubble>().reminder).toMatchObject({ on: true, pings });
    expect((await readBack(a, dinner.json<Bubble>().id))?.reminder).toMatchObject({ on: true, pings });
  });

  // Tim, 2026-12-21: a promise with no time starts with Remind me off, keeping 9 AM on its day for when it's switched
  // on; sent on with no pings, it's on at that 9 AM, or an hour from now once 9 AM has passed (10 AM today: 11 AM).
  // Break: a promise with no time pinging at 9 AM unasked, or on true ignored for one.
  it("starts off with no time, and on true turns it on at 9 AM or an hour from now", async () => {
    const a = await signedUp("America/New_York");
    const gym = await make(a, { text: "Gym", friendIds: [], day: "2026-12-18" });
    expect(gym.json<Bubble>().reminder).toMatchObject({ on: false, pings: [{ day: "2026-12-18", time: "09:00" }] });
    const on = await make(a, { text: "Gym", friendIds: [], day: "2026-12-18", reminder: { on: true } });
    expect(on.json<Bubble>().reminder).toMatchObject({ on: true, pings: [{ day: "2026-12-18", time: "09:00" }] });
    const today = await make(a, { text: "Gym", friendIds: [], day: "2026-12-14", reminder: { on: true } });
    expect(today.json<Bubble>().reminder).toMatchObject({ on: true, pings: [{ day: "2026-12-14", time: "11:00" }] });
  });

  // Plan: "POST /bubbles takes reminder (left out = the default, { on: false }, or pings)". The Remind me row switched
  // off keeps its pings (plan.md "Tables"). Break: on false ignored (it pings), or sent pings replaced by the default.
  it("takes the row switched off, or the pings picked", async () => {
    const a = await signedUp("America/New_York");
    const off = await make(a, { friendIds: [], day: "2026-12-18", reminder: { on: false } });
    expect(off.json<Bubble>().reminder).toMatchObject({ on: false, pings: [{ day: "2026-12-18", time: "09:00" }] });
    const picked = [{ day: "2026-12-17", time: "20:00" }, { day: "2026-12-18", time: "08:15" }];
    const two = await make(a, { friendIds: [], day: "2026-12-18", reminder: { pings: picked } });
    expect(two.json<Bubble>().reminder).toMatchObject({ on: true, pings: picked });
  });

  // Spec "Smaller rules": a promise whose time has passed starts with the row off. 9:30 AM today has passed at 10 AM.
  // Acceptance: a ping in the past is refused. Break: a promise saved with a ping that can never come.
  it("starts off once its time has passed, and refuses a past ping", async () => {
    const a = await signedUp("America/New_York");
    const passed = await make(a, { friendIds: [], day: "2026-12-14", time: "09:30" });
    expect(passed.json<Bubble>().reminder).toEqual(expect.objectContaining({ on: false, pings: [] }));
    const refused = await make(a, { friendIds: [], day: "2026-12-18", reminder: { pings: [{ day: "2026-12-14", time: "09:00" }] } });
    expect(refused.json()).toEqual({ error: "bad_request" });
  });

  // From the Claude review on #583: switched off, a picked ping that slipped into the past while the card was open
  // can't cost the promise. Break: the past-ping check applied with the row off (400, the promise lost).
  it("keeps the promise when the row is off and a picked ping has passed", async () => {
    const a = await signedUp("America/New_York");
    const pings = [{ day: "2026-12-14", time: "09:00" }, { day: "2026-12-17", time: "18:00" }];
    const off = await make(a, { friendIds: [], day: "2026-12-18", reminder: { on: false, pings } });
    expect([off.statusCode, off.json<Bubble>().reminder]).toEqual([
      201,
      expect.objectContaining({ on: false, pings: [{ day: "2026-12-17", time: "18:00", sent: false }] }),
    ]);
  });

  // A title can be 40 characters of up to 160 code points (rules/title.ts); a reminder's WHAT holds 140 (plan.md).
  // 30 family emoji are 150 code points. Break: the title copied whole, so the database refuses it and the promise
  // isn't saved (500).
  it("saves a promise whose title is longer than a reminder's", async () => {
    const a = await signedUp("America/New_York");
    const family = "\u{1F468}\u200D\u{1F469}\u200D\u{1F467}";
    const made = await make(a, { text: family.repeat(30), friendIds: [], day: "2026-12-18", time: "19:00" });
    expect(made.statusCode).toBe(201);
    expect(made.json<Bubble>().reminder).toMatchObject({ on: true });
  });

  // Acceptance: "Retrying any call makes nothing twice: one reminder, one set of pings." Break: a resend of the
  // promise adding a second reminder or a second set of pings.
  it("makes one reminder for a resend", async () => {
    const a = await signedUp("America/New_York");
    const id = randomUUID();
    await make(a, { id, friendIds: [], day: "2026-12-18", time: "19:00" });
    const again = await make(a, { id, friendIds: [], day: "2026-12-18", time: "19:00" });
    expect(again.statusCode).toBe(200);
    expect(again.json<Bubble>().reminder?.pings).toHaveLength(1);
    const count = await pool.query("select count(*)::int as n from reminders where promise_id = $1", [id]);
    expect(count.rows).toEqual([{ n: 1 }]);
  });
});

describe("every other way a promise is made gets its reminder", () => {
  // Spec 7: "every promise gets it, however it was made" (Q33). A nudge has no reminder, so Undo of the one-tap
  // promise takes the promise's away (specs/011-one-tap-promise: "the same nudge"). Break: promising a nudge with no
  // reminder, or an Undo that leaves one behind (it would ping for a nudge).
  it("promising a nudge, and its Undo", async () => {
    const a = await signedUp("America/New_York");
    const sam = await friend(a, "Sam");
    const made = await pool.query<{ id: string }>(
      `insert into bubbles (kind, nudge_type, text, details, counts_as, day, written_by)
       values ('nudge', 'just_in_time', 'Dinner with Sam', '', 'meet_up', '2026-12-14', 'nudge') returning id`,
    );
    const id = made.rows[0]?.id ?? "";
    await pool.query("insert into bubble_members (bubble_id, user_id, friend_id, state) values ($1, $2, $3, 'open')", [id, a.id, sam]);
    const promised = await call(a, "POST", `/v1/bubbles/${id}/promise`, { day: "2026-12-18", time: "19:00" });
    const { reminder, changeId } = promised.json<Bubble & { changeId: string }>();
    expect(reminder).toMatchObject({ on: true, pings: [{ day: "2026-12-18", time: "18:00", sent: false }] });
    const undone = await call(a, "POST", `/v1/bubbles/${id}/undo`, { changeId });
    expect(undone.json<Bubble>().reminder).toBeNull();
  });

  // Spec 7, for Pick a new day's promise: with no time, off, keeping 9 AM on its day for when it's switched on (Tim,
  // 2026-12-21). Break: the make-up made with no reminder, or pinging unasked.
  it("Pick a new day", async () => {
    const a = await signedUp("America/New_York");
    const sam = await friend(a, "Sam");
    const tomorrow = (await make(a, { friendIds: [sam], day: "2026-12-15" })).json<Bubble>();
    await call(a, "POST", `/v1/bubbles/${tomorrow.id}/call-off`, { actionId: randomUUID() });
    const madeUp = await call(a, "POST", `/v1/bubbles/${tomorrow.id}/new-day`, { id: randomUUID(), day: "2026-12-18" });
    expect(madeUp.statusCode).toBe(201);
    expect(madeUp.json<Bubble>().reminder).toMatchObject({ on: false, pings: [{ day: "2026-12-18", time: "09:00" }] });
  });

  // Pings ring at real moments, so they read the real clock, never staging's Next day (rules/reminders.ts). Moved 2
  // days ahead, today shows Wed Dec 16 while it's really Mon 10 AM: Wed's 9 AM is still to come. Break: the
  // moved-ahead clock (Wed 10 AM) used, so the 9 AM default reads as passed and becomes "an hour from now", 11 AM.
  it("Pick a new day on staging's moved-ahead days", async () => {
    const staging = await testAccounts(pool, { stagingRoutes: true });
    staging.clock.now = accounts.clock.now;
    try {
      const own = promiseHelpers(() => staging);
      const a = await own.signedUp("America/New_York");
      await pool.query("update users set days_ahead = 2 where id = $1", [a.id]);
      const sam = await own.friend(a, "Sam");
      const thursday = (await own.make(a, { friendIds: [sam], day: "2026-12-17" })).json<Bubble>();
      await own.call(a, "POST", `/v1/bubbles/${thursday.id}/call-off`, { actionId: randomUUID() });
      const madeUp = await own.call(a, "POST", `/v1/bubbles/${thursday.id}/new-day`, { id: randomUUID(), day: "2026-12-16" });
      expect(madeUp.json<Bubble>().reminder).toMatchObject({ on: false, pings: [{ day: "2026-12-16", time: "09:00" }] });
    } finally {
      await staging.app.close();
    }
  });
});

describe("PATCH /v1/reminders/:id switches a promise's Remind me row", () => {
  // Plan: "on for a promise's reminder"; the row switched off keeps the reminder and its pings (plan.md "Tables").
  // A reminder made by hand has no row to switch (the reminders_switched_off_at check). Break: off deleting the pings
  // (back on would have none), or a hand-made reminder accepted and then refused by the database (500).
  it("switches it off and back on, keeping its pings", async () => {
    const a = await signedUp("America/New_York");
    const promise = (await make(a, { friendIds: [], day: "2026-12-18", time: "19:00" })).json<Bubble & { reminder: { id: string } }>();
    const path = `/v1/reminders/${promise.reminder.id}`;
    const pings = [{ day: "2026-12-18", time: "18:00", sent: false }];
    expect((await call(a, "PATCH", path, { on: false })).json()).toMatchObject({ on: false, pings });
    expect((await readBack(a, promise.id))?.reminder).toMatchObject({ on: false, pings });
    expect((await call(a, "PATCH", path, { on: true })).json()).toMatchObject({ on: true, pings });
    // Spec "Smaller rules": with its moment passed, the row starts off; switched on, nothing would ping. 9:30 AM has
    // passed at 10 AM. Break: on true accepted with no ping to come (the row shows on, no notification comes).
    const passed = (await make(a, { friendIds: [], day: "2026-12-14", time: "09:30" })).json<Bubble & { reminder: { id: string } }>();
    expect((await call(a, "PATCH", `/v1/reminders/${passed.reminder.id}`, { on: true })).json()).toEqual({ error: "no_ping" });
    // From the Claude review on #584: every ping already sent (the job marks it), switched off then on. Break: only
    // unsent pings in the past checked.
    const sent = (await make(a, { friendIds: [], day: "2026-12-18", time: "19:00" })).json<Bubble & { reminder: { id: string } }>();
    await pool.query("update reminder_pings set sent_at = now() where reminder_id = $1", [sent.reminder.id]);
    await call(a, "PATCH", `/v1/reminders/${sent.reminder.id}`, { on: false });
    expect((await call(a, "PATCH", `/v1/reminders/${sent.reminder.id}`, { on: true })).json()).toEqual({ error: "no_ping" });
    // Tim, 2026-12-21: turning on a promise with no time suggests 9 AM, or an hour from now once that has passed. "Gym"
    // for today kept 11 AM when made at 10 AM; switched on at 2 PM it pings at 3 PM (from /code-review). Break: no_ping
    // for a row the user never touched, as its kept default has passed.
    const gym = (await make(a, { text: "Gym", friendIds: [], day: "2026-12-14" })).json<Bubble & { reminder: { id: string } }>();
    accounts.clock.now = new Date("2026-12-14T19:00:00Z");
    try {
      expect((await call(a, "PATCH", `/v1/reminders/${gym.reminder.id}`, { on: true })).json()).toMatchObject({
        on: true,
        pings: [{ day: "2026-12-14", time: "15:00", sent: false }],
      });
    } finally {
      accounts.clock.now = new Date("2026-12-14T15:00:00Z");
    }
    const byHand = (await call(a, "POST", "/v1/reminders", { actionId: randomUUID(), what: "Pick up Sam's jersey" })).json<{ id: string }>();
    const refused = await call(a, "PATCH", `/v1/reminders/${byHand.id}`, { on: false });
    expect(refused.statusCode).toBe(400);
  });
});
