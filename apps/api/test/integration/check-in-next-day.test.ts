import { randomUUID } from "node:crypto";
import pg from "pg";
import { afterAll, beforeAll, beforeEach, describe, expect, it } from "vitest";
import { checkInStore } from "../../src/modules/checkin/store.js";
import { testAccounts, type TestAccounts } from "../support/accounts.js";

// Next day and the check-in ("Next day counts as 24 hours passing", nudge-rebuild-spec F7), end to end on staging's routes with the clock faked. The real day is Sat Dec 12 2026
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
const asked = async () =>
  (await call("GET", "/v1/check-in"))
    .json<{ questions: { bubbleId: string; kind: string; day: string }[] }>()
    .questions.map(({ bubbleId, kind, day }) => ({ bubbleId, kind, day }));
const flame = async () => (await call("GET", "/v1/today")).json<{ streak: object }>().streak;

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
});

afterAll(async () => {
  await staging.app.close();
  await pool.end();
});

describe("Next day and the check-in", () => {
  // Each Next day is a day passing (specs/008-stars-streak, "The check-in"): Saturday's open promise and Noah's nudge stay
  // on Today, a birthday nudge is gone, and Noah's due day is asked about the day after it, on Monday. Nothing closes.
  // Dinner is with Priya, so it doesn't stand in for Noah's nudge. Break: anything vanishing,
  // or a day the app is shown on the real clock instead of the pretend one.
  it("keeps what's late on Today and asks about it", async () => {
    const priya = (await call("POST", "/v1/friends", { firstName: "Priya" })).json<{ id: string }>().id;
    const dinner = (await call("POST", "/v1/bubbles", { id: randomUUID(), text: "Dinner", countsAs: "meet_up", day: "2026-12-12", friendIds: [priya] })).json<{ id: string }>().id;
    const birthday = await nudge("birthday", "Plan something special");
    const playlist = await nudge("rhythm", "Send that playlist");
    // Noah is due on Sunday, when his nudge comes.
    expect((await onToday()).sort()).toEqual([dinner, birthday].sort());

    expect((await call("POST", "/v1/debug/next-day")).json()).toEqual({ today: "2026-12-13" });
    expect((await onToday()).sort()).toEqual([dinner, playlist].sort());
    expect(await stateOf(birthday)).toEqual({ state: "expired", day: "2026-12-12" });
    expect(await asked()).toEqual([{ bubbleId: dinner, kind: "promise", day: "2026-12-12" }]);

    expect((await call("POST", "/v1/debug/next-day")).json()).toEqual({ today: "2026-12-14" });
    expect((await onToday()).sort()).toEqual([dinner, playlist].sort());
    expect(await asked()).toEqual([
      { bubbleId: dinner, kind: "promise", day: "2026-12-12" },
      { bubbleId: playlist, kind: "due_day", day: "2026-12-13" },
    ]);
    // It goes 6 days after Saturday, at 3 AM on Dec 19 on the pretend calendar: 2 days sooner on the real clock.
    const old = (await call("GET", "/v1/check-in")).json<{ days: { closesAt: string }[] }>();
    expect(old.days[0]?.closesAt).toBe("2026-12-17T08:00:00.000Z");
    expect((await call("POST", `/v1/bubbles/${playlist}/done`, { actionId: randomUUID() })).statusCode).toBe(200);
  });

  // Break: Start over leaving a flame or a miss behind, so the next test run starts already late.
  it("Start over clears the flame and the misses", async () => {
    await nudge("rhythm", "Send that playlist");
    for (let i = 0; i < 2; i++) await call("POST", "/v1/debug/next-day");
    expect(await flame()).toMatchObject({ late: [{ friendId: noah, daysLate: 1 }] });
    await call("POST", "/v1/debug/start-over");
    expect(await flame()).toMatchObject({ days: 0, flame: "none", late: [] });
  });

  // CodeRabbit on #366: the hourly job read days_ahead = 3, then Start over set it back to 0 before the job took the
  // lock. Break: the job settling today as if still 3 days ahead, which nothing can undo.
  it("settles with the pretend days as they are now, not as the job read them", async () => {
    const birthday = await nudge("birthday", "Plan something special");
    await checkInStore(pool, { pretendDays: true }).settleDue({ id: a.id, timeZone: "America/New_York", daysAhead: 3 }, SAT_3PM);
    expect(await stateOf(birthday)).toEqual({ state: "open", day: "2026-12-12" });
  });

  // Break: an earlier day's birthday nudge answered from Today after it has gone.
  it("refuses Skip and Did it on a birthday nudge from the day before", async () => {
    const birthday = await nudge("birthday", "Plan something special");
    await call("POST", "/v1/debug/next-day");
    expect((await call("POST", `/v1/bubbles/${birthday}/skip`, { actionId: randomUUID() })).json()).toEqual({ error: "not_open" });
    expect((await call("POST", `/v1/bubbles/${birthday}/done`, { actionId: randomUUID() })).statusCode).toBe(409);
  });
});
