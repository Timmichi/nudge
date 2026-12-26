import { randomUUID } from "node:crypto";
import pg from "pg";
import { afterAll, beforeAll, beforeEach, describe, expect, it } from "vitest";
import { checkInStore } from "../../src/modules/checkin/store.js";
import { testAccounts, type TestAccounts } from "../support/accounts.js";

// What waits for the check-in, and Next day moving its clocks (nudge-rebuild-spec F7 "Settling a day"; "Next day
// counts as 24 hours passing"), end to end on staging's routes with the clock faked. The real day is Sat Dec 12 2026
// in New York (it ends at 3 AM Sunday, 08:00 UTC). Noah is weekly, added Sun Dec 6, so his rhythm is due Sun Dec 13.
const pool = new pg.Pool({ connectionString: process.env.DATABASE_URL, max: 2 });
let staging: TestAccounts;
const SAT_3PM = new Date("2026-12-12T20:00:00Z");
const SAT_2AM = new Date("2026-12-12T07:00:00Z");
let a: { id: string; authorization: string };
let noah: string;

const call = (method: "GET" | "POST" | "PUT", url: string, payload?: object) =>
  staging.app.inject({ method, url, headers: { authorization: a.authorization }, ...(payload ? { payload } : {}) });
// A nudge the job made for Saturday at 2 AM, before the day started.
async function nudge(nudgeType: "rhythm" | "birthday", text: string): Promise<string> {
  const made = await pool.query<{ id: string }>(
    `insert into bubbles (kind, nudge_type, text, counts_as, day, due_on, created_at, written_by)
     values ('nudge', $1, $2, 'text', '2026-12-12', $3, $4, 'nudge') returning id`,
    [nudgeType, text, nudgeType === "rhythm" ? "2026-12-13" : null, SAT_2AM],
  );
  const id = made.rows[0]?.id ?? "";
  await pool.query("insert into bubble_members (bubble_id, user_id, friend_id, nudge_key) values ($1, $2, $3, $4)", [
    id,
    a.id,
    noah,
    nudgeType === "rhythm" ? `rhythm:${noah}` : null,
  ]);
  return id;
}
const onToday = async () =>
  ((await call("GET", "/v1/today")).json<{ days: { bubbles: { id: string }[] }[] }>().days[0]?.bubbles ?? []).map((b) => b.id);
const stateOf = async (id: string) =>
  (await pool.query<{ state: string; day: string }>(
    "select p.state, b.day::text as day from bubble_members p join bubbles b on b.id = p.bubble_id where b.id = $1",
    [id],
  )).rows[0];
const pipReasons = async (friendId = noah) =>
  (await pool.query<{ reason: string }>("select reason from pip_changes where friend_id = $1 order by at, created_at", [friendId])).rows.map(
    (r) => r.reason,
  );

beforeAll(async () => {
  staging = await testAccounts(pool, { stagingRoutes: true });
});

beforeEach(async () => {
  staging.clock.now = SAT_3PM;
  a = await staging.account();
  await call("PUT", "/v1/me", { timeZone: "America/New_York" });
  await pool.query("update users set created_at = '2026-12-06T17:00:00Z' where id = $1", [a.id]);
  const friend = await pool.query<{ id: string }>(
    `insert into friends (user_id, name, first_name, rhythm_days, created_at)
     values ($1, 'Noah', 'Noah', 7, '2026-12-06T17:00:00Z') returning id`,
    [a.id],
  );
  noah = friend.rows[0]?.id ?? "";
  await pool.query(
    "insert into pip_changes (user_id, friend_id, to_pips, reason, at) values ($1, $2, 3, 'new_friend', '2026-12-06T17:00:00Z')",
    [a.id, noah],
  );
});

afterAll(async () => {
  await staging.app.close();
  await pool.end();
});

describe("Next day and the check-in", () => {
  // Tim's +7 test: a broken promise made up with Pick a new day gives the pip back, its 7 days counted on Next day's
  // calendar (CodeRabbit on #373). Priya has no rhythm, so only the promise moves her pips. Break: the make-up dated by
  // the real clock, a week before the day it was picked on, so it falls outside its 7 days and she stays a pip down.
  it("gives the pip back for a make-up kept within 7 days, seven Next days on", async () => {
    const added = await pool.query<{ id: string }>(
      `insert into friends (user_id, name, first_name, created_at) values ($1, 'Priya', 'Priya', '2026-12-06T17:00:00Z')
       returning id`,
      [a.id],
    );
    const priya = added.rows[0]?.id ?? "";
    await pool.query(
      "insert into pip_changes (user_id, friend_id, to_pips, reason, at) values ($1, $2, 3, 'new_friend', '2026-12-06T17:00:00Z')",
      [a.id, priya],
    );
    for (let i = 0; i < 7; i++) await call("POST", "/v1/debug/next-day");
    const dinner = (await call("POST", "/v1/bubbles", { id: randomUUID(), text: "Dinner", countsAs: "meet_up", day: "2026-12-19", friendIds: [priya] })).json<{ id: string }>().id;
    await call("POST", `/v1/bubbles/${dinner}/call-off`, { actionId: randomUUID(), countsAsBroken: true });
    const makeUp = randomUUID();
    expect((await call("POST", `/v1/bubbles/${dinner}/new-day`, { id: makeUp, day: "2026-12-21" })).statusCode).toBe(201);
    await call("POST", "/v1/debug/next-day");
    expect((await call("POST", "/v1/debug/next-day")).json()).toEqual({ today: "2026-12-21" });
    await call("POST", `/v1/bubbles/${makeUp}/done`, { actionId: randomUUID() });
    await call("POST", "/v1/debug/next-day");
    await call("GET", "/v1/check-in");
    expect((await pool.query("select pips from friends where id = $1", [priya])).rows).toEqual([{ pips: 3 }]);
  });

  // The other side: seven Next days from Sun Dec 6 is Sun Dec 13, and Mon Dec 21 is 8 days on, beyond the tiles, so no
  // pip back. Break: the real day it was made (a week earlier on Next day's calendar) letting it count.
  it("gives no pip back for a make-up beyond 7 days, seven Next days on", async () => {
    staging.clock.now = new Date("2026-12-06T18:00:00Z");
    const added = await pool.query<{ id: string }>(
      `insert into friends (user_id, name, first_name, created_at) values ($1, 'Priya', 'Priya', '2026-12-06T17:00:00Z')
       returning id`,
      [a.id],
    );
    const priya = added.rows[0]?.id ?? "";
    await pool.query(
      "insert into pip_changes (user_id, friend_id, to_pips, reason, at) values ($1, $2, 3, 'new_friend', '2026-12-06T17:00:00Z')",
      [a.id, priya],
    );
    for (let i = 0; i < 7; i++) await call("POST", "/v1/debug/next-day");
    const dinner = (await call("POST", "/v1/bubbles", { id: randomUUID(), text: "Dinner", countsAs: "meet_up", day: "2026-12-13", friendIds: [priya] })).json<{ id: string }>().id;
    await call("POST", `/v1/bubbles/${dinner}/call-off`, { actionId: randomUUID(), countsAsBroken: true });
    const later = randomUUID();
    expect((await call("POST", `/v1/bubbles/${dinner}/new-day`, { id: later, day: "2026-12-21" })).statusCode).toBe(201);
    await call("POST", `/v1/bubbles/${later}/done`, { actionId: randomUUID() });
    await call("POST", "/v1/debug/next-day");
    await call("GET", "/v1/check-in");
    expect((await pool.query("select pips from friends where id = $1", [priya])).rows).toEqual([{ pips: 2 }]);
  });

  // Tim's test (2026-12-15): yesterday's open promise, a birthday nudge from an earlier day and a rhythm nudge all land
  // in the check-in, not on Today; when it closes the promise is broken, the birthday nudge gone, and the rhythm nudge
  // back on Today, overdue, its pip taken when its day settles. Break: anything vanishing, or a nudge left on Today.
  // Dinner is with Priya: a promise with Noah would hide his rhythm nudge (specs/006-nudges).
  it("puts yesterday's open things in the check-in, then settles them as they stand a day later", async () => {
    const added = await pool.query<{ id: string }>(
      `insert into friends (user_id, name, first_name, created_at) values ($1, 'Priya', 'Priya', '2026-12-06T17:00:00Z')
       returning id`,
      [a.id],
    );
    const priya = added.rows[0]?.id ?? "";
    await pool.query(
      "insert into pip_changes (user_id, friend_id, to_pips, reason, at) values ($1, $2, 3, 'new_friend', '2026-12-06T17:00:00Z')",
      [a.id, priya],
    );
    const dinner = (await call("POST", "/v1/bubbles", { id: randomUUID(), text: "Dinner", countsAs: "meet_up", day: "2026-12-12", friendIds: [priya] })).json<{ id: string }>().id;
    const birthday = await nudge("birthday", "Plan something special");
    const playlist = await nudge("rhythm", "Send that playlist");
    expect(await onToday()).toEqual(expect.arrayContaining([dinner, birthday, playlist]));

    expect((await call("POST", "/v1/debug/next-day")).json()).toEqual({ today: "2026-12-13" });
    expect((await onToday()).sort()).toEqual([dinner, playlist].sort());
    const waiting = (await call("GET", "/v1/check-in")).json<{ days: { day: string; closesAt: string; rows: { bubbleId: string; kind: string }[] }[] }>();
    expect(waiting.days.map((d) => d.day)).toEqual(["2026-12-12"]);
    // Shown now (on the real clock), so it closes 12 hours from now.
    expect(waiting.days[0]?.closesAt).toBe("2026-12-13T08:00:00.000Z");
    expect(waiting.days[0]?.rows.map((r) => `${r.bubbleId} ${r.kind}`).sort()).toEqual(
      [`${dinner} promise`, `${birthday} birthday`, `${playlist} rhythm`].sort(),
    );

    expect((await call("POST", "/v1/debug/next-day")).json()).toEqual({ today: "2026-12-14" });
    expect((await call("GET", "/v1/check-in")).json()).toMatchObject({ days: [] });
    expect(await stateOf(dinner)).toEqual({ state: "missed", day: "2026-12-12" });
    expect(await stateOf(birthday)).toEqual({ state: "expired", day: "2026-12-12" });
    expect(await stateOf(playlist)).toEqual({ state: "open", day: "2026-12-14" });
    expect(await onToday()).toEqual([playlist]);
    // Saturday: the broken dinner with Priya. Sunday: the day Noah's rhythm ran out.
    expect(await pipReasons(priya)).toEqual(["new_friend", "broken_promise"]);
    expect(await pipReasons()).toEqual(["new_friend", "rhythm_ran_out"]);
    const days = await pool.query("select day::text as day, result from settled_days where user_id = $1 and day >= '2026-12-12' order by day", [a.id]);
    expect(days.rows).toEqual([
      { day: "2026-12-12", result: "missed" },
      { day: "2026-12-13", result: "quiet" },
    ]);

    // Overdue now: the same bubble on Today every day, never in a check-in again, and Did it still works on it ("the
    // streak is hit once, on the due day", F5). Break: it leaving Today each night for the check-in.
    expect((await call("POST", "/v1/debug/next-day")).json()).toEqual({ today: "2026-12-15" });
    expect(await onToday()).toEqual([playlist]);
    expect((await call("GET", "/v1/check-in")).json()).toMatchObject({ days: [] });
    const settledMonday = await pool.query("select result from settled_days where user_id = $1 and day = '2026-12-14'", [a.id]);
    expect(settledMonday.rows).toEqual([{ result: "quiet" }]);
    expect((await call("POST", `/v1/bubbles/${playlist}/done`, { actionId: randomUUID() })).statusCode).toBe(200);
  });

  // Break: Start over leaving settled days, pips or check-in clocks behind, so the next test run starts already missed.
  it("Start over clears settled days, check-in clocks, pip changes and the streak", async () => {
    await call("POST", "/v1/bubbles", { id: randomUUID(), text: "Dinner", countsAs: "meet_up", day: "2026-12-12", friendIds: [noah] });
    await call("POST", "/v1/debug/next-day");
    await call("GET", "/v1/check-in");
    await call("POST", "/v1/debug/next-day");
    expect(await pipReasons()).not.toEqual(["new_friend"]);
    await call("POST", "/v1/debug/start-over");
    expect(await pipReasons()).toEqual(["new_friend"]);
    const left = await pool.query(
      `select (select count(*) from settled_days where user_id = $1)::int as settled,
              (select count(*) from check_in_days where user_id = $1)::int as clocks,
              (select pips from friends where id = $2) as pips,
              (select streak_lost from users where id = $1) as lost`,
      [a.id, noah],
    );
    expect(left.rows).toEqual([{ settled: 0, clocks: 0, pips: 3, lost: null }]);
  });

  // CodeRabbit on #366: the hourly job read days_ahead = 3, then Start over set it back to 0 before the job took the
  // lock. Break: the job settling today and the next two days as if still 3 days ahead, which nothing can undo.
  it("settles with the pretend days as they are now, not as the job read them", async () => {
    await checkInStore(pool, { pretendDays: true }).settleDue({ id: a.id, timeZone: "America/New_York", daysAhead: 3 }, SAT_3PM);
    const days = await pool.query("select day::text as day from settled_days where user_id = $1 and day >= '2026-12-12'", [a.id]);
    expect(days.rows).toEqual([]);
  });

  // Break: an earlier day's nudge answered from Today after it went to the check-in.
  it("refuses Skip and Did it on a nudge waiting in the check-in", async () => {
    const birthday = await nudge("birthday", "Plan something special");
    await call("POST", "/v1/debug/next-day");
    expect((await call("POST", `/v1/bubbles/${birthday}/skip`, { actionId: randomUUID() })).json()).toEqual({ error: "not_open" });
    expect((await call("POST", `/v1/bubbles/${birthday}/done`, { actionId: randomUUID() })).json()).toEqual({ error: "in_check_in" });
  });
});
