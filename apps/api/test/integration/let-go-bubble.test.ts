import { randomUUID } from "node:crypto";
import pg from "pg";
import { afterAll, beforeAll, beforeEach, describe, expect, it } from "vitest";
import { testAccounts, type TestAccounts } from "../support/accounts.js";
import { promiseHelpers, type Signed } from "../support/promises.js";

// "Catch up with Mom" after Let it go (specs/008-stars-streak). Expected from the spec: a missed promise you let go of
// keeps her Drifting "until you catch up" (waiting 3), and Today asks you to. It puts the flame out that day, and the
// flame "starts again the next day nobody is late": the bubble itself is no new miss. Mom's next due day is Jan 23.
const pool = new pg.Pool({ connectionString: process.env.DATABASE_URL, max: 2 });
let accounts: TestAccounts;
const { call, signedUp, make } = promiseHelpers(() => accounts);
let a: Signed;
let mom: string;
let promise: string;

const at = (day: string) => {
  accounts.clock.now = new Date(`${day}T09:00:00Z`);
};
interface Bubble {
  id: string;
  kind: string;
  nudgeType: string | null;
  label: string;
  daysLate?: number;
  suggestion?: string;
  rerollsLeft?: number;
}
const board = async (): Promise<Bubble[]> =>
  (await call(a, "GET", "/v1/today")).json<{ days: { bubbles: (Bubble & { state: string })[] }[] }>().days[0]?.bubbles.filter((b) => b.state === "open") ?? [];
const catchUps = async (): Promise<Bubble[]> => (await board()).filter((b) => b.nudgeType === "rhythm");
const answer = async (path: string, payload: object = {}) => {
  const res = await call(a, "POST", path, { actionId: randomUUID(), ...payload });
  expect(res.statusCode, res.body).toBe(200);
  return res.json<{ changeId: string }>();
};
const letGo = () => answer(`/v1/bubbles/${promise}/let-go`);
const caughtUp = (day?: string) =>
  call(a, "POST", `/v1/friends/${mom}/caught-up`, { id: randomUUID(), countsAs: "call", ...(day === undefined ? {} : { day }) });
const idea = (text: string, day: string) =>
  pool.query(
    `with b as (insert into bubbles (kind, nudge_type, text, counts_as, day, written_by)
                values ('nudge', 'just_in_time', $3, 'text', $4, 'nudge') returning id)
     insert into bubble_members (bubble_id, user_id, friend_id) select id, $1, $2 from b`,
    [a.id, mom, text, day],
  );
const tag = async () => (await call(a, "GET", `/v1/friends/${mom}`)).json<{ standing: { tag: string } }>().standing.tag;

beforeAll(async () => {
  accounts = await testAccounts(pool);
});

beforeEach(async () => {
  at("2026-12-24");
  a = await signedUp("Europe/Paris");
  mom = (await call(a, "POST", "/v1/friends", { firstName: "Mom", rhythmDays: 30 })).json<{ id: string }>().id;
  await pool.query("update friends set created_at = '2026-12-24T08:00:00Z' where id = $1", [mom]);
  await caughtUp();
  promise = (await make(a, { friendIds: [mom], day: "2026-12-26", text: "Call Mom" })).json<{ id: string }>().id;
});

afterAll(async () => {
  accounts.clock.now = null;
  await accounts.app.close();
  await pool.end();
});

describe("Catch up with Mom, after you let go of a promise with her", () => {
  // Break: nothing on Today for her, though her tag says Drifting.
  it("is on Today the same day and the days after, once, as nobody's late day", async () => {
    at("2026-12-27");
    expect(await catchUps()).toEqual([]);
    await letGo();
    const [bubble, ...rest] = await catchUps();
    expect(rest).toEqual([]);
    expect(bubble).toMatchObject({ label: "Rhythm", rerollsLeft: 3 });
    expect(bubble).not.toHaveProperty("daysLate");
    expect(bubble?.suggestion).toBeTruthy();
    expect(await tag()).toBe("drifting");
    at("2026-12-30");
    expect((await catchUps()).map((b) => b.id)).toEqual([bubble?.id]);
  });

  // Break: the bubble counted as a miss of its own, or keeping the flame from starting again.
  it("adds no miss and leaves the flame alone", async () => {
    at("2026-12-27");
    await letGo();
    for (const day of ["2026-12-27", "2026-12-28", "2026-12-29"]) {
      at(day);
      await board();
    }
    const misses = await pool.query("select day::text, reason, ended_by from misses where user_id = $1", [a.id]);
    expect(misses.rows).toEqual([{ day: "2026-12-26", reason: "promise", ended_by: "let_go" }]);
    const flame = await pool.query<{ row: string }>(
      "select concat_ws(' ', day::text, change) as row from streak_days where user_id = $1 and day >= '2026-12-27' order by day",
      [a.id],
    );
    expect(flame.rows.map((r) => r.row)).toEqual(["2026-12-27 out", "2026-12-28 grew", "2026-12-29 grew"]);
  });

  // Break: only the promise's own sheet making it, and the check-in's Let it go forgetting it.
  it("comes from the check-in's Let it go too", async () => {
    at("2026-12-27");
    await answer("/v1/check-in/answers", { day: "2026-12-26", bubbleId: promise, friendId: mom, answer: "let_go" });
    expect(await catchUps()).toHaveLength(1);
  });

  // Break: any ended promise bringing it. Called off before its day is free, and Mom cancelling is no miss.
  it.each([
    ["called off before its day", "2026-12-25", () => answer(`/v1/bubbles/${promise}/call-off`)],
    ["cancelled by her", "2026-12-26", () => answer(`/v1/bubbles/${promise}/friend-cancelled`, { friendId: mom })],
  ])("isn't there when the promise was %s", async (_how, day, end) => {
    at(day);
    await end();
    at("2026-12-28");
    expect(await catchUps()).toEqual([]);
    expect(await tag()).toBe("caught_up");
  });

  // Break: Undo leaving it behind.
  it("goes with Undo", async () => {
    at("2026-12-27");
    const { changeId } = await letGo();
    expect(await catchUps()).toHaveLength(1);
    await answer(`/v1/bubbles/${promise}/undo`, { changeId });
    expect(await catchUps()).toEqual([]);
  });

  // Break: it staying after you did something for her, or a late answer about an earlier day leaving it.
  it("goes with anything you do for her", async () => {
    at("2026-12-27");
    await letGo();
    const bubble = (await catchUps())[0];
    await answer(`/v1/bubbles/${bubble?.id ?? ""}/done`, { countsAs: "call" });
    expect(await catchUps()).toEqual([]);
    expect(await tag()).toBe("caught_up");
    at("2026-12-28");
    expect(await catchUps()).toEqual([]);
  });

  // Nudge's idea is her bubble's small line, never one of its own. Break: catching up leaving the idea on Today, or Undo
  // losing it.
  it.each([
    ["the bubble", (id: string) => answer(`/v1/bubbles/${id}/done`, { countsAs: "call" }), (id: string) => `/v1/bubbles/${id}/undo`],
    ["We caught up", async () => (await caughtUp()).json<{ changeId: string }>(), null],
  ])("takes Nudge's idea for her with it, answered by %s", async (_how, catchUp, undo) => {
    at("2026-12-27");
    await letGo();
    const id = (await catchUps())[0]?.id ?? "";
    await idea("Ask how her knee is", "2026-12-27");
    expect(await board()).toMatchObject([{ id, suggestion: "Ask how her knee is" }]);
    const { changeId } = await catchUp(id);
    expect(await board()).toEqual([]);
    if (undo === null) return;
    await answer(undo(id), { changeId });
    expect(await board()).toMatchObject([{ id, suggestion: "Ask how her knee is" }]);
  });

  // Break: "Rhythm with Mom renewed" for someone with no rhythm, or dice that can't roll.
  it("is there for a friend with no rhythm, who has none to renew", async () => {
    await call(a, "PATCH", `/v1/friends/${mom}`, { rhythm: {} });
    at("2026-12-27");
    await letGo();
    const bubble = (await catchUps())[0];
    expect(bubble).toMatchObject({ label: "Rhythm" });
    expect(bubble?.rerollsLeft ?? null).toBeNull();
    const coffee = (await make(a, { friendIds: [mom], day: "2026-12-27", text: "Coffee" })).json<{ id: string }>().id;
    expect(await answer(`/v1/bubbles/${coffee}/done`)).toMatchObject({ rhythmRenewed: [] });
    expect(await catchUps()).toEqual([]);
  });

  // Break: two bubbles for her once her own due day comes, or the first never becoming late.
  it("is the due day's bubble once that comes", async () => {
    at("2026-12-27");
    await letGo();
    const id = (await catchUps())[0]?.id;
    at("2027-01-23");
    expect(await catchUps()).toMatchObject([{ id, label: "Rhythm · due today" }]);
    at("2027-01-24");
    expect(await catchUps()).toMatchObject([{ id, daysLate: 1 }]);
  });

  // Break: a promise with her standing in for a bubble that waits for something done, or its Undo leaving two.
  it("stays beside a promise made from it, and Undo leaves one", async () => {
    at("2026-12-27");
    await letGo();
    const id = (await catchUps())[0]?.id ?? "";
    const { changeId } = await answer(`/v1/bubbles/${id}/promise`, { day: "2026-12-29" });
    const other = await catchUps();
    expect(other).toHaveLength(1);
    expect(other[0]?.id).not.toBe(id);
    await answer(`/v1/bubbles/${id}/undo`, { changeId });
    expect((await catchUps()).map((b) => b.id)).toEqual([id]);
  });

  // Break: a break clearing it, or showing it all the same ("Taking a break hides it").
  it("is hidden on a break and back after it", async () => {
    at("2026-12-27");
    await letGo();
    const id = (await catchUps())[0]?.id;
    const started = await call(a, "PUT", `/v1/friends/${mom}/break`, { until: "2026-12-30" });
    expect(started.statusCode, started.body).toBeLessThan(300);
    expect(await catchUps()).toEqual([]);
    at("2026-12-30");
    expect((await catchUps()).map((b) => b.id)).toEqual([id]);
  });

  // Break: the rhythm changed under it closing it or dating it on the new due day.
  it("stays when her rhythm changes", async () => {
    at("2026-12-27");
    await letGo();
    await board();
    await call(a, "PATCH", `/v1/friends/${mom}`, { rhythm: { days: 14 } });
    expect(await catchUps()).toMatchObject([{ label: "Rhythm" }]);
  });
});
