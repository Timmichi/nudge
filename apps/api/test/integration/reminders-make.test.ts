import { randomUUID } from "node:crypto";
import pg from "pg";
import { afterAll, beforeAll, describe, expect, it } from "vitest";
import { testAccounts, type TestAccounts } from "../support/accounts.js";
import { promiseHelpers, type Signed } from "../support/promises.js";

// Making, changing, deleting and restoring reminders (specs/012-reminders, plan.md "Routes"; tasks S3), on the real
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
const deleted = async (who: Signed) => (await call(who, "GET", "/v1/recently-deleted")).json<{ reminders: Read[] }>().reminders;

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

  // Spec 1 (Tim, 2026-12-22): "A reminder pings only when it has a time"; no ping is added by itself, never a week
  // before. With no pings sent: a day alone gets none, and nothing at all is one-tap Remind me's today at the default
  // time (an hour from now at 10 AM). Break: the old week-before default (Mar 21 at 9 AM) still made.
  it("adds no ping for a day alone when none are sent", async () => {
    const a = await signedUp("America/New_York");
    const noah = await made(a, { what: "Noah leaves for Indonesia", happensOn: "2027-03-28" });
    expect(noah).toMatchObject({ happensOn: "2027-03-28", day: "2027-03-28", pings: [] });
    expect((await made(a, {})).pings).toEqual([{ day: "2026-12-14", time: "11:00", sent: false }]);
  });

  // Spec 5 and F11a: No day yet has no ping and no day. Acceptance: "one with a day and no ping never pings and is in
  // the tray from its day". Break: a day with no ping refused (no_ping), or saved as No day yet.
  it("makes No day yet with no pings, and a day with none", async () => {
    const a = await signedUp("America/New_York");
    expect(await made(a, { pings: [] })).toMatchObject({ day: null, pings: [] });
    const jersey = await make(a, { pings: [], happensOn: "2026-12-17" });
    expect([jersey.statusCode, jersey.json()]).toMatchObject([201, { happensOn: "2026-12-17", day: "2026-12-17", pings: [] }]);
  });

  // specs/020-offline: the phone names a reminder made with no signal, so a change to it made before it's sent has an id.
  // Break: the server naming it anyway, a resend making a second one, or an id that's taken answering another's reminder.
  it("keeps the id the phone made, and refuses one that's taken", async () => {
    const a = await signedUp("America/New_York");
    const b = await signedUp("America/New_York");
    const sent = { id: randomUUID(), actionId: randomUUID(), pings: [] };
    const first = await make(a, sent);
    expect([first.statusCode, first.json<Read>().id]).toEqual([201, sent.id]);
    const again = await make(a, sent);
    expect([again.statusCode, again.json<Read>().id]).toEqual([200, sent.id]);
    const taken = await make(b, { id: sent.id, pings: [], what: "Buy stamps" });
    expect([taken.statusCode, taken.json()]).toEqual([409, { error: "id_taken" }]);
  });

  // The phone sends again when an answer is slow, so two of the same can arrive together (from /code-review). Break: the
  // lock gone, so the second answers 409 or 500 for a reminder that saved.
  it("answers two of the same sent at once with one reminder", async () => {
    const a = await signedUp("America/New_York");
    for (let i = 0; i < 5; i += 1) {
      const sent = { id: randomUUID(), actionId: randomUUID(), pings: [] };
      const both = await Promise.all([make(a, sent), make(a, sent)]);
      expect(both.map((r) => r.statusCode).sort()).toEqual([200, 201]);
      expect(both.map((r) => r.json<Read>().id)).toEqual([sent.id, sent.id]);
    }
  });

  // A day needs no ping now, so a day gone by would land in the tray days late as it's made (from /code-review). Break:
  // a day before today saved, on making or changing.
  it("refuses a day before today", async () => {
    const a = await signedUp("America/New_York");
    expect((await make(a, { happensOn: "2026-12-13", pings: [] })).json()).toEqual({ error: "bad_request" });
    const r = await made(a, { happensOn: "2026-12-17", pings: [] });
    const back = await call(a, "PATCH", `/v1/reminders/${r.id}`, { happensOn: "2026-12-13" });
    expect([back.statusCode, back.json()]).toEqual([400, { error: "bad_request" }]);
    expect((await make(a, { happensOn: "2026-12-14", pings: [] })).statusCode).toBe(201);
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

  // Spec 5: No day yet is never asked again, so it stays No day yet through other changes; "The day and its pings":
  // a day needs no ping. Break: the day worked out again from sent pings on any change, which brings a No day yet
  // reminder back to the tray days late, or a day with no ping to come refused (no_ping).
  it("keeps No day yet through other changes, and takes a day with no ping to come", async () => {
    const a = await signedUp("America/New_York");
    const r = await made(a, { pings: [{ day: "2026-12-15", time: "09:00" }] });
    await pool.query("update reminder_pings set sent_at = now() where reminder_id = $1", [r.id]);
    const noDay = await call(a, "PATCH", `/v1/reminders/${r.id}`, { pings: [] });
    expect(noDay.json()).toMatchObject({ day: null, pings: [{ day: "2026-12-15", time: "09:00", sent: true }] });
    expect((await call(a, "PATCH", `/v1/reminders/${r.id}`, { what: "Send the photos" })).json()).toMatchObject({ day: null });
    const dayNoPing = await call(a, "PATCH", `/v1/reminders/${r.id}`, { happensOn: "2026-12-20" });
    expect([dayNoPing.statusCode, dayNoPing.json()]).toMatchObject([200, { happensOn: "2026-12-20", day: "2026-12-20" }]);
    // Its only ping to come taken off, it keeps its day.
    const dated = await made(a, { happensOn: "2026-12-17", pings: [{ day: "2026-12-17", time: "18:00" }] });
    const noPing = await call(a, "PATCH", `/v1/reminders/${dated.id}`, { pings: [] });
    expect([noPing.statusCode, noPing.json()]).toMatchObject([200, { day: "2026-12-17", pings: [] }]);
  });
});

describe("PATCH /v1/reminders/:id, WHEN IT HAPPENS from the tray", () => {
  // Spec 2: "Send Sam the photos" is in the tray from its ping's day, its ping already sent, and gets Sunday from the
  // tray's menu (Tim, 2026-12-22). Its day is Sunday, and taken off again it's its ping's day; it stays in the tray
  // both times. Break: the day worked out only from pings still to come, which refuses Sunday (no_ping) and makes it
  // No day yet when taken off, out of the tray.
  it("sets and clears WHEN IT HAPPENS after its ping is sent, and stays in the tray", async () => {
    const a = await signedUp("America/New_York");
    const r = await made(a, { what: "Send Sam the photos", pings: [{ day: "2026-12-14", time: "11:00" }] });
    await pool.query("update reminder_pings set sent_at = now() where reminder_id = $1", [r.id]);
    const inTray = async () =>
      (await call(a, "GET", "/v1/today")).json<{ reminders: { id: string }[] }>().reminders.map((t) => t.id);

    const sunday = await call(a, "PATCH", `/v1/reminders/${r.id}`, { happensOn: "2026-12-20" });
    expect([sunday.statusCode, sunday.json()]).toMatchObject([200, { happensOn: "2026-12-20", day: "2026-12-20" }]);
    expect(await inTray()).toEqual([r.id]);

    const cleared = await call(a, "PATCH", `/v1/reminders/${r.id}`, { remove: ["happensOn"] });
    expect([cleared.statusCode, cleared.json()]).toMatchObject([200, { happensOn: null, day: "2026-12-14" }]);
    expect(await inTray()).toEqual([r.id]);
  });
});

describe("delete, restore and Delete now", () => {
  // Spec 11: "A deleted reminder waits 30 days in Settings › Recently deleted, like a promise." Break: deleting for
  // good at once, or Recently deleted not listing it.
  it("waits in Recently deleted, comes back on restore, and goes for good on Delete now", async () => {
    const a = await signedUp("America/New_York");
    const r = await made(a, {});
    expect((await call(a, "DELETE", `/v1/reminders/${r.id}`)).statusCode).toBe(204);
    expect((await deleted(a)).map((d) => d.id)).toEqual([r.id]);
    expect((await call(a, "PATCH", `/v1/reminders/${r.id}`, { what: "x" })).statusCode).toBe(404);
    expect((await call(a, "POST", `/v1/reminders/${r.id}/restore`)).json()).toMatchObject({ id: r.id });
    expect(await deleted(a)).toEqual([]);
    expect((await call(a, "DELETE", `/v1/recently-deleted/reminders/${r.id}`)).statusCode).toBe(404);
    await call(a, "DELETE", `/v1/reminders/${r.id}`);
    expect((await call(a, "DELETE", `/v1/recently-deleted/reminders/${r.id}`)).statusCode).toBe(204);
    expect((await call(a, "POST", `/v1/reminders/${r.id}/restore`)).statusCode).toBe(404);
  });
});

describe("deleting a friend", () => {
  // Spec: "Deleting a friend takes their reminders to Recently deleted with them"; restoring the friend brings back
  // those, not one you deleted yourself before. Break: a deleted friend's reminder left live (it would still ping), or
  // restore bringing back every deleted one.
  it("takes their reminders to Recently deleted, and restoring them brings those back", async () => {
    const a = await signedUp("America/New_York");
    const sam = await friend(a, "Sam");
    const photos = await made(a, { friendId: sam, what: "Send Sam the photos" });
    const gift = await made(a, { friendId: sam, what: "Get Sam a gift" });
    await call(a, "DELETE", `/v1/reminders/${gift.id}`);
    accounts.clock.now = new Date("2026-12-14T15:05:00Z");
    expect((await call(a, "DELETE", `/v1/friends/${sam}`)).statusCode).toBe(204);
    expect((await deleted(a)).map((d) => d.what)).toEqual(["Send Sam the photos", "Get Sam a gift"]);
    expect((await call(a, "PATCH", `/v1/reminders/${photos.id}`, { what: "x" })).statusCode).toBe(404);
    expect((await call(a, "POST", `/v1/friends/${sam}/restore`)).statusCode).toBe(200);
    expect((await deleted(a)).map((d) => d.what)).toEqual(["Get Sam a gift"]);
    accounts.clock.now = new Date("2026-12-14T15:00:00Z");
  });
});

describe("two accounts", () => {
  // Acceptance: "B can't read, change, tick, move, delete or restore A's reminders (404, per route)", and can't put
  // A's friend on one. Break: any query here not by the caller's own user_id.
  it("gives B a 404 on each of A's reminders and friends", async () => {
    const a = await signedUp("America/New_York");
    const b = await signedUp("America/New_York");
    const sam = await friend(a, "Sam");
    const r = await made(a, { friendId: sam });
    expect((await make(b, { friendId: sam })).statusCode).toBe(404);
    expect((await call(b, "PATCH", `/v1/reminders/${r.id}`, { what: "Mine now" })).statusCode).toBe(404);
    const mine = await made(b, {});
    expect((await call(b, "PATCH", `/v1/reminders/${mine.id}`, { friendId: sam })).statusCode).toBe(404);
    expect((await call(b, "DELETE", `/v1/reminders/${r.id}`)).statusCode).toBe(404);
    await call(a, "DELETE", `/v1/reminders/${r.id}`);
    expect((await call(b, "POST", `/v1/reminders/${r.id}/restore`)).statusCode).toBe(404);
    expect((await call(b, "DELETE", `/v1/recently-deleted/reminders/${r.id}`)).statusCode).toBe(404);
    expect((await deleted(b)).map((d) => d.id)).toEqual([]);
    expect((await deleted(a)).map((d) => d.what)).toEqual(["Pick up Sam's jersey"]);
  });
});
