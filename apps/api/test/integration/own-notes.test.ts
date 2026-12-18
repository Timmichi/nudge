import { randomBytes, randomUUID } from "node:crypto";
import pg from "pg";
import { afterAll, beforeAll, beforeEach, describe, expect, it } from "vitest";
import type { Apns, Note } from "../../src/modules/reminders/apns.js";
import { sendOwnNotes } from "../../src/modules/reminders/own-notes.js";
import { testAccounts, type TestAccounts } from "../support/accounts.js";
import { promiseHelpers, type Signed } from "../support/promises.js";

// Nudge's own notifications from the each-minute job (specs/012-reminders, spec 9; tasks S7), on the real database
// with a fake APNs and a fake clock. Mon Dec 14 2026 in New York: 8 PM is 01:00 UTC on the 15th, 6 PM is 23:00 UTC.
const pool = new pg.Pool({ connectionString: process.env.DATABASE_URL, max: 4 });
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

// Apple, faked: what each phone was sent.
let pushed: { token: string; note: Note }[] = [];
const fake: Apns = {
  async send(device, note) {
    await new Promise((resolve) => setTimeout(resolve, 20));
    pushed.push({ token: device.token, note });
    return { status: "sent" };
  },
  close() {},
};
beforeEach(() => {
  pushed = [];
});

const at = (iso: string) => new Date(iso);
// Someone in New York, signed up (an open) at 10 AM, with a phone: what their phone was sent.
const person = async (): Promise<{ who: Signed; got: () => Note[] }> => {
  const who = await signedUp("America/New_York");
  const token = randomBytes(32).toString("hex");
  await call(who, "POST", "/v1/devices", { token, environment: "sandbox" });
  return { who, got: () => pushed.filter((p) => p.token === token).map((p) => p.note) };
};
const settings = (who: Signed, notifications: object) => call(who, "PATCH", "/v1/me", { notifications });

describe("the evening review", () => {
  // Spec 9: the evening before, at 8 PM, one lists tomorrow's promises; tasks: once. Break: sent every minute of the
  // hour, or before its time.
  it("lists tomorrow's promises at 8 PM, once", async () => {
    const { who, got } = await person();
    const noah = await friend(who, "Noah");
    await make(who, { text: "Dinner", friendIds: [noah], day: "2026-12-15", time: "19:00" });
    await make(who, { text: "Gym", friendIds: [], day: "2026-12-15", time: "07:00" });
    await sendOwnNotes(pool, fake, at("2026-12-15T00:59:20Z"));
    await sendOwnNotes(pool, fake, at("2026-12-15T01:00:20Z"));
    await sendOwnNotes(pool, fake, at("2026-12-15T01:01:20Z"));
    expect(got()).toEqual([
      { title: "Tomorrow: Gym and 1 more", body: "Moving or calling one off tonight won't count against you.", open: "tomorrow" },
    ]);
  });

  // Tasks S7: none with nothing tomorrow; spec 10: its own switch and time. Break: an empty "Tomorrow:", the switch or
  // the time from Settings ignored.
  it("follows Settings, and says nothing with nothing tomorrow", async () => {
    const empty = await person();
    const late = await person();
    const off = await person();
    for (const { who } of [late, off]) await make(who, { text: "Gym", friendIds: [], day: "2026-12-15" });
    await settings(late.who, { reviewAt: "21:30" });
    await settings(off.who, { reviewOn: false });
    await sendOwnNotes(pool, fake, at("2026-12-15T01:00:20Z"));
    expect([empty.got(), late.got(), off.got()]).toEqual([[], [], []]);
    await sendOwnNotes(pool, fake, at("2026-12-15T02:30:20Z"));
    expect(late.got().map((n) => n.title)).toEqual(["Tomorrow: Gym"]);
  });

  // Acceptance: two runs at the same moment send one. Break: the day marked after sending, not before.
  it("sends once when two runs go at once", async () => {
    const { who, got } = await person();
    await make(who, { text: "Gym", friendIds: [], day: "2026-12-15" });
    await Promise.all([sendOwnNotes(pool, fake, at("2026-12-15T01:00:20Z")), sendOwnNotes(pool, fake, at("2026-12-15T01:00:20Z"))]);
    expect(got()).toHaveLength(1);
  });
});

describe("a review after midnight", () => {
  // From /code-review: set for 2:30 AM, its hour runs past 3 AM, when the Nudge day changes. It's Monday's review
  // (Tuesday's promises) at 2:30 and still Monday's at 3:10. Break: the day taken from now, so 3:00 sends a second one
  // for Wednesday.
  it("goes once across 3 AM", async () => {
    const { who, got } = await person();
    await settings(who, { reviewAt: "02:30" });
    await make(who, { text: "Gym", friendIds: [], day: "2026-12-15" });
    await make(who, { text: "Swim", friendIds: [], day: "2026-12-16" });
    await sendOwnNotes(pool, fake, at("2026-12-15T07:30:20Z"));
    await sendOwnNotes(pool, fake, at("2026-12-15T08:10:20Z"));
    expect(got().map((n) => n.title)).toEqual(["Tomorrow: Gym"]);
  });
});

describe("still open at 6 PM", () => {
  // Spec 9: at 6 PM, one if something on Today is still open; acceptance: only then. Basketball with Sam today. Break:
  // sent with nothing open, or what's open not named.
  it("comes only with something open", async () => {
    const open = await person();
    const sam = await friend(open.who, "Sam");
    await make(open.who, { text: "Basketball", friendIds: [sam], day: "2026-12-14" });
    const kept = await person();
    const gym = (await make(kept.who, { text: "Gym", friendIds: [], day: "2026-12-14" })).json<{ id: string }>();
    await call(kept.who, "POST", `/v1/bubbles/${gym.id}/done`, { actionId: randomUUID() });
    await sendOwnNotes(pool, fake, at("2026-12-14T23:00:20Z"));
    expect([open.got(), kept.got()]).toEqual([
      [{ title: "Basketball with Sam is still open", body: "Answer by 3 AM", open: "today" }],
      [],
    ]);
  });
});

describe("going quiet", () => {
  // Spec 9 and acceptance: after 3 days without opening Nudge, the review and the 6 PM one go quiet, and both come back
  // on the next open. Opened Monday 10 AM; Thursday 8 PM is over 72 hours on. Break: the quiet rule missing, or kept
  // after an open (PUT /v1/me on launch).
  it("stops after 3 days without an open, and comes back on the next", async () => {
    const { who, got } = await person();
    await make(who, { text: "Gym", friendIds: [], day: "2026-12-18" });
    await sendOwnNotes(pool, fake, at("2026-12-18T01:00:20Z"));
    expect(got()).toEqual([]);
    accounts.clock.now = new Date("2026-12-17T20:00:00Z");
    await call(who, "PUT", "/v1/me", { timeZone: "America/New_York" });
    accounts.clock.now = new Date("2026-12-14T15:00:00Z");
    await sendOwnNotes(pool, fake, at("2026-12-18T01:00:20Z"));
    expect(got().map((n) => n.title)).toEqual(["Tomorrow: Gym"]);
  });
});

describe("the check-in warning", () => {
  // Spec 9: about an hour before a check-in closes, "Check-in closes at 10 PM" with what's left; tasks: once; spec 10:
  // its own switch. Monday's Basketball with Sam, the check-in first shown Thursday 10 AM, closes 10 PM (12 hours).
  // Unlike the other two it doesn't go quiet: the app last opened Monday, over 3 days before. Break: sent twice, before
  // the hour, with the switch off, or kept quiet with the other two.
  it("comes an hour before the check-in closes, once", async () => {
    const on = await person();
    const off = await person();
    for (const { who } of [on, off]) {
      const sam = await friend(who, "Sam");
      await make(who, { text: "Basketball", friendIds: [sam], day: "2026-12-14" });
    }
    await settings(off.who, { checkInWarningOn: false });
    accounts.clock.now = new Date("2026-12-17T15:00:00Z");
    for (const { who } of [on, off]) await call(who, "GET", "/v1/check-in");
    accounts.clock.now = new Date("2026-12-14T15:00:00Z");
    await sendOwnNotes(pool, fake, at("2026-12-18T01:59:20Z"));
    expect(on.got()).toEqual([]);
    await sendOwnNotes(pool, fake, at("2026-12-18T02:00:20Z"));
    await sendOwnNotes(pool, fake, at("2026-12-18T02:10:20Z"));
    expect([on.got(), off.got()]).toEqual([
      [{ title: "Check-in closes at 10 PM", body: "Basketball with Sam from Monday", open: "check_in" }],
      [],
    ]);
  });
});

describe("the check-in warning after an error", () => {
  // From /code-review: an error while warning one person (here the first send throws) leaves the others for the next
  // minute's run. Break: every closing check-in marked warned at once, before any is sent, so the others never come.
  it("still warns the others", async () => {
    const people = [await person(), await person()];
    for (const { who } of people) await make(who, { text: "Basketball", friendIds: [], day: "2026-12-14" });
    accounts.clock.now = new Date("2026-12-17T15:00:00Z");
    for (const { who } of people) await call(who, "GET", "/v1/check-in");
    accounts.clock.now = new Date("2026-12-14T15:00:00Z");
    let thrown = false;
    const once: Apns = {
      ...fake,
      send: async (...args) => {
        if (!thrown) {
          thrown = true;
          throw new Error("the database went away");
        }
        return fake.send(...args);
      },
    };
    await expect(sendOwnNotes(pool, once, at("2026-12-18T02:00:20Z"))).rejects.toThrow("the database went away");
    await sendOwnNotes(pool, fake, at("2026-12-18T02:01:20Z"));
    expect(people.flatMap((p) => p.got()).map((n) => n.title)).toEqual(["Check-in closes at 10 PM"]);
  });
});
