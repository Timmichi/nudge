import pg from "pg";
import { afterAll, beforeAll, beforeEach, describe, expect, it } from "vitest";
import { testAccounts, type TestAccounts } from "../support/accounts.js";

// Taking a break from a friend, end to end (specs/003-friends, "Taking a break from a friend"): never overdue while
// it lasts, folded at the bottom of the list, kept in the history, and the rhythm counts again from the day it ends.
// Sunday 6 December 2026, 10 am in Paris, unless a test moves the clock.
const pool = new pg.Pool({ connectionString: process.env.DATABASE_URL, max: 2 });
let accounts: TestAccounts;

beforeAll(async () => {
  accounts = await testAccounts(pool);
});

beforeEach(() => {
  accounts.clock.now = new Date("2026-12-06T09:00:00Z");
});

afterAll(async () => {
  accounts.clock.now = null;
  await accounts.app.close();
  await pool.end();
});

type Friend = { id: string; onBreak: { since: string; until: string | null } | null; status: string };

// Weekly with Sam, last caught up in October: badly overdue before any break.
async function signedUpWithSam(): Promise<{ authorization: string; sam: Friend }> {
  const account = await accounts.account();
  const headers = { authorization: account.authorization };
  await accounts.app.inject({ method: "PUT", url: "/v1/me", headers, payload: { timeZone: "Europe/Paris" } });
  const res = await accounts.app.inject({
    method: "POST",
    url: "/v1/friends",
    headers,
    payload: { firstName: "Sam", rhythmDays: 7 },
  });
  const sam = res.json<Friend>();
  // Added before that (the clock starts at the later of the two); the database's own clock isn't the test's.
  await pool.query("update friends set last_caught_up_on = '2026-10-01', created_at = '2026-09-01T12:00:00Z' where id = $1", [
    sam.id,
  ]);
  return { authorization: account.authorization, sam };
}
// PUT /break with { until } (left out: "Until I'm ready") takes a break; null here means DELETE /break, ending it.
const takeBreak = (authorization: string, id: string, onBreak: { until: string | null } | null) =>
  onBreak === null
    ? accounts.app.inject({ method: "DELETE", url: `/v1/friends/${id}/break`, headers: { authorization } })
    : accounts.app.inject({
        method: "PUT",
        url: `/v1/friends/${id}/break`,
        headers: { authorization },
        payload: onBreak.until === null ? {} : { until: onBreak.until },
      });
const get = async (authorization: string, id: string) =>
  (await accounts.app.inject({ method: "GET", url: `/v1/friends/${id}`, headers: { authorization } })).json<Friend>();
const history = async (friendId: string) =>
  (
    await pool.query<{ kind: string; to_value: string | null }>(
      "select kind, to_value from friend_changes where friend_id = $1 order by at, created_at",
      [friendId],
    )
  ).rows;

describe("taking a break", () => {
  it("stops the friend being overdue, puts them last on the list, and keeps it in the history", async () => {
    const a = await signedUpWithSam();
    const res = await takeBreak(a.authorization, a.sam.id, { until: "2027-01-05" });
    expect(res.statusCode).toBe(200);
    expect(res.json()).toMatchObject({
      onBreak: { since: "2026-12-06", until: "2027-01-05" },
      status: "Taking a break until Jan 5",
    });
    expect(await history(a.sam.id)).toEqual([{ kind: "break_started", to_value: "2027-01-05" }]);

    const list = await accounts.app.inject({ method: "GET", url: "/v1/friends", headers: { authorization: a.authorization } });
    const groups = list.json<{ groups: { group: string; friends: { id: string }[] }[] }>().groups;
    expect(groups.map((g) => [g.group, g.friends.map((f) => f.id)])).toEqual([
      ["needs_you", []],
      ["this_week", []],
      ["everyone_else", []],
      ["taking_a_break", [a.sam.id]],
    ]);
  });

  // Break: counting from the last catch-up after a break, so Sam is back already 9 weeks overdue.
  it("ends by hand today, and the rhythm counts again from today", async () => {
    const a = await signedUpWithSam();
    await takeBreak(a.authorization, a.sam.id, { until: null });
    expect(await get(a.authorization, a.sam.id)).toMatchObject({ onBreak: { until: null }, status: "Taking a break" });

    const ended = await takeBreak(a.authorization, a.sam.id, null);
    expect(ended.json()).toMatchObject({ onBreak: null, status: "Rhythm due Dec 13" });
    expect(await history(a.sam.id)).toEqual([
      { kind: "break_started", to_value: null },
      { kind: "break_ended", to_value: "2026-12-06" },
    ]);
  });

  it("ends by itself on the day it was until", async () => {
    const a = await signedUpWithSam();
    await takeBreak(a.authorization, a.sam.id, { until: "2026-12-10" });
    // Saturday the 12th: back since Thursday the 10th, so weekly is due Thursday the 17th.
    accounts.clock.now = new Date("2026-12-12T09:00:00Z");
    expect(await get(a.authorization, a.sam.id)).toMatchObject({ onBreak: null, status: "Rhythm due Thu" });
  });

  it("keeps its start when the end changes, and logs the move", async () => {
    const a = await signedUpWithSam();
    await takeBreak(a.authorization, a.sam.id, { until: "2026-12-20" });
    accounts.clock.now = new Date("2026-12-08T09:00:00Z");
    const longer = await takeBreak(a.authorization, a.sam.id, { until: "2027-01-10" });
    expect(longer.json()).toMatchObject({ onBreak: { since: "2026-12-06", until: "2027-01-10" } });
    expect(await history(a.sam.id)).toEqual([
      { kind: "break_started", to_value: "2026-12-20" },
      { kind: "break_moved", to_value: "2027-01-10" },
    ]);
  });

  it.each([
    ["today", "2026-12-06"],
    ["a day gone", "2026-12-01"],
  ])("refuses a break until %s, and changes nothing", async (_case, until) => {
    const a = await signedUpWithSam();
    const res = await takeBreak(a.authorization, a.sam.id, { until });
    expect(res.statusCode).toBe(400);
    expect(res.json()).toEqual({ error: "bad_break" });
    expect(await get(a.authorization, a.sam.id)).toMatchObject({ onBreak: null });
    expect(await history(a.sam.id)).toEqual([]);
  });

  // Break: ending a break on a local date before its start, which the database refuses, so the break can't end.
  it("ends a break started today after the account moves to where it's still yesterday", async () => {
    // 00:30 on Sunday 6 December in Paris: the break starts on the 6th.
    accounts.clock.now = new Date("2026-12-05T23:30:00Z");
    const a = await signedUpWithSam();
    await takeBreak(a.authorization, a.sam.id, { until: null });
    // In New York it's still Saturday the 5th.
    const headers = { authorization: a.authorization };
    await accounts.app.inject({ method: "PUT", url: "/v1/me", headers, payload: { timeZone: "America/New_York" } });
    const ended = await takeBreak(a.authorization, a.sam.id, null);
    expect(ended.statusCode).toBe(200);
    expect(ended.json()).toMatchObject({ onBreak: null });
    expect((await history(a.sam.id)).at(-1)).toEqual({ kind: "break_ended", to_value: "2026-12-05" });
  });

  // Break: moving the end to a day before the stored start, which the database refuses (a 500, break unchanged).
  it("moves the end of a break after the account moves two days back", async () => {
    // Monday 7 December in Kiritimati (UTC+14): the break starts on the 7th.
    accounts.clock.now = new Date("2026-12-06T11:00:00Z");
    const a = await signedUpWithSam();
    await pool.query("update users set time_zone = 'Pacific/Kiritimati' where id = (select user_id from friends where id = $1)", [a.sam.id]);
    await takeBreak(a.authorization, a.sam.id, { until: null });
    // At UTC-12 it's still Saturday the 5th; back on Sunday the 6th.
    await pool.query("update users set time_zone = 'Etc/GMT+12' where id = (select user_id from friends where id = $1)", [a.sam.id]);
    const moved = await takeBreak(a.authorization, a.sam.id, { until: "2026-12-06" });
    expect(moved.statusCode).toBe(200);
    expect(moved.json()).toMatchObject({ onBreak: { since: "2026-12-05", until: "2026-12-06" } });
  });

  it("does nothing when ending a break that isn't on", async () => {
    const a = await signedUpWithSam();
    expect((await takeBreak(a.authorization, a.sam.id, null)).statusCode).toBe(200);
    expect(await history(a.sam.id)).toEqual([]);
  });
});
