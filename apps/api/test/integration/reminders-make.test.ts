import { randomUUID } from "node:crypto";
import pg from "pg";
import { afterAll, beforeAll, describe, expect, it } from "vitest";
import { testAccounts, type TestAccounts } from "../support/accounts.js";
import { promiseHelpers, type Signed } from "../support/promises.js";

// Making and changing reminders (specs/012-reminders, plan.md "Routes"; tasks S3), on the real
// database. Expected answers from the spec, on Mon Dec 14 2026 at 10 AM in New York.
const pool = new pg.Pool({ connectionString: process.env.DATABASE_URL, max: 2 });
let accounts: TestAccounts;
const { call, signedUp, friend } = promiseHelpers(() => accounts);

beforeAll(async () => {
  accounts = await testAccounts(pool);
  accounts.clock.now = new Date("2026-12-14T15:00:00Z");
});
afterAll(async () => {
  await accounts.app.close();
  await pool.end();
});

interface Read {
  id: string;
  friendId: string | null;
  what: string;
  happensOn: string | null;
  day: string | null;
  pings: { day: string; time: string; sent: boolean }[];
}
const make = (who: Signed, body: Record<string, unknown>) =>
  call(who, "POST", "/v1/reminders", { actionId: randomUUID(), what: "Pick up Sam's jersey", ...body });
const made = async (who: Signed, body: Record<string, unknown>): Promise<Read> => (await make(who, body)).json<Read>();

describe("POST /v1/reminders", () => {
  // Spec 1: "Pick up Sam's jersey", Just me, Thu: pings Thu 9 AM, and its day is Thursday. Spec 2: "Send Sam the
  // photos" for Sunday with a Friday ping is on Sunday. Break: the default not applied, or the day taken from the ping
  // when WHEN IT HAPPENS is set.
  it("makes a reminder with its pings and its day", async () => {
    const a = await signedUp("America/New_York");
    const sam = await friend(a, "Sam");
    const jersey = await make(a, { pings: [{ day: "2026-12-17", time: "09:00" }] });
    expect(jersey.statusCode).toBe(201);
    expect(jersey.json()).toMatchObject({ friendId: null, day: "2026-12-17", pings: [{ day: "2026-12-17", time: "09:00", sent: false }] });
    const photos = await made(a, {
      friendId: sam,
      what: "Send Sam the photos",
      happensOn: "2026-12-20",
      pings: [{ day: "2026-12-18", time: "09:00" }],
    });
    expect(photos).toMatchObject({ friendId: sam, happensOn: "2026-12-20", day: "2026-12-20" });
  });

  // F11a: with WHEN IT HAPPENS (Noah leaves Mar 28) and no ping picked, a week before at 9 AM. Break: the route not
  // using the server's default.
  it("uses the default pings when none are sent", async () => {
    const a = await signedUp("America/New_York");
    const noah = await made(a, { what: "Noah leaves for Indonesia", happensOn: "2027-03-28" });
    expect(noah.pings).toEqual([{ day: "2027-03-21", time: "09:00", sent: false }]);
  });

  // Spec 5 and F11a: No day yet has no ping and no day. Acceptance: "one with a day has at least one ping in the
  // future". Break: an empty ping list saved with a day (it would sit in the tray and never ping).
  it("makes No day yet with no pings, and refuses a day with none", async () => {
    const a = await signedUp("America/New_York");
    expect(await made(a, { pings: [] })).toMatchObject({ day: null, pings: [] });
    expect((await make(a, { pings: [], happensOn: "2026-12-20" })).json()).toEqual({ error: "no_ping" });
  });

  // Acceptance: "A reminder can't be made without WHAT"; tasks: "a ping in the past refused". 9 AM today has passed at
  // 10 AM. Break: the check missing, so a reminder that can never ping is saved.
  it("refuses no WHAT, and a ping in the past", async () => {
    const a = await signedUp("America/New_York");
    expect((await make(a, { what: "   " })).statusCode).toBe(400);
    expect((await make(a, { pings: [{ day: "2026-12-14", time: "09:00" }] })).json()).toEqual({ error: "past_ping" });
  });

  // Acceptance: "Retrying any call makes nothing twice: one reminder, one set of pings." Break: the actionId ignored.
  it("makes one reminder for a resend", async () => {
    const a = await signedUp("America/New_York");
    const actionId = randomUUID();
    const first = await make(a, { actionId });
    const again = await make(a, { actionId });
    expect(again.statusCode).toBe(200);
    expect(again.json()).toEqual(first.json());
    const count = await pool.query("select count(*)::int as n from reminders where action_id = $1", [actionId]);
    expect(count.rows).toEqual([{ n: 1 }]);
  });
});

describe("PATCH /v1/reminders/:id", () => {
  // Plan: "pings replaces the ones not yet sent"; the day is worked out again. Break: sent pings deleted (sent twice
  // later), or the day left at the old last ping.
  it("replaces the pings to come, keeps the sent ones, and works out the day", async () => {
    const a = await signedUp("America/New_York");
    const r = await made(a, { pings: [{ day: "2026-12-15", time: "09:00" }, { day: "2026-12-16", time: "09:00" }] });
    await pool.query("update reminder_pings set sent_at = now() where reminder_id = $1 and day = '2026-12-15'", [r.id]);
    const changed = await call(a, "PATCH", `/v1/reminders/${r.id}`, { pings: [{ day: "2026-12-19", time: "18:30" }] });
    expect(changed.json()).toMatchObject({
      day: "2026-12-19",
      pings: [
        { day: "2026-12-15", time: "09:00", sent: true },
        { day: "2026-12-19", time: "18:30", sent: false },
      ],
    });
  });

  // F11a: For can be a friend or Just me; WHEN IT HAPPENS can be taken off. Break: remove ignored, or a field not
  // sent changed.
  it("changes only what's sent, and makes it Just me", async () => {
    const a = await signedUp("America/New_York");
    const sam = await friend(a, "Sam");
    const r = await made(a, { friendId: sam, happensOn: "2026-12-20", pings: [{ day: "2026-12-18", time: "09:00" }] });
    const changed = await call(a, "PATCH", `/v1/reminders/${r.id}`, { what: "Send the photos", remove: ["friend", "happensOn"] });
    expect(changed.json()).toMatchObject({ what: "Send the photos", friendId: null, happensOn: null, day: "2026-12-18" });
  });

  // Acceptance: "one with a day has at least one ping in the future"; spec 5: No day yet is never asked again. Break:
  // the ping checks run only when pings are sent, or the day worked out again from sent pings on any change, which
  // brings a No day yet reminder back to the tray days late.
  it("keeps a day only with a ping to come, and No day yet through other changes", async () => {
    const a = await signedUp("America/New_York");
    const r = await made(a, { pings: [{ day: "2026-12-15", time: "09:00" }] });
    await pool.query("update reminder_pings set sent_at = now() where reminder_id = $1", [r.id]);
    const noDay = await call(a, "PATCH", `/v1/reminders/${r.id}`, { pings: [] });
    expect(noDay.json()).toMatchObject({ day: null, pings: [{ day: "2026-12-15", time: "09:00", sent: true }] });
    expect((await call(a, "PATCH", `/v1/reminders/${r.id}`, { what: "Send the photos" })).json()).toMatchObject({ day: null });
    const dayNoPing = await call(a, "PATCH", `/v1/reminders/${r.id}`, { happensOn: "2026-12-20" });
    expect([dayNoPing.statusCode, dayNoPing.json()]).toEqual([400, { error: "no_ping" }]);
  });
});

describe("two accounts", () => {
  // Acceptance: B can't use A's things (404, per route); here, B can't put A's friend on a reminder. Break: the friend
  // checked without the caller's user_id.
  it("gives B a 404 for A's reminder and A's friend", async () => {
    const a = await signedUp("America/New_York");
    const b = await signedUp("America/New_York");
    const sam = await friend(a, "Sam");
    expect((await make(b, { friendId: sam })).statusCode).toBe(404);
    const r = await made(a, { friendId: sam });
    expect((await call(b, "PATCH", `/v1/reminders/${r.id}`, { what: "Mine now" })).statusCode).toBe(404);
    const mine = await made(b, {});
    expect((await call(b, "PATCH", `/v1/reminders/${mine.id}`, { friendId: sam })).statusCode).toBe(404);
  });
});
