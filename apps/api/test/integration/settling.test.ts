import { randomUUID } from "node:crypto";
import pg from "pg";
import { afterAll, beforeAll, beforeEach, describe, expect, it } from "vitest";
import { checkInStore } from "../../src/modules/checkin/store.js";
import { testAccounts, type TestAccounts } from "../support/accounts.js";
import { promiseHelpers, type Signed } from "../support/promises.js";

// Settling a day (nudge-rebuild-spec F7 "Settling a day"), end to end on the real database with the clock faked.
// Every expected answer is the spec's: in Paris, Thursday Dec 10 2026 ends at 3 AM Friday (02:00 UTC); a day nobody
// returns to settles itself 7 days after it ended (Fri Dec 18, 02:00 UTC); days settle in date order.
const pool = new pg.Pool({ connectionString: process.env.DATABASE_URL, max: 2 });
const store = checkInStore(pool);
let accounts: TestAccounts;
const { call, signedUp, friend, make } = promiseHelpers(() => accounts);
const at = (iso: string) => new Date(iso);
const THU = "2026-12-10";
const THU_ENDS = at("2026-12-11T02:00:00Z");
const SEVEN_DAYS_ON = at("2026-12-18T02:00:00Z");

let a: Signed;
let sam: string;

const settle = (who: Signed, now: Date) => store.settleDue({ id: who.id, timeZone: "Europe/Paris", daysAhead: 0 }, now);
const settled = async (who: Signed) =>
  (await pool.query<{ day: string; result: string; left_open: unknown }>(
    "select day::text as day, result, left_open from settled_days where user_id = $1 order by day",
    [who.id],
  )).rows;
const memberOf = async (bubbleId: string) =>
  (await pool.query<{ state: string; day: string }>(
    "select p.state, b.day::text as day from bubble_members p join bubbles b on b.id = p.bubble_id where b.id = $1",
    [bubbleId],
  )).rows[0];
const promiseOn = async (day: string, friendIds: string[] = [sam]) =>
  (await make(a, { day, friendIds })).json<{ id: string }>().id;
// A nudge Nudge made before its day started (the nightly job, at 2 AM that day).
async function nudge(nudgeType: "rhythm" | "just_in_time", day: string): Promise<string> {
  const made = await pool.query<{ id: string }>(
    `insert into bubbles (kind, nudge_type, text, counts_as, day, due_on, created_at)
     values ('nudge', $1, 'Send that playlist', 'text', $2, $3, $4) returning id`,
    [nudgeType, day, nudgeType === "rhythm" ? day : null, at(`${day}T01:00:00Z`)],
  );
  const id = made.rows[0]?.id ?? "";
  await pool.query("insert into bubble_members (bubble_id, user_id, friend_id) values ($1, $2, $3)", [id, a.id, sam]);
  return id;
}

beforeAll(async () => {
  accounts = await testAccounts(pool);
});

beforeEach(async () => {
  accounts.clock.now = at(`${THU}T09:00:00Z`);
  a = await signedUp("Europe/Paris");
  sam = await friend(a, "Sam");
  await pool.query("update users set created_at = $2 where id = $1", [a.id, accounts.clock.now]);
});

afterAll(async () => {
  await accounts.app.close();
  await pool.end();
});

describe("settling a day", () => {
  // "A day with nothing waiting settles at once" at 3 AM. Break: settling before the day ends, or twice.
  it("settles a day with nothing waiting as quiet at 3 AM, never before, and once", async () => {
    expect(await settle(a, at("2026-12-11T01:59:00Z"))).toEqual([]);
    expect(await settle(a, THU_ENDS)).toEqual([{ day: THU, result: "quiet", pips: [] }]);
    expect(await settle(a, THU_ENDS)).toEqual([]);
    expect(await settled(a)).toEqual([{ day: THU, result: "quiet", left_open: [] }]);
  });

  // Break: a promise kept on its day not counting as showing up.
  it("settles a day you kept a promise as showed up", async () => {
    const basketball = await promiseOn(THU);
    await call(a, "POST", `/v1/bubbles/${basketball}/done`, { actionId: randomUUID() });
    expect(await settle(a, THU_ENDS)).toEqual([{ day: THU, result: "showed_up", pips: [] }]);
  });

  // "At 3 AM, open things wait for the check-in"; "days settle in date order"; "a day nobody comes back for settles
  // itself the same way after 7 days". Break: the promise broken at 3 AM, Friday settled before Thursday, or a day
  // waiting forever.
  it("holds yesterday's open promise for the check-in, then settles it as broken after 7 days", async () => {
    const basketball = await promiseOn(THU);
    expect(await settle(a, at("2026-12-12T09:00:00Z"))).toEqual([]);
    expect(await memberOf(basketball)).toMatchObject({ state: "open" });
    expect(await settle(a, at("2026-12-18T01:59:00Z"))).toEqual([]);
    const days = await settle(a, SEVEN_DAYS_ON);
    expect(days.map((d) => `${d.day} ${d.result}`)).toEqual([
      "2026-12-10 missed",
      ...["11", "12", "13", "14", "15", "16", "17"].map((d) => `2026-12-${d} quiet`),
    ]);
    expect(await memberOf(basketball)).toMatchObject({ state: "missed" });
    expect((await settled(a))[0]?.left_open).toEqual([{ title: "Basketball", how: "unanswered" }]);
    const by = await pool.query("select day::text as day, settled_by from check_in_days where user_id = $1", [a.id]);
    expect(by.rows).toEqual([{ day: THU, settled_by: "unvisited" }]);
  });

  // "a just-in-time or birthday nudge is gone, and a rhythm nudge stays on Today, overdue". Break: a rhythm nudge
  // closed as gone, or a just-in-time one left open.
  it("lets a just-in-time nudge go and moves a rhythm nudge to today when the day closes", async () => {
    const playlist = await nudge("just_in_time", THU);
    const rhythm = await nudge("rhythm", THU);
    await settle(a, SEVEN_DAYS_ON);
    expect(await memberOf(playlist)).toEqual({ state: "expired", day: THU });
    expect(await memberOf(rhythm)).toEqual({ state: "open", day: "2026-12-18" });
    expect((await settled(a))[0]).toMatchObject({ day: THU, result: "missed" });
  });

  // "Promises to yourself … never stop a day clearing" and close as they stand. Break: a run with no friend making
  // the day wait, or never closing.
  it("doesn't hold a day for a promise to yourself, which closes as it stands after 7 days", async () => {
    const run = await promiseOn(THU, []);
    expect(await settle(a, THU_ENDS)).toEqual([{ day: THU, result: "quiet", pips: [] }]);
    expect(await memberOf(run)).toMatchObject({ state: "open" });
    await settle(a, SEVEN_DAYS_ON);
    expect(await memberOf(run)).toMatchObject({ state: "missed" });
    expect(await settled(a)).toContainEqual({ day: THU, result: "quiet", left_open: [] });
  });

  // "Never miss twice": the second miss in a row ends the streak, kept for the lost sheet. Break: one miss ending it,
  // or the loss not written.
  it("records the streak lost on the second missed day in a row", async () => {
    const thursday = await promiseOn(THU);
    await call(a, "POST", `/v1/bubbles/${thursday}/done`, { actionId: randomUUID() });
    await promiseOn("2026-12-11");
    await promiseOn("2026-12-12");
    expect(await settle(a, THU_ENDS)).toEqual([{ day: THU, result: "showed_up", pips: [] }]);
    await settle(a, at("2026-12-19T02:00:00Z"));
    const lost = async () => (await pool.query<{ streak_lost: unknown }>("select streak_lost from users where id = $1", [a.id])).rows[0];
    expect(await lost()).toEqual({ streak_lost: null });
    await settle(a, at("2026-12-20T02:00:00Z"));
    expect(await lost()).toEqual({ streak_lost: { on: "2026-12-12", from: 1, best: 1 } });
  });

  // Break: settling one account's days settling another's.
  it("settles only your own days", async () => {
    const basketball = await promiseOn(THU);
    const b = await signedUp("Europe/Paris");
    await settle(b, SEVEN_DAYS_ON);
    expect(await memberOf(basketball)).toMatchObject({ state: "open" });
    expect(await settled(a)).toEqual([]);
  });
});
