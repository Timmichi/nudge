import { randomUUID } from "node:crypto";
import pg from "pg";
import { afterAll, beforeAll, beforeEach, describe, expect, it } from "vitest";
import { testAccounts, type TestAccounts } from "../support/accounts.js";
import { promiseHelpers, type Signed } from "../support/promises.js";

// The tray's answers (specs/012-reminders, spec 4 and 5; tasks S3): done, New day and Undo, on the real database.
// Expected answers from the spec, on Mon Dec 14 2026 at 10 AM in New York.
const pool = new pg.Pool({ connectionString: process.env.DATABASE_URL, max: 2 });
let accounts: TestAccounts;
const { call, signedUp, friend } = promiseHelpers(() => accounts);
const MON_10AM = new Date("2026-12-14T15:00:00Z");

beforeAll(async () => {
  accounts = await testAccounts(pool);
});
beforeEach(() => {
  accounts.clock.now = MON_10AM;
});
afterAll(async () => {
  await accounts.app.close();
  await pool.end();
});

interface Read {
  id: string;
  done: boolean;
  happensOn: string | null;
  day: string | null;
  pings: { day: string; time: string; sent: boolean }[];
}
const later = (seconds: number) => {
  accounts.clock.now = new Date(MON_10AM.getTime() + seconds * 1000);
};
// "Send Sam the photos" for Sunday, with pings Monday 6 PM and Friday 9 AM.
async function photos(who: Signed): Promise<Read> {
  const sam = await friend(who, "Sam");
  const made = await call(who, "POST", "/v1/reminders", {
    actionId: randomUUID(),
    friendId: sam,
    what: "Send Sam the photos",
    happensOn: "2026-12-20",
    pings: [
      { day: "2026-12-14", time: "18:00" },
      { day: "2026-12-18", time: "09:00" },
    ],
  });
  return made.json<Read>();
}
const answer = (who: Signed, r: Read, what: "done" | "new-day" | "undo" | "not-done", body: Record<string, unknown>) =>
  call(who, "POST", `/v1/reminders/${r.id}/${what}`, body);

describe("done and its Undo", () => {
  // Spec 4: ticking one off shows the Undo toast; Mark it done means no more pings. Undo works for 10 seconds, as a
  // bubble's. Break: done not saved, Undo not giving it back, or Undo with no time limit.
  it("ticks it, and Undo within 10 seconds un-ticks it", async () => {
    const a = await signedUp("America/New_York");
    const r = await photos(a);
    const actionId = randomUUID();
    const done = await answer(a, r, "done", { actionId });
    expect(done.statusCode).toBe(200);
    expect(done.json()).toMatchObject({ done: true });
    expect((await answer(a, r, "done", { actionId })).json()).toMatchObject({ done: true });
    later(9);
    expect((await answer(a, r, "undo", { actionId })).json()).toMatchObject({ done: false, pings: r.pings });
    const again = randomUUID();
    await answer(a, r, "done", { actionId: again });
    later(20);
    expect((await answer(a, r, "undo", { actionId: again })).json()).toEqual({ error: "too_late" });
    expect((await answer(a, r, "undo", { actionId: randomUUID() })).json()).toEqual({ error: "nothing_to_undo" });
  });
});

describe("not done", () => {
  // Spec 4, the done section (Tim, 2026-12-22): swiping right on a done reminder un-ticks it, any time that day, not
  // only within Undo's 10 seconds; its pings still to come are still there. A resend answers it as it is, and one not
  // done stays not done. Break: un-ticking refused after 10 seconds, the pings lost, or a resend failing.
  it("un-ticks a done reminder any time, with its pings still to come", async () => {
    const a = await signedUp("America/New_York");
    const r = await photos(a);
    await answer(a, r, "done", { actionId: randomUUID() });
    later(3600);
    const actionId = randomUUID();
    const back = await answer(a, r, "not-done", { actionId });
    expect(back.statusCode).toBe(200);
    expect(back.json()).toMatchObject({ done: false, pings: r.pings });
    expect((await answer(a, r, "not-done", { actionId })).json()).toMatchObject({ done: false });
    expect((await answer(a, r, "not-done", { actionId: randomUUID() })).json()).toMatchObject({ done: false });
    expect((await call(a, "POST", `/v1/reminders/${randomUUID()}/not-done`, { actionId: randomUUID() })).statusCode).toBe(404);
  });
});

describe("Undo after something else", () => {
  // Undo gives back only the latest answer: a change or a delete after it makes Undo too late to apply, so the change
  // that answered 200 is never lost. Break: Undo putting back the old pings over a later PATCH.
  it("refuses Undo once the reminder has been changed since", async () => {
    const a = await signedUp("America/New_York");
    const r = await photos(a);
    const actionId = randomUUID();
    await answer(a, r, "new-day", { actionId, day: "2026-12-19" });
    await call(a, "PATCH", `/v1/reminders/${r.id}`, { pings: [{ day: "2026-12-18", time: "18:00" }] });
    expect((await answer(a, r, "undo", { actionId })).json()).toEqual({ error: "nothing_to_undo" });
    // A resend of that New day is still seen as one, so it never undoes the change.
    const resent = await answer(a, r, "new-day", { actionId, day: "2026-12-19" });
    expect(resent.json()).toMatchObject({ pings: [{ day: "2026-12-18", time: "18:00", sent: false }] });
  });

  // Ticked on another phone, then ticked again from a tray not yet updated: the answer shows Undo, and Undo un-ticks it,
  // back in the tray as that phone showed it. Break: no undo kept for the second tick (409), or one that leaves it done.
  it("keeps an Undo for a tick on one already done", async () => {
    const a = await signedUp("America/New_York");
    const r = await photos(a);
    await answer(a, r, "done", { actionId: randomUUID() });
    const again = randomUUID();
    expect((await answer(a, r, "done", { actionId: again })).json()).toMatchObject({ done: true });
    expect((await answer(a, r, "undo", { actionId: again })).json()).toMatchObject({ done: false });
  });
});

describe("New day", () => {
  // Tasks S3: "New day then Undo gives back the old day and pings". Spec 5 and "The day and its pings": New day moves
  // it and its pings, each as early as before, and WHEN IT HAPPENS moves with it; a ping already sent stays sent, and
  // one that would land in the past is left off. Sunday to Saturday: Friday's 9 AM moves to Thursday's, Monday's sent
  // 6 PM would be Sunday's. Break: the old pings kept, the sent ping deleted, WHEN IT HAPPENS left behind, or Undo not
  // putting the pings back.
  it("moves it and its pings to the day, and Undo gives back the old day and pings", async () => {
    const a = await signedUp("America/New_York");
    const r = await photos(a);
    await pool.query("update reminder_pings set sent_at = now() where reminder_id = $1 and day = '2026-12-14'", [r.id]);
    const actionId = randomUUID();
    const moved = await answer(a, r, "new-day", { actionId, day: "2026-12-19" });
    expect(moved.statusCode).toBe(200);
    expect(moved.json()).toMatchObject({
      happensOn: "2026-12-19",
      day: "2026-12-19",
      pings: [
        { day: "2026-12-14", time: "18:00", sent: true },
        { day: "2026-12-17", time: "09:00", sent: false },
      ],
    });
    expect((await answer(a, r, "undo", { actionId })).json()).toMatchObject({
      happensOn: "2026-12-20",
      day: "2026-12-20",
      pings: [
        { day: "2026-12-14", time: "18:00", sent: true },
        { day: "2026-12-18", time: "09:00", sent: false },
      ],
    });
  });

  // Spec 5: New day's "No day yet" takes it out of the tray with no pings and no day. Break: pings or day kept.
  it("puts it on No day yet with no pings, and refuses a day gone by", async () => {
    const a = await signedUp("America/New_York");
    const r = await photos(a);
    const none = await answer(a, r, "new-day", { actionId: randomUUID() });
    expect(none.json()).toMatchObject({ happensOn: null, day: null, pings: [] });
    const past = await answer(a, r, "new-day", { actionId: randomUUID(), day: "2026-12-13" });
    expect([past.statusCode, past.json()]).toEqual([400, { error: "past_day" }]);
  });
});

describe("two accounts", () => {
  // Acceptance: "B can't read, change, tick, move, delete or restore A's reminders (404, per route)". Break: an answer
  // not by the caller's own user_id.
  it("gives B a 404 on each answer to A's reminder", async () => {
    const a = await signedUp("America/New_York");
    const b = await signedUp("America/New_York");
    const r = await photos(a);
    const actionId = randomUUID();
    expect((await answer(b, r, "done", { actionId })).statusCode).toBe(404);
    expect((await answer(b, r, "new-day", { actionId, day: "2026-12-19" })).statusCode).toBe(404);
    await answer(a, r, "done", { actionId });
    expect((await answer(b, r, "undo", { actionId })).statusCode).toBe(404);
    expect((await answer(a, r, "undo", { actionId })).json()).toMatchObject({ done: false });
  });
});
