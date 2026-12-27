import { randomUUID } from "node:crypto";
import pg from "pg";
import { afterAll, beforeAll, beforeEach, describe, expect, it } from "vitest";
import { testAccounts, type TestAccounts } from "../support/accounts.js";
import { promiseHelpers, type Signed } from "../support/promises.js";

// GET /v1/today learns rhythm (specs/006-nudges "Covering" and "A bubble reads"): a promise with Sam dated after his
// clock started and on or before his due day hides his rhythm nudge (once overdue, one dated today to 7 days ahead),
// which then leaves the strip's count too, and comes back the moment nothing covers it. A bubble reads whose words it
// is, a rhythm nudge's rerolls left, and whether Not today is on offer. Expected answers from the spec.
const pool = new pg.Pool({ connectionString: process.env.DATABASE_URL, max: 2 });
let accounts: TestAccounts;
const { call, signedUp, friend, make } = promiseHelpers(() => accounts);

// Los Angeles (UTC-8). Thursday 10 December 2026, 10 am there.
const la = (local: string) => new Date(new Date(`${local}Z`).getTime() + 8 * 3600_000);
let a: Signed;
let sam: string;

// An open rhythm nudge for `who` (Sam unless named), on `day`'s board and due on `dueOn` (Today holds only today's
// nudges: an earlier day's waits in the check-in, and an overdue one is back on today's when it settles, F7). Their clock is set to match:
// added on `addedOn`, by default one rhythm (14 days, friend()'s) before the due day, as the nightly job would have
// found them.
async function rhythmNudge(day: string, dueOn: string, who?: string, addedOn?: string): Promise<string> {
  const friendId = who ?? sam;
  const added = new Date(`${addedOn ?? dueOn}T12:00:00Z`);
  if (addedOn === undefined) added.setUTCDate(added.getUTCDate() - 14);
  await pool.query("update friends set created_at = $2 where id = $1", [friendId, la(added.toISOString().slice(0, 19))]);
  const made = await pool.query<{ id: string }>(
    `insert into bubbles (kind, nudge_type, text, counts_as, day, due_on, rerolls_left, written_by)
     values ('nudge', 'rhythm', 'Send that playlist', 'text', $1, $2, 3, 'nudge') returning id`,
    [day, dueOn],
  );
  const id = made.rows[0]?.id ?? "";
  await pool.query("insert into bubble_members (bubble_id, user_id, friend_id, nudge_key) values ($1, $2, $3, $4)", [
    id,
    a.id,
    friendId,
    `rhythm:${friendId}`,
  ]);
  return id;
}

interface TodayBubble {
  id: string;
  backLine?: string;
  writtenBy: string;
  rerollsLeft?: number;
  notToday?: string;
}
const today = async (): Promise<{ bubbles: TodayBubble[]; total: number }> => {
  const day = (await call(a, "GET", "/v1/today")).json<{ days: { bubbles: TodayBubble[]; total: number }[] }>().days[0];
  return { bubbles: day?.bubbles ?? [], total: day?.total ?? -1 };
};
const ids = async (): Promise<string[]> => (await today()).bubbles.map((b) => b.id);
const promiseOn = async (day: string): Promise<string> =>
  (await make(a, { day, friendIds: [sam] })).json<{ id: string }>().id;

beforeAll(async () => {
  accounts = await testAccounts(pool);
});

beforeEach(async () => {
  accounts.clock.now = la("2026-12-10T10:00:00");
  a = await signedUp("America/Los_Angeles");
  sam = await friend(a, "Sam");
});

afterAll(async () => {
  await accounts.app.close();
  await pool.end();
});

describe("a promise covers the rhythm nudge", () => {
  // Spec: "an open promise with that friend dated on or before the due day hides the rhythm nudge"; "It comes back the
  // moment nothing covers it". Break: a covered nudge still on Today or counted in the strip, or not coming back when
  // the promise moves past the due day.
  it("hides it behind a promise by the due day, and brings it back when the promise moves past it", async () => {
    const nudge = await rhythmNudge("2026-12-10", "2026-12-11");
    const dinner = await promiseOn("2026-12-11");
    expect(await today()).toMatchObject({ bubbles: [], total: 0 });
    await call(a, "PATCH", `/v1/bubbles/${dinner}`, { day: "2026-12-12", actionId: randomUUID() });
    expect(await ids()).toEqual([nudge]);
    // With the one-time line saying why, for today only (nudge-rebuild-spec F5). Break: no line, or one the next day.
    expect((await today()).bubbles[0]).toMatchObject({ backLine: "Back: basketball moved to Sat" });
    accounts.clock.now = la("2026-12-11T10:00:00");
    await pool.query("update bubbles set day = '2026-12-11' where id = $1", [nudge]); // as the check-in moves it
    expect((await today()).bubbles[0]).not.toHaveProperty("backLine");
  });

  // Spec: once overdue, "an open promise with them dated today to 7 days ahead covers it". Due Tue Dec 1: a promise
  // Thu Dec 17 hides it, one Fri Dec 18 doesn't. Break: a promise any time ahead hiding an overdue friend, or the
  // 7th day left out (the board reads only 6 days ahead).
  it("once overdue, hides it only behind a promise in the next 7 days", async () => {
    const nudge = await rhythmNudge("2026-12-10", "2026-12-01");
    const far = await promiseOn("2026-12-18");
    expect(await ids()).toEqual([nudge]);
    await call(a, "PATCH", `/v1/bubbles/${far}`, { day: "2026-12-17", actionId: randomUUID() });
    expect(await ids()).toEqual([]);
  });

  // Review of #231: the back line goes to whoever the promise covered before the move, not whoever is on it now. Noah,
  // also due Fri, is added in the same move to Sat. Break: "Back: basketball moved to Sat" on Noah's nudge, which
  // basketball never covered.
  it("gives the back line only to those the promise covered", async () => {
    const noah = await friend(a, "Noah");
    const samsNudge = await rhythmNudge("2026-12-10", "2026-12-11");
    const noahsNudge = await rhythmNudge("2026-12-10", "2026-12-11", noah);
    const basketball = await promiseOn("2026-12-11");
    await call(a, "PATCH", `/v1/bubbles/${basketball}`, { day: "2026-12-12", friendIds: [sam, noah], actionId: randomUUID() });
    const shown = (await call(a, "GET", "/v1/today")).json<{ days: { bubbles: { id: string; backLine?: string }[] }[] }>();
    const lines = Object.fromEntries((shown.days[0]?.bubbles ?? []).map((b) => [b.id, b.backLine ?? null]));
    expect(lines).toEqual({ [samsNudge]: "Back: basketball moved to Sat", [noahsNudge]: null });
  });

  // CodeRabbit on #231: moved first, then only who's on it changed (no change row). Basketball with Noah, due Fri,
  // moved to Sat; then Sam put on instead. Break: Sam's nudge reading "Back: basketball moved to Sat".
  it("keeps the back line with who it covered when it moved", async () => {
    const noah = await friend(a, "Noah");
    const samsNudge = await rhythmNudge("2026-12-10", "2026-12-11");
    const basketball = (await make(a, { day: "2026-12-11", friendIds: [noah] })).json<{ id: string }>().id;
    await call(a, "PATCH", `/v1/bubbles/${basketball}`, { day: "2026-12-12", actionId: randomUUID() });
    await call(a, "PATCH", `/v1/bubbles/${basketball}`, { friendIds: [sam] });
    expect((await today()).bubbles.find((b) => b.id === samsNudge)).not.toHaveProperty("backLine");
  });

  // CodeRabbit on #231: only Sam's part called off, then the rest moves. Basketball with Sam and Priya on Fri (Sam
  // due Fri). Break: Sam's line lost once Priya's basketball moves to Sat (the call-off read at the new day).
  it("keeps a call-off's back line when the rest of the promise moves", async () => {
    const priya = await friend(a, "Priya");
    const samsNudge = await rhythmNudge("2026-12-10", "2026-12-11");
    const basketball = (await make(a, { day: "2026-12-11", friendIds: [sam, priya] })).json<{ id: string }>().id;
    await call(a, "POST", `/v1/bubbles/${basketball}/call-off`, { actionId: randomUUID(), friendIds: [sam] });
    await call(a, "PATCH", `/v1/bubbles/${basketball}`, { day: "2026-12-12", actionId: randomUUID() });
    expect((await today()).bubbles.find((b) => b.id === samsNudge)).toMatchObject({ backLine: "Back: basketball called off" });
  });

  // Review of #229: a late promise still covers. Dinner Wed Dec 9, not answered; Sam due Fri. Break: the nudge back on
  // Today asking for a catch-up the dinner may already be.
  it("stays hidden behind yesterday's promise, which is on Today, late", async () => {
    await rhythmNudge("2026-12-10", "2026-12-11");
    accounts.clock.now = la("2026-12-09T10:00:00");
    const dinner = await promiseOn("2026-12-09");
    accounts.clock.now = la("2026-12-10T10:00:00");
    expect((await today()).bubbles).toMatchObject([{ id: dinner, daysLate: 1 }]);
  });
});

// Review of #231: a promise from before the last catch-up can't renew the stretch running now, so it doesn't cover it.
// Dinner with Sam Wed Dec 9, never answered; "We caught up" with Sam Thu Dec 10, so he's due Thu Dec 24, in his window
// from Sun Dec 20. Break: the old dinner hiding every rhythm nudge for Sam from then on.
describe("a promise from before the clock started", () => {
  it("doesn't hide the rhythm nudge", async () => {
    accounts.clock.now = la("2026-12-09T10:00:00");
    await promiseOn("2026-12-09");
    accounts.clock.now = la("2026-12-10T10:00:00");
    const caughtUp = await call(a, "POST", `/v1/friends/${sam}/caught-up`, { id: randomUUID(), countsAs: "call" });
    expect(caughtUp.statusCode).toBe(201);
    // Added long before the dinner, so only the catch-up starts the clock after it.
    const nudge = await rhythmNudge("2026-12-20", "2026-12-24", sam, "2026-11-01");
    accounts.clock.now = la("2026-12-20T10:00:00");
    expect(await ids()).toEqual([nudge]);
  });
});

describe("a bubble on Today reads", () => {
  // Spec "A bubble reads": writtenBy, rerollsLeft (rhythm only), notToday (allowed, locked_due_today, or absent).
  // Break: a field missing or wrong, Not today offered on its due day, or rerolls on a promise.
  it("whose words it is, its rerolls left, and whether Not today is on offer", async () => {
    const nudge = await rhythmNudge("2026-12-10", "2026-12-11");
    // A promise for someone else, so it doesn't cover Sam's rhythm.
    const run = (await make(a, { day: "2026-12-10" })).json<{ id: string }>().id;
    const [first, second] = (await today()).bubbles;
    expect([first, second]).toEqual([
      expect.objectContaining({ id: run, writtenBy: "you" }),
      expect.objectContaining({ id: nudge, writtenBy: "nudge", rerollsLeft: 3, notToday: "allowed" }),
    ]);
    expect(first).not.toHaveProperty("rerollsLeft");
    expect(first).not.toHaveProperty("notToday");
    accounts.clock.now = la("2026-12-11T10:00:00");
    await pool.query("update bubbles set day = '2026-12-11' where id = $1", [nudge]); // as the check-in moves it
    expect((await today()).bubbles.find((b) => b.id === nudge)).toMatchObject({ notToday: "locked_due_today" });
  });

  // Spec "A bubble reads": a birthday nudge's label is "BIRTHDAY · DEC 19" and its line "Turns 30", from the friend's
  // birthday. Break: Today still sending F3's "Birthday · today" for the week-before nudge, or no age.
  it("a birthday nudge's date and the age it turns", async () => {
    await pool.query("update friends set birthday_month = 12, birthday_day = 19, birthday_year = 1996 where id = $1", [sam]);
    const made = await pool.query<{ id: string }>(
      "insert into bubbles (kind, nudge_type, text, counts_as, day) values ('nudge', 'birthday', 'Plan something special', 'think_of_them', '2026-12-10') returning id",
    );
    await pool.query("insert into bubble_members (bubble_id, user_id, friend_id) values ($1, $2, $3)", [made.rows[0]?.id, a.id, sam]);
    expect((await today()).bubbles[0]).toMatchObject({ label: "Birthday · Dec 19", line: "Turns 30", birthdayToday: false });
  });

  // Review of #229: answering a birthday nudge with Promise keeps its nudge type. Break: the promise reading as a
  // birthday ("Birthday · today", the rainbow) instead of "Promise · 6 PM".
  it("a promise made from a birthday nudge reads as a promise", async () => {
    await pool.query("update friends set birthday_month = 12, birthday_day = 10 where id = $1", [sam]);
    const made = await pool.query<{ id: string }>(
      "insert into bubbles (kind, nudge_type, text, counts_as, day) values ('nudge', 'birthday', 'Text happy birthday', 'text', '2026-12-10') returning id",
    );
    const id = made.rows[0]?.id ?? "";
    await pool.query("insert into bubble_members (bubble_id, user_id, friend_id) values ($1, $2, $3)", [id, a.id, sam]);
    await call(a, "POST", `/v1/bubbles/${id}/promise`, { day: "2026-12-10", time: "18:00" });
    const promise = (await today()).bubbles[0];
    expect(promise).toMatchObject({ id, label: "Promise · 6 PM" });
    expect(promise).not.toHaveProperty("birthdayToday");
  });

  // Spec "A bubble reads": renewsRhythmFor (whose rhythm it renews, and the next due day if done on its day); a
  // promise's friends gain rhythmDueOn. Sam weekly, added Fri Dec 4: due Fri Dec 11, in his window from Wed Dec 9.
  // Break: the mark missing on Today, the wrong next due day, or no due day for the move warning.
  it("whose rhythm it renews, and a promise's friends' due day", async () => {
    await pool.query("update friends set rhythm_days = 7, created_at = $2 where id = $1", [sam, la("2026-12-04T12:00:00")]);
    const made = await pool.query<{ id: string }>(
      "insert into bubbles (kind, nudge_type, text, counts_as, day) values ('nudge', 'just_in_time', 'Ask how the job is going', 'text', '2026-12-10') returning id",
    );
    await pool.query("insert into bubble_members (bubble_id, user_id, friend_id) values ($1, $2, $3)", [made.rows[0]?.id, a.id, sam]);
    const dinner = await promiseOn("2026-12-11");
    const days = (await call(a, "GET", "/v1/today")).json<{ days: { bubbles: object[] }[] }>().days;
    expect(days[0]?.bubbles[0]).toMatchObject({ renewsRhythmFor: [{ friendId: sam, nextDueOn: "2026-12-17" }] });
    expect(days[1]?.bubbles[0]).toMatchObject({
      id: dinner,
      renewsRhythmFor: [{ friendId: sam, nextDueOn: "2026-12-18" }],
      friends: [{ id: sam, rhythmDueOn: "2026-12-11", rhythmOverdue: false }],
    });
  });

  // Spec "A bubble reads": no warning when another open promise with Sam also covers, since moving one loses nothing.
  // Break: the app warns about a move that still leaves Sam's rhythm kept by the other promise.
  it("leaves out the due day when two promises cover the same friend", async () => {
    await pool.query("update friends set rhythm_days = 7, created_at = $2 where id = $1", [sam, la("2026-12-04T12:00:00")]);
    const coffee = await promiseOn("2026-12-10");
    const dinner = await promiseOn("2026-12-11");
    type Shown = { id: string; friends: { id: string }[] };
    const days = (await call(a, "GET", "/v1/today")).json<{ days: { bubbles: Shown[] }[] }>().days;
    for (const [day, id] of [[0, coffee], [1, dinner]] as const) {
      const promise = days[day]?.bubbles.find((b) => b.id === id);
      expect(promise?.friends).toEqual([expect.objectContaining({ id: sam })]);
      expect(promise?.friends[0]).not.toHaveProperty("rhythmDueOn");
      expect(promise?.friends[0]).not.toHaveProperty("rhythmOverdue");
    }
  });

  // Spec: once overdue, a promise dated today to 7 days ahead covers (Promise offers those days). Sam weekly, added
  // Tue Nov 24: due Tue Dec 1. Break: the overdue due day sent, so the app warns on every move, even one that still
  // renews (Dec 12 to Dec 17).
  it("gives an overdue friend's last day a promise can move to and still renew", async () => {
    await pool.query("update friends set rhythm_days = 7, created_at = $2 where id = $1", [sam, la("2026-11-24T12:00:00")]);
    await promiseOn("2026-12-12");
    const days = (await call(a, "GET", "/v1/today")).json<{ days: { bubbles: object[] }[] }>().days;
    expect(days[2]?.bubbles[0]).toMatchObject({ friends: [{ id: sam, rhythmDueOn: "2026-12-17", rhythmOverdue: true }] });
  });
});
