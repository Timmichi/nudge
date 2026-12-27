import { randomUUID } from "node:crypto";
import pg from "pg";
import { afterAll, beforeAll, beforeEach, describe, expect, it } from "vitest";
import { topUpDates } from "../../src/modules/regulars/dates.js";
import { testAccounts, type TestAccounts } from "../support/accounts.js";
import { promiseHelpers, type Signed } from "../support/promises.js";

// Each date of a repeating promise scores like a promise made by hand (specs/016-repeats, 6), on the real database. One
// account repeats "Gym with June, every Tue" from Mon Dec 14 2026; the other makes the same promise by hand each time the
// job makes a date, and both answer the same way. Expected scores are worked out by hand from specs/008-stars-streak: a
// Meet up is 40 stars, 10 more for Kept your word, 100 once for June, the first friend; June
// starts at 3 pips with a 14-day rhythm; New York days.
const pool = new pg.Pool({ connectionString: process.env.DATABASE_URL, max: 4 });
let accounts: TestAccounts;
const { call, signedUp, friend, make } = promiseHelpers(() => accounts);
const DEC_14 = new Date("2026-12-14T15:00:00Z");

interface Person {
  who: Signed;
  june: string;
}
let repeats: Person & { regular: string };
let byHand: Person;

beforeAll(async () => {
  accounts = await testAccounts(pool);
});
beforeEach(async () => {
  accounts.clock.now = DEC_14;
  const [a, b] = [await signedUp("America/New_York"), await signedUp("America/New_York")];
  const [juneOfA, juneOfB] = [await friend(a, "June"), await friend(b, "June")];
  // Made at the faked time: both accounts, both Junes and their first pips row.
  await pool.query("update users set created_at = $2 where id = any($1)", [[a.id, b.id], DEC_14]);
  await pool.query("update friends set created_at = $2 where user_id = any($1)", [[a.id, b.id], DEC_14]);
  await pool.query("update pip_changes set at = $2 where user_id = any($1)", [[a.id, b.id], DEC_14]);
  const repeat = { every: "week", weekdays: [2], startsOn: "2026-12-14" };
  const sent = { actionId: randomUUID(), makes: "promise", friendIds: [juneOfA], text: "Gym", countsAs: "meet_up", repeat };
  const made = await call(a, "POST", "/v1/regulars", sent);
  expect(made.statusCode).toBe(201);
  repeats = { who: a, june: juneOfA, regular: made.json<{ regular: { id: string } }>().regular.id };
  byHand = { who: b, june: juneOfB };
  await makeByHand("2026-12-15");
});
afterAll(async () => {
  await accounts.app.close();
  await pool.end();
});

const makeByHand = async (day: string): Promise<void> => {
  expect((await make(byHand.who, { text: "Gym", friendIds: [byHand.june], day })).statusCode).toBe(201);
};
const tenAm = (day: string) => {
  accounts.clock.now = new Date(`${day}T15:00:00Z`);
};
// A Tuesday starts: the job at 2:05 AM makes the next one, and at 10 AM the other account makes it by hand.
const tuesday = async (day: string, next: string): Promise<void> => {
  await topUpDates(pool, new Date(`${day}T07:05:00Z`), { pretendDays: false, onError: () => undefined });
  tenAm(day);
  await makeByHand(next);
};
const idOn = async ({ who }: Person, day: string): Promise<string> => {
  const { days } = (await call(who, "GET", "/v1/today")).json<{ days: { bubbles: { id: string; day: string }[] }[] }>();
  return days.flatMap((d) => d.bubbles).find((bubble) => bubble.day === day)?.id ?? "";
};
const keepBoth = async (day: string): Promise<void> => {
  for (const person of [repeats, byHand]) {
    const kept = await call(person.who, "POST", `/v1/bubbles/${await idOn(person, day)}/done`, { actionId: randomUUID() });
    expect(kept.json()).toMatchObject({ stars: { kind: 40, keptYourWord: 10, noneBecause: null } });
  }
};

interface Score {
  stars: number;
  streak: number;
  state: string;
  month: string[];
  pips: number;
  caughtUp: string | null;
  rhythmDue: string | null;
}
// Everything a promise scores, as the app reads it; `month` leaves the quiet days out.
const scoreOf = async ({ who, june }: Person): Promise<Score> => {
  const read = async <T>(url: string) => (await call(who, "GET", url)).json<T>();
  const today = await read<{ streak: { days: number; state: string }; stars: { total: number } }>("/v1/today");
  const sheet = await read<{ month: { day: string; result: string }[] }>("/v1/streak?month=2026-12");
  const friend = await read<{ pips: number; lastCaughtUpOn: string | null; rhythmDueOn: string | null }>(`/v1/friends/${june}`);
  return {
    stars: today.stars.total,
    streak: today.streak.days,
    state: today.streak.state,
    month: sheet.month.filter((day) => day.result !== "quiet").map((day) => `${day.day} ${day.result}`),
    pips: friend.pips,
    caughtUp: friend.lastCaughtUpOn,
    rhythmDue: friend.rhythmDueOn,
  };
};
const expectBoth = async (score: Score): Promise<void> => {
  expect({ repeats: await scoreOf(repeats), byHand: await scoreOf(byHand) }).toEqual({ repeats: score, byHand: score });
};

describe("a repeating promise's dates score like promises made by hand", () => {
  // Break: a kept date without its stars or a day of the streak, a skipped one costing something, or a broken one that
  // leaves June caught up.
  it("kept, skipped and broken", async () => {
    await tuesday("2026-12-15", "2026-12-22");
    await keepBoth("2026-12-15");
    tenAm("2026-12-16");
    const kept = { stars: 150, streak: 2, state: "going", month: ["2026-12-15 showed_up"], pips: 5, caughtUp: "2026-12-15", rhythmDue: "2026-12-29" };
    await expectBoth(kept);

    // Skipped on Monday, before its day: free.
    tenAm("2026-12-21");
    const skipped = await call(repeats.who, "POST", `/v1/regulars/${repeats.regular}/skip`, { actionId: randomUUID(), day: "2026-12-22" });
    expect(skipped.statusCode).toBe(200);
    const off = await call(byHand.who, "POST", `/v1/bubbles/${await idOn(byHand, "2026-12-22")}/call-off`, { actionId: randomUUID() });
    expect(off.statusCode).toBe(200);
    await tuesday("2026-12-22", "2026-12-29");
    tenAm("2026-12-23");
    await expectBoth({ ...kept, streak: 9 });

    // Left open, then No in Wednesday's check-in. June is Drifting, which older app builds read as 2 pips.
    await tuesday("2026-12-29", "2027-01-05");
    const broken = [await idOn(repeats, "2026-12-29"), await idOn(byHand, "2026-12-29")] as const;
    tenAm("2026-12-30");
    for (const [{ who, june }, bubbleId] of [[repeats, broken[0]], [byHand, broken[1]]] as const) {
      const no = { actionId: randomUUID(), bubbleId, friendId: june, day: "2026-12-29", answer: "no" };
      expect((await call(who, "POST", "/v1/check-in/answers", no)).statusCode).toBe(200);
    }
    // It let the promise go, so the flame is out.
    accounts.clock.now = new Date("2026-12-30T21:00:00Z");
    await expectBoth({ ...kept, streak: 0, state: "none", month: [...kept.month, "2026-12-29 missed"], pips: 2 });
  });

  // The second and third are the job's. Break: one of those without Kept your word, as if promised on its own day, or June
  // not caught up after it.
  it("kept three times", async () => {
    for (const [day, next] of [["2026-12-15", "2026-12-22"], ["2026-12-22", "2026-12-29"], ["2026-12-29", "2027-01-05"]] as const) {
      await tuesday(day, next);
      await keepBoth(day);
    }
    tenAm("2026-12-30");
    const month = ["2026-12-15 showed_up", "2026-12-22 showed_up", "2026-12-29 showed_up"];
    await expectBoth({ stars: 250, streak: 16, state: "going", month, pips: 5, caughtUp: "2026-12-29", rhythmDue: "2027-01-12" });
  });
});
