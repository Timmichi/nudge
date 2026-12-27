import { randomUUID } from "node:crypto";
import pg from "pg";
import { afterAll, beforeAll, beforeEach, describe, expect, it } from "vitest";
import { checkInStore } from "../../src/modules/checkin/store.js";
import { testAccounts, type TestAccounts } from "../support/accounts.js";
import { promiseHelpers, type Signed } from "../support/promises.js";

// What a passed day leaves behind (specs/008-stars-streak "The check-in", "Tables"), end to end on the real database with
// the clock faked. In Paris, Thursday Dec 10 2026 ends at 3 AM Friday (02:00 UTC). A question goes after 6 days: one
// about Thursday is still asked on Wed Dec 16, and the miss is final from 3 AM on Thu Dec 17.
const pool = new pg.Pool({ connectionString: process.env.DATABASE_URL, max: 2 });
const store = checkInStore(pool);
let accounts: TestAccounts;
const { call, signedUp, friend, make } = promiseHelpers(() => accounts);
const at = (iso: string) => new Date(iso);
const THU = "2026-12-10";
const THU_ENDS = at("2026-12-11T02:00:00Z");
const SIX_DAYS_ON = at("2026-12-17T02:00:00Z");
const justBefore = (moment: Date) => new Date(moment.getTime() - 1000);

let a: Signed;
let sam: string;

const settle = (who: Signed, now: Date) => store.settleDue({ id: who.id, timeZone: "Europe/Paris", daysAhead: 0 }, now);
const stateOf = async (bubbleId: string) =>
  (await pool.query<{ state: string }>("select state from bubble_members where bubble_id = $1", [bubbleId])).rows.map((r) => r.state);
const promiseOn = async (day: string, friendIds: string[] = [sam]) =>
  (await make(a, { day, friendIds })).json<{ id: string }>().id;
async function nudge(nudgeType: "birthday" | "just_in_time", day: string): Promise<string> {
  const made = await pool.query<{ id: string }>(
    "insert into bubbles (kind, nudge_type, text, counts_as, day) values ('nudge', $1, 'Send that playlist', 'text', $2) returning id",
    [nudgeType, day],
  );
  const id = made.rows[0]?.id ?? "";
  await pool.query("insert into bubble_members (bubble_id, user_id, friend_id) values ($1, $2, $3)", [id, a.id, sam]);
  return id;
}
const today = async () =>
  (await call(a, "GET", "/v1/today")).json<{
    toAnswer: { count: number };
    toSettle: { count: number; closesAt: null } | null;
    streak: { days: number; flame: string };
    days: { bubbles: { id: string; daysLate?: number }[] }[];
  }>();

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

describe("a day that has passed", () => {
  // "Just-in-time or birthday nudge: floats off at 3 AM", never asked about. Break: it goes before the day is over, stays
  // for the check-in, or costs the flame.
  it.each(["just_in_time", "birthday"] as const)("lets a %s nudge go at 3 AM, at no cost", async (type) => {
    const id = await nudge(type, THU);
    await settle(a, justBefore(THU_ENDS));
    expect(await stateOf(id)).toEqual(["open"]);
    await settle(a, THU_ENDS);
    expect(await stateOf(id)).toEqual(["expired"]);
    accounts.clock.now = THU_ENDS;
    expect(await today()).toMatchObject({ toAnswer: { count: 0 }, toSettle: null });
    expect((await call(a, "GET", `/v1/friends/${sam}`)).json()).toMatchObject({ standing: { daysLate: 0 } });
  });

  // "After 6 days the miss is final and the question goes." Break: the promise called missed at 3 AM, or asked for good.
  it("keeps a promise open while it can be answered, then it's missed for good", async () => {
    const dinner = await promiseOn(THU);
    await settle(a, justBefore(SIX_DAYS_ON));
    expect(await stateOf(dinner)).toEqual(["open"]);
    accounts.clock.now = justBefore(SIX_DAYS_ON);
    const wednesday = await today();
    expect(wednesday.toAnswer).toEqual({ count: 1 });
    expect(wednesday.days[0]?.bubbles).toMatchObject([{ id: dinner, daysLate: 6 }]);
    await settle(a, SIX_DAYS_ON);
    expect(await stateOf(dinner)).toEqual(["missed"]);
    accounts.clock.now = SIX_DAYS_ON;
    const thursday = await today();
    expect(thursday.toAnswer).toEqual({ count: 0 });
    expect(thursday.days[0]?.bubbles).toEqual([]);
    expect((await call(a, "GET", "/v1/check-in")).json()).toEqual({ days: [], questions: [] });
  });

  // A friend in Recently deleted "is not counted", and bringing them back calls off what passed meanwhile (specs/003-friends).
  // Break: the promise missed while they're hidden, so Sam comes back days late with no question to answer.
  it("doesn't make a restored friend late for a promise that passed while they were deleted", async () => {
    const dinner = await promiseOn("2026-12-12");
    await call(a, "DELETE", `/v1/friends/${sam}`);
    accounts.clock.now = at("2026-12-20T09:00:00Z");
    await settle(a, accounts.clock.now);
    expect((await call(a, "POST", `/v1/friends/${sam}/restore`)).statusCode).toBe(200);
    expect(await stateOf(dinner)).toEqual(["cancelled"]);
    expect((await call(a, "GET", `/v1/friends/${sam}`)).json()).toMatchObject({ standing: { daysLate: 0 } });
  });

  // "Missed dates of one repeating promise share one question", and a promise with two friends is one bubble. Break: the
  // pill counting rows.
  it("counts questions, not rows, on Today", async () => {
    await promiseOn(THU, [sam, await friend(a, "Mia")]);
    const repeat = { every: "week", weekdays: [4, 5], startsOn: THU };
    const gym = { actionId: randomUUID(), makes: "promise", friendIds: [sam], text: "Gym", countsAs: "meet_up", repeat };
    expect((await call(a, "POST", "/v1/regulars", gym)).statusCode).toBe(201);
    accounts.clock.now = at("2026-12-12T10:00:00Z");
    expect(await today()).toMatchObject({ toAnswer: { count: 2 }, toSettle: { count: 2, closesAt: null } });
  });

  // Break: settling one account's days settling another's.
  it("settles only your own days", async () => {
    const b = await signedUp("Europe/Paris");
    const id = await nudge("birthday", THU);
    await settle(b, THU_ENDS);
    expect(await stateOf(id)).toEqual(["open"]);
  });
});
