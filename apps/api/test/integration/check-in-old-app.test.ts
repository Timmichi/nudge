import { randomUUID } from "node:crypto";
import pg from "pg";
import { afterAll, beforeAll, beforeEach, describe, expect, it } from "vitest";
import { testAccounts, type TestAccounts } from "../support/accounts.js";
import { dueBubble } from "../support/due-friend.js";
import { promiseHelpers, type Signed } from "../support/promises.js";

// The check-in as the app on TestFlight reads and answers it (specs/008-stars-streak "The API": its old words keep
// working until that build is out of use), with the new check-in's rules behind it. Leo was due Wed, Dec 30 and Dinner
// with Mia was promised for that Wednesday; now it's Thursday morning in Los Angeles.
const pool = new pg.Pool({ connectionString: process.env.DATABASE_URL, max: 2 });
let accounts: TestAccounts;
const { call, signedUp, friend, make } = promiseHelpers(() => accounts);
let a: Signed;
let leo: string;
let mia: string;
let dueLeo: string;
let dinner: string;

const WED = "2026-12-30";
const at = (day: string) => {
  accounts.clock.now = new Date(`${day}T10:00:00-08:00`);
};
const tap = (bubbleId: string, friendId: string, body: object) =>
  call(a, "POST", "/v1/check-in/answers", { actionId: randomUUID(), bubbleId, friendId, day: WED, ...body });
const days = async () => (await call(a, "GET", "/v1/check-in")).json<{ days: { rows: object[]; answered: object[] }[] }>().days;
const onToday = async () => {
  const { days: shown } = (await call(a, "GET", "/v1/today")).json<{ days: { bubbles: { id: string; daysLate?: number }[] }[] }>();
  return (shown[0]?.bubbles ?? []).map(({ id, daysLate }) => ({ id, daysLate }));
};
const stateOf = async (bubbleId: string) =>
  (await pool.query<{ state: string; done_on: string | null }>("select state, done_on::text as done_on from bubble_members where bubble_id = $1", [bubbleId])).rows;

beforeAll(async () => {
  accounts = await testAccounts(pool);
});

beforeEach(async () => {
  at("2026-12-28");
  a = await signedUp("America/Los_Angeles");
  leo = await friend(a, "Leo");
  mia = await friend(a, "Mia");
  dueLeo = await dueBubble(pool, a.id, leo, "2026-12-23", WED);
  dinner = (await make(a, { friendIds: [mia], day: WED, text: "Dinner" })).json<{ id: string }>().id;
  at("2026-12-31");
});

afterAll(async () => {
  accounts.clock.now = null;
  await accounts.app.close();
  await pool.end();
});

describe("the check-in on the TestFlight app", () => {
  // Break: a field the app needs missing or reshaped, so its check-in can't load. The questions go 6 days after
  // Wednesday, at 3 AM on Wed, Jan 6 (11:00 UTC).
  it("lists the same questions, with two answers each and no streak at risk", async () => {
    const [wednesday, ...rest] = await days();
    expect(rest).toEqual([]);
    expect(wednesday).toMatchObject({ day: WED, streakAtRisk: false, standing: "open", closesAt: "2027-01-06T11:00:00.000Z", answered: [] });
    expect(wednesday?.rows).toHaveLength(2);
    expect(wednesday?.rows).toEqual(
      expect.arrayContaining([
        expect.objectContaining({ bubbleId: dinner, friendId: mia, kind: "promise", required: true, answers: ["yes", "no"] }),
        expect.objectContaining({ bubbleId: dueLeo, friendId: leo, kind: "rhythm", required: true, answers: ["yes", "move_to_today"] }),
      ]),
    );
  });

  // Break: a plain No still breaking the promise, or the answer sent back in words the app can't read.
  it("takes No, and Move to today, as Not yet: both stay on Today, late, and aren't asked again", async () => {
    expect((await tap(dinner, mia, { answer: "no" })).json()).toMatchObject({ row: { answer: "no", after: null }, dayAnswered: false });
    const last = await tap(dueLeo, leo, { answer: "move_to_today" });
    expect(last.json()).toMatchObject({ row: { answer: "move_to_today" }, dayAnswered: true, standing: "quiet" });
    expect(await days()).toMatchObject([{ rows: [], answered: [{ after: null }, { after: null }] }]);
    at("2027-01-01");
    expect(await days()).toEqual([]);
    expect(await onToday()).toEqual(expect.arrayContaining([{ id: dinner, daysLate: 2 }, { id: dueLeo, daysLate: 2 }]));
    expect(await stateOf(dinner)).toEqual([{ state: "open", done_on: null }]);
  });

  it("takes a plain Yes", async () => {
    expect((await tap(dinner, mia, { answer: "yes" })).json()).toMatchObject({ row: { answer: "yes", after: null }, stars: { kind: 40, keptYourWord: 10 } });
    expect(await stateOf(dinner)).toEqual([{ state: "done", done_on: WED }]);
  });

  // Break: "Did it another day" left as a miss, or shown back as a plain Yes.
  it("takes No, then Did it another day, as a Yes on that day", async () => {
    const res = await tap(dinner, mia, { answer: "no", after: "another_day", doneOn: "2026-12-29" });
    expect(res.json()).toMatchObject({ row: { answer: "no", after: "another_day", doneOn: "2026-12-29" } });
    expect(await stateOf(dinner)).toEqual([{ state: "done", done_on: "2026-12-29" }]);
    expect((await days())[0]?.answered).toMatchObject([{ answer: "no", after: "another_day", doneOn: "2026-12-29" }]);
  });

  it("takes No, then Mia cancelled, as a cancel", async () => {
    const res = await tap(dinner, mia, { answer: "no", after: "friend_cancelled" });
    expect(res.json()).toMatchObject({ row: { answer: "no", after: "friend_cancelled" }, stars: { kind: 0 } });
    expect(await stateOf(dinner)).toEqual([{ state: "friend_cancelled", done_on: null }]);
  });

  // Break: an answer that's gone saved as something the person didn't say. The app shows "not waiting" and reads again.
  it.each([
    { answer: "skip" },
    { answer: "no", after: "new_day", newDay: "2027-01-02" },
    { answer: "no", after: "remind_me" },
  ])("politely refuses $answer $after, changing nothing", async (body) => {
    const res = await tap(dinner, mia, body);
    expect([res.statusCode, res.json()]).toEqual([409, { error: "not_waiting" }]);
    expect(await stateOf(dinner)).toEqual([{ state: "open", done_on: null }]);
  });

  it("politely refuses the old Submit, changing nothing", async () => {
    const answers = [{ bubbleId: dinner, friendId: mia, answer: "yes" }];
    const res = await call(a, "POST", "/v1/check-in", { actionId: randomUUID(), answers });
    expect([res.statusCode, res.json()]).toEqual([409, { error: "not_waiting" }]);
    expect(await stateOf(dinner)).toEqual([{ state: "open", done_on: null }]);
  });

  // Break: B answering or reading A's rows.
  it("never shows or answers someone else's", async () => {
    const b = await signedUp("America/Los_Angeles");
    expect((await call(b, "GET", "/v1/check-in")).json()).toEqual({ days: [], questions: [] });
    const body = { actionId: randomUUID(), bubbleId: dinner, friendId: mia, day: WED, answer: "no", after: "friend_cancelled" };
    expect((await call(b, "POST", "/v1/check-in/answers", body)).statusCode).toBe(409);
    expect(await stateOf(dinner)).toEqual([{ state: "open", done_on: null }]);
  });
});
