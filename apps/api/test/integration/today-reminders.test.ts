import { randomUUID } from "node:crypto";
import pg from "pg";
import { afterAll, beforeAll, beforeEach, describe, expect, it } from "vitest";
import { testAccounts, type TestAccounts } from "../support/accounts.js";
import { promiseHelpers, type Signed } from "../support/promises.js";

// Today's reminders tray in GET /v1/today (specs/012-reminders, spec 4 and 5; plan.md "Changed"), on the real
// database. Expected answers from the spec, on Mon Dec 14 2026 at 10 AM in New York.
const pool = new pg.Pool({ connectionString: process.env.DATABASE_URL, max: 2 });
let accounts: TestAccounts;
const { call, signedUp, friend, make } = promiseHelpers(() => accounts);
const MON_10AM = new Date("2026-12-14T15:00:00Z");
const day = (n: number) => new Date(MON_10AM.getTime() + n * 86_400_000);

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

interface Row {
  id: string;
  what: string;
  friendId: string | null;
  daysLate: number | null;
  done: boolean;
}
interface Today {
  days: { date: string; bubbles: unknown[]; total: number; reminders?: Row[] }[];
  reminders: Row[];
}

const remind = async (who: Signed, body: Record<string, unknown>): Promise<string> => {
  const made = await call(who, "POST", "/v1/reminders", { actionId: randomUUID(), ...body });
  expect(made.statusCode).toBe(201);
  return made.json<{ id: string }>().id;
};
const today = async (who: Signed): Promise<Today> => {
  const read = await call(who, "GET", "/v1/today");
  expect(read.statusCode).toBe(200);
  return read.json<Today>();
};
const whats = (t: Today) => t.reminders.map((r) => r.what);

describe("the tray", () => {
  // Spec 4: in the tray from its first ping's day, soonest first, never on the board or in Today's count; a reminder
  // whose first ping is later, or with No day yet, isn't there. Break: the tray listing every reminder, or by day of
  // making, or the board counting them.
  it("lists today's reminders soonest first, apart from the board", async () => {
    const a = await signedUp("America/New_York");
    const sam = await friend(a, "Sam");
    // Its day is Sunday (WHEN IT HAPPENS), its first ping today: in the tray from today, marked "Sun".
    await remind(a, {
      friendId: sam,
      what: "Send Sam the photos",
      happensOn: "2026-12-20",
      pings: [{ day: "2026-12-14", time: "18:00" }, { day: "2026-12-18", time: "09:00" }],
    });
    await remind(a, { what: "Call the dentist", pings: [{ day: "2026-12-14", time: "16:00" }] });
    // 1 AM Tuesday by the clock is still Monday's Nudge day (the day ends at 3 AM).
    await remind(a, { what: "Take the bins out", pings: [{ day: "2026-12-15", time: "01:00" }] });
    await remind(a, { friendId: sam, what: "Pick up Sam's jersey", pings: [{ day: "2026-12-17", time: "09:00" }] });
    await remind(a, { what: "Find a new dentist", pings: [] });

    // No day yet is in the tray every day, after the dated ones (Tim, 2026-12-22).
    const monday = await today(a);
    expect(whats(monday)).toEqual(["Call the dentist", "Take the bins out", "Send Sam the photos", "Find a new dentist"]);
    expect(monday.reminders.find((r) => r.what === "Send Sam the photos")).toMatchObject({ friendId: sam, daysLate: null });
    expect(monday.days[0]).toMatchObject({ bubbles: [], total: 0 });

    accounts.clock.now = day(3);
    expect(whats(await today(a))).toContain("Pick up Sam's jersey");
    expect(whats(await today(a)).at(-1)).toBe("Find a new dentist");
  });

  // Tim, 2026-12-22: "a reminder with no day should still show up in the Reminders tab". Every day until it's done or
  // given a day, never "Still need it?" (no day to pass); ticked, it moves under Done; given a day, it waits for it;
  // still in Coming up's No day yet. Break: a no-day reminder only in Coming up, asked "Still need it?", or staying
  // in today's tray after it gets a later day.
  it("holds a reminder with no day every day until it's done or given a day", async () => {
    const a = await signedUp("America/New_York");
    const id = await remind(a, { what: "Find a new dentist", pings: [] });
    expect((await today(a)).reminders).toMatchObject([{ what: "Find a new dentist", daysLate: null, done: false }]);
    accounts.clock.now = day(10);
    expect((await today(a)).reminders).toMatchObject([{ what: "Find a new dentist", daysLate: null }]);
    const ahead = (await call(a, "GET", "/v1/coming-up")).json<{ noDayYet: { id: string }[] }>();
    expect(ahead.noDayYet.map((r) => r.id)).toEqual([id]);
    await call(a, "PATCH", `/v1/reminders/${id}`, { happensOn: "2026-12-30" });
    expect(whats(await today(a))).toEqual([]);
    const other = await remind(a, { what: "Book a haircut", pings: [] });
    await call(a, "POST", `/v1/reminders/${other}/done`, { actionId: randomUUID() });
    expect((await today(a)).reminders).toMatchObject([{ what: "Book a haircut", done: true }]);
  });

  // Spec 1 and 4 (Tim, 2026-12-22): a reminder with a day and no ping "waits quietly in the tray on its day and shows
  // in Coming up on that day". Break: the tray still asking for a first ping, so it never shows in the tray.
  it("holds a reminder with a day and no ping from its day", async () => {
    const a = await signedUp("America/New_York");
    const id = await remind(a, { what: "Pick up Sam's jersey", happensOn: "2026-12-17", pings: [] });
    expect(whats(await today(a))).not.toContain("Pick up Sam's jersey");
    type Day = { date: string; items: { type: string; reminder?: { id: string } }[] };
    const ahead = (await call(a, "GET", "/v1/coming-up")).json<{ days: Day[] }>();
    expect(ahead.days.filter((d) => d.items.some((i) => i.reminder?.id === id)).map((d) => d.date)).toEqual(["2026-12-17"]);
    accounts.clock.now = day(3);
    expect(whats(await today(a))).toEqual(["Pick up Sam's jersey"]);
  });

  // Spec 4: moved to a later day, it leaves today's tray, and is back on that day or on the day of a ping that comes
  // before it; the ping sent before the move no longer holds it there. "Photos", Mon Dec 14, pinged at 6 PM, moved on
  // Thursday to Mon Dec 28. Break: the old ping keeping it in the tray every day until the 28th.
  describe("moved to a later day", () => {
    const at = (iso: string) => new Date(iso);
    const photos = async (a: Signed, happensOn = "2026-12-14") => {
      accounts.clock.now = day(0);
      const id = await remind(a, { what: "Photos", happensOn, pings: [{ day: "2026-12-14", time: "18:00" }] });
      await pool.query("update reminder_pings set sent_at = $2 where reminder_id = $1", [id, at("2026-12-14T23:00:20Z")]);
      accounts.clock.now = day(3);
      expect(whats(await today(a))).toEqual(["Photos"]);
      return id;
    };
    const newDay = (a: Signed, id: string, to: string, actionId: string = randomUUID()) =>
      call(a, "POST", `/v1/reminders/${id}/new-day`, { actionId, day: to });
    const patch = async (a: Signed, id: string, body: object) => {
      expect((await call(a, "PATCH", `/v1/reminders/${id}`, body)).statusCode).toBe(200);
    };
    const moved = { happensOn: "2026-12-28", pings: [{ day: "2026-12-28", time: "18:00" }] };

    it("leaves the tray with New day until its new day, and Undo puts it back", async () => {
      const a = await signedUp("America/New_York");
      const id = await photos(a);
      const actionId = randomUUID();
      await newDay(a, id, "2026-12-28", actionId);
      expect(whats(await today(a))).toEqual([]);
      await call(a, "POST", `/v1/reminders/${id}/undo`, { actionId });
      expect(whats(await today(a))).toEqual(["Photos"]);
      await newDay(a, id, "2026-12-28");
      accounts.clock.now = at("2026-12-27T15:00:00Z");
      expect(whats(await today(a))).toEqual([]);
      accounts.clock.now = at("2026-12-28T15:00:00Z");
      expect(whats(await today(a))).toEqual(["Photos"]);
    });

    it("leaves the tray with Change the day, and stays out through a later answer or change", async () => {
      const a = await signedUp("America/New_York");
      const id = await photos(a);
      await patch(a, id, moved);
      expect(whats(await today(a))).toEqual([]);
      await call(a, "POST", `/v1/reminders/${id}/done`, { actionId: randomUUID() });
      await call(a, "POST", `/v1/reminders/${id}/not-done`, { actionId: randomUUID() });
      await patch(a, id, { details: "The ones from the beach" });
      await patch(a, id, { ...moved, happensOn: "2026-12-26" });
      expect(whats(await today(a))).toEqual([]);
    });

    it("comes back on the day of a ping before its new day, and stays once that ping has gone", async () => {
      const a = await signedUp("America/New_York");
      const id = await photos(a, "2026-12-21");
      await newDay(a, id, "2026-12-28");
      expect(whats(await today(a))).toEqual([]);
      accounts.clock.now = at("2026-12-21T15:00:00Z");
      expect(whats(await today(a))).toEqual(["Photos"]);
      await pool.query("update reminder_pings set sent_at = $2 where reminder_id = $1 and sent_at is null", [
        id,
        at("2026-12-21T23:00:20Z"),
      ]);
      accounts.clock.now = at("2026-12-23T15:00:00Z");
      expect(whats(await today(a))).toEqual(["Photos"]);
    });

    // From /code-review: 9 AM in New York reads as noon there once you're in Los Angeles, after the 10 AM move. Break:
    // telling the pings from before the move by their clock time instead of when they were sent.
    it("stays out of the tray when you fly west after moving it", async () => {
      const a = await signedUp("America/New_York");
      accounts.clock.now = day(0);
      const id = await remind(a, { what: "Photos", happensOn: "2026-12-17", pings: [{ day: "2026-12-17", time: "09:00" }] });
      await pool.query("update reminder_pings set sent_at = $2 where reminder_id = $1", [id, at("2026-12-17T14:00:20Z")]);
      accounts.clock.now = at("2026-12-17T15:00:00Z");
      await newDay(a, id, "2026-12-28");
      await pool.query("update users set time_zone = 'America/Los_Angeles' where id = (select user_id from reminders where id = $1)", [id]);
      accounts.clock.now = at("2026-12-18T20:00:00Z");
      expect(whats(await today(a))).toEqual([]);
    });

    // Not a move: a new ping on the same day, an earlier day, or a first WHEN IT HAPPENS on its own (spec 2: after
    // Friday's ping it can still get Sunday). Break: any change of the pings or the day taking it out of the tray.
    it.each([
      ["another ping", { happensOn: "2026-12-21", pings: [{ day: "2026-12-20", time: "09:00" }] }],
      ["an earlier day", { happensOn: "2026-12-19", pings: [] }],
    ])("stays in the tray with %s", async (_, body) => {
      const a = await signedUp("America/New_York");
      const id = await photos(a, "2026-12-21");
      await patch(a, id, body);
      expect(whats(await today(a))).toEqual(["Photos"]);
    });

    it("stays in the tray when it gets its first WHEN IT HAPPENS", async () => {
      const a = await signedUp("America/New_York");
      accounts.clock.now = day(0);
      const id = await remind(a, { what: "Photos", pings: [{ day: "2026-12-14", time: "18:00" }] });
      await pool.query("update reminder_pings set sent_at = now() where reminder_id = $1", [id]);
      accounts.clock.now = day(1);
      await patch(a, id, { happensOn: "2026-12-20" });
      expect(whats(await today(a))).toEqual(["Photos"]);
    });
  });

  // Spec 4 and 11: deleted, it leaves the tray; ticked, it moves under the others, done. Undo of the tick or a restore
  // brings it back as it was. Break: the tray reading done_at or deleted_at wrong.
  it("leaves out a deleted reminder, keeps a ticked one under the others, and has both back after Undo or a restore", async () => {
    const a = await signedUp("America/New_York");
    const gym = await remind(a, { what: "Gym", pings: [{ day: "2026-12-14", time: "19:00" }] });
    const card = await remind(a, { what: "Buy a card for Mom", pings: [{ day: "2026-12-14", time: "17:00" }] });
    const actionId = randomUUID();
    expect((await call(a, "POST", `/v1/reminders/${gym}/done`, { actionId })).statusCode).toBe(200);
    expect((await call(a, "DELETE", `/v1/reminders/${card}`)).statusCode).toBe(204);
    expect((await today(a)).reminders).toMatchObject([{ what: "Gym", done: true }]);

    await call(a, "POST", `/v1/reminders/${gym}/undo`, { actionId });
    await call(a, "POST", `/v1/reminders/${card}/restore`);
    expect((await today(a)).reminders).toMatchObject([
      { what: "Buy a card for Mom", done: false },
      { what: "Gym", done: false },
    ]);
  });

  // Spec 4, the done section (Tim, 2026-12-22): a reminder ticked today stays in the tray, done, under the ones still to
  // do, until the day ends at 3 AM; one ticked on an earlier day isn't there. Break: done ones left out, mixed in with
  // the others, or kept past the day they were ticked.
  it("keeps today's ticked reminders under the others until the day ends", async () => {
    const a = await signedUp("America/New_York");
    // Ticked on Sunday: not in Monday's tray.
    accounts.clock.now = day(-1);
    const old = await remind(a, { what: "Pay rent", pings: [{ day: "2026-12-13", time: "11:00" }] });
    await call(a, "POST", `/v1/reminders/${old}/done`, { actionId: randomUUID() });
    accounts.clock.now = MON_10AM;
    const gym = await remind(a, { what: "Gym", pings: [{ day: "2026-12-14", time: "11:00" }] });
    await remind(a, { what: "Call the dentist", pings: [{ day: "2026-12-14", time: "16:00" }] });
    await call(a, "POST", `/v1/reminders/${gym}/done`, { actionId: randomUUID() });

    expect((await today(a)).reminders).toMatchObject([
      { what: "Call the dentist", done: false },
      { what: "Gym", done: true },
    ]);
    // 2:30 AM Tuesday is still Monday; 3 AM is Tuesday, and Gym has gone.
    accounts.clock.now = new Date("2026-12-15T07:30:00Z");
    expect(whats(await today(a))).toEqual(["Call the dentist", "Gym"]);
    accounts.clock.now = new Date("2026-12-15T08:00:00Z");
    expect(whats(await today(a))).toEqual(["Call the dentist"]);
  });

  // Spec 4 (from /code-review): Done holds only what the tray held. One for a later day ticked today (from Coming up),
  // or a promise's reminder done when its promise was kept, was never in the tray. Break: either under Done.
  it("leaves under Done only the ticked ones the tray had", async () => {
    const a = await signedUp("America/New_York");
    const later = await remind(a, { what: "Book flights", pings: [{ day: "2026-12-18", time: "09:00" }] });
    await call(a, "POST", `/v1/reminders/${later}/done`, { actionId: randomUUID() });
    // Kept early, "Mark it done too" (the app says it's done with its promise).
    const sam = await friend(a, "Sam");
    const ball = await make(a, { text: "Bring the ball", day: "2026-12-14", time: "19:00", friendIds: [sam] });
    const promiseId = ball.json<{ id: string }>().id;
    expect((await call(a, "POST", `/v1/bubbles/${promiseId}/done`, { actionId: randomUUID() })).statusCode).toBe(200);
    const kept = await pool.query<{ id: string }>("select id from reminders where promise_id = $1", [promiseId]);
    const keptId = kept.rows[0]?.id ?? "none";
    const done = { actionId: randomUUID(), withPromise: true };
    expect((await call(a, "POST", `/v1/reminders/${keptId}/done`, done)).statusCode).toBe(200);
    // Kept at 6:30 PM, after its 6 PM ping: done quietly with it (`doneWithPromise`).
    const jog = await make(a, { text: "Jog", day: "2026-12-14", time: "19:00", friendIds: [sam] });
    accounts.clock.now = new Date("2026-12-14T23:30:00Z");
    const jogged = await call(a, "POST", `/v1/bubbles/${jog.json<{ id: string }>().id}/done`, { actionId: randomUUID() });
    expect(jogged.statusCode).toBe(200);
    expect(whats(await today(a))).toEqual([]);
  });

  // Spec 4 (from /code-review): a done one whose details change (in its bubble) stays under Done. Break: a change
  // ending its Undo taking it out of the tray, as if done with its promise.
  it("keeps a done one under Done after a change", async () => {
    const a = await signedUp("America/New_York");
    const gym = await remind(a, { what: "Gym", pings: [{ day: "2026-12-14", time: "11:00" }] });
    await call(a, "POST", `/v1/reminders/${gym}/done`, { actionId: randomUUID() });
    expect((await call(a, "PATCH", `/v1/reminders/${gym}`, { details: "Leg day" })).statusCode).toBe(200);
    expect((await today(a)).reminders).toMatchObject([{ what: "Gym", done: true }]);
  });

  // specs/020-offline: a phone with no connection shows each of the next 6 days from what it saved today. Each later day
  // has its own reminders, every date of a repeat, from the first ping's day to its day; not what's left from before,
  // nor No day yet ones. Break: a daily reminder only on its next date, or a day's reminders missing or on the wrong day.
  it("sends each later day's own reminders", async () => {
    const a = await signedUp("America/New_York");
    const b = await signedUp("America/New_York");
    await remind(b, { what: "Gym", pings: [{ day: "2026-12-15", time: "19:00" }] });
    await remind(a, { what: "Call the dentist", pings: [{ day: "2026-12-14", time: "16:00" }] });
    await remind(a, { what: "Find a new dentist", pings: [] });
    await remind(a, {
      what: "Send Sam the photos",
      happensOn: "2026-12-17",
      pings: [{ day: "2026-12-16", time: "18:00" }],
    });
    const repeat = { every: "day", startsOn: "2026-12-14" };
    const vitamins = { actionId: randomUUID(), makes: "reminder", friendIds: [], text: "Take vitamins", time: "12:00", repeat };
    expect((await call(a, "POST", "/v1/regulars", vitamins)).statusCode).toBe(201);

    const { days } = await today(a);
    expect(days[0]?.reminders).toBeUndefined();
    expect(days.slice(1).map((d) => [d.date, d.reminders?.map((r) => r.what)])).toEqual([
      ["2026-12-15", ["Take vitamins"]],
      ["2026-12-16", ["Take vitamins", "Send Sam the photos"]],
      ["2026-12-17", ["Send Sam the photos", "Take vitamins"]],
      ["2026-12-18", ["Take vitamins"]],
      ["2026-12-19", ["Take vitamins"]],
      ["2026-12-20", ["Take vitamins"]],
    ]);
  });

  // Spec 5: "Still need it?" on the 3rd day after its day, not before, with how late it is. Break: daysLate from the
  // first ping, or from day 1.
  it("says how late from the 3rd day after its day", async () => {
    const a = await signedUp("America/New_York");
    await remind(a, { what: "Water Mom's plants", pings: [{ day: "2026-12-14", time: "18:00" }] });
    accounts.clock.now = day(2);
    expect((await today(a)).reminders).toMatchObject([{ what: "Water Mom's plants", daysLate: null }]);
    accounts.clock.now = day(3);
    expect((await today(a)).reminders).toMatchObject([{ what: "Water Mom's plants", daysLate: 3 }]);
    accounts.clock.now = day(5);
    expect((await today(a)).reminders).toMatchObject([{ what: "Water Mom's plants", daysLate: 5 }]);
  });

  // Smaller rules: deleting a friend takes their reminders with them. One brought back alone while the friend is still
  // deleted has nobody to show, so it stays out of the tray. Break: the tray not checking the friend.
  it("leaves out a reminder whose friend is deleted", async () => {
    const a = await signedUp("America/New_York");
    const sam = await friend(a, "Sam");
    const jersey = await remind(a, { friendId: sam, what: "Pick up Sam's jersey", pings: [{ day: "2026-12-14", time: "18:00" }] });
    expect((await call(a, "DELETE", `/v1/friends/${sam}`)).statusCode).toBe(204);
    await call(a, "POST", `/v1/reminders/${jersey}/restore`);
    expect((await today(a)).reminders).toEqual([]);
  });

  // Acceptance: B can't read A's reminders. Break: the tray query missing its user_id.
  it("shows only your own reminders", async () => {
    const a = await signedUp("America/New_York");
    const b = await signedUp("America/New_York");
    await remind(a, { what: "Gym", pings: [{ day: "2026-12-14", time: "19:00" }] });
    expect(whats(await today(a))).toEqual(["Gym"]);
    expect((await today(b)).reminders).toEqual([]);
  });
});
