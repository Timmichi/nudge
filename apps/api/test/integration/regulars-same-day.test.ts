import { randomUUID } from "node:crypto";
import pg from "pg";
import { afterAll, beforeAll, beforeEach, describe, expect, it } from "vitest";
import { topUpDates } from "../../src/modules/regulars/dates.js";
import { testAccounts, type TestAccounts } from "../support/accounts.js";
import { promiseHelpers, type Signed } from "../support/promises.js";

// No two dates of one repeating promise on the same day (specs/016-repeats, "Smaller rules"), whichever way one moves, on
// the real database. Expected answers from the spec, for "Gym, every Tue and Thu" saved on Mon Dec 14 2026 at 10 AM in New
// York: Tue 15 and Thu 17 are made, Tue 22 comes with the job.
const pool = new pg.Pool({ connectionString: process.env.DATABASE_URL, max: 4 });
let accounts: TestAccounts;
const { call, signedUp, friend } = promiseHelpers(() => accounts);
const at = (iso: string) => {
  accounts.clock.now = new Date(iso);
};

beforeAll(async () => {
  accounts = await testAccounts(pool);
});
beforeEach(() => {
  at("2026-12-14T15:00:00Z");
});
afterAll(async () => {
  await accounts.app.close();
  await pool.end();
});

const gym = async (who: Signed, friendIds: string[]): Promise<string> => {
  const repeat = { every: "week", weekdays: [2, 4], startsOn: "2026-12-14" };
  const sent = { actionId: randomUUID(), makes: "promise", friendIds, text: "Gym", countsAs: "meet_up", repeat };
  const made = await call(who, "POST", "/v1/regulars", sent);
  expect(made.statusCode).toBe(201);
  return made.json<{ regular: { id: string } }>().regular.id;
};
const dec = (day: number) => `2026-12-${String(day)}`;
interface Shown {
  id: string;
  day: string;
  text: string;
}
const shown = async (who: Signed): Promise<Shown[]> =>
  (await call(who, "GET", "/v1/today")).json<{ days: { bubbles: Shown[] }[] }>().days.flatMap((day) => day.bubbles);
const days = async (who: Signed) => (await shown(who)).map((bubble) => Number(bubble.day.slice(8)));
const idOn = async (who: Signed, day: number) => (await shown(who)).find((bubble) => bubble.day === dec(day))?.id ?? "";
const move = (who: Signed, id: string, day: number, more: object = {}) =>
  call(who, "PATCH", `/v1/bubbles/${id}`, { day: dec(day), actionId: randomUUID(), ...more });
const newDay = (who: Signed, id: string, day: number) => call(who, "POST", `/v1/bubbles/${id}/new-day`, { id: randomUUID(), day: dec(day) });
const SAME = [409, { error: "same_rule_day" }];
// The day starts: the job has run at 2:05 AM, and it's 10 AM.
const morningOf = async (day: number): Promise<void> => {
  await topUpDates(pool, new Date(`${dec(day)}T07:05:00Z`), { pretendDays: false, onError: () => undefined });
  at(`${dec(day)}T15:00:00Z`);
};

describe("two dates of one repeating promise on the same day", () => {
  // Break: a day at the end of 9999 keeping the server counting the repeat's days for ever.
  it.each(["change", "new day"])("refuses the last day there is: %s", async (way) => {
    const a = await signedUp("America/New_York");
    await gym(a, [await friend(a, "June")]);
    await morningOf(15);
    const [tuesday, thursday] = [await idOn(a, 15), await idOn(a, 17)];
    await call(a, "POST", `/v1/bubbles/${tuesday}/call-off`, { actionId: randomUUID(), countsAsBroken: true });
    const far = { day: "9999-12-31" };
    const sent =
      way === "change"
        ? await call(a, "PATCH", `/v1/bubbles/${thursday}`, { ...far, actionId: randomUUID() })
        : await call(a, "POST", `/v1/bubbles/${tuesday}/new-day`, { ...far, id: randomUUID() });
    expect(sent.statusCode).toBe(400);
  });

  // Break: Tuesday's moved onto Thursday's, onto one not made yet, or onto one you moved; or a day refused that's free or
  // its own, or that only a promise you made by hand is on.
  it("refuses a move onto another of its dates", async () => {
    const [a, b] = [await signedUp("America/New_York"), await signedUp("America/New_York")];
    const june = await friend(a, "June");
    await gym(a, [june]);
    const [tuesday, thursday] = [await idOn(a, 15), await idOn(a, 17)];
    const refused = await move(a, tuesday, 17, { text: "Climbing" });
    expect([refused.statusCode, refused.json()]).toEqual(SAME);
    expect((await shown(a)).map(({ day, text }) => [day, text])).toEqual([[dec(15), "Gym"], [dec(17), "Gym"]]);
    expect((await move(a, tuesday, 22)).json()).toEqual({ error: "same_rule_day" });
    expect((await move(b, tuesday, 17)).statusCode).toBe(404);
    expect((await move(a, tuesday, 16)).statusCode).toBe(200);
    expect((await move(a, thursday, 16)).json()).toEqual({ error: "same_rule_day" });
    expect((await move(a, tuesday, 15)).statusCode).toBe(200);
    const once = { id: randomUUID(), text: "Gym", countsAs: "meet_up", day: dec(16), friendIds: [june] };
    expect((await call(a, "POST", "/v1/bubbles", once)).statusCode).toBe(201);
    expect((await move(a, once.id, 17)).statusCode).toBe(200);
    expect((await move(a, thursday, 16)).statusCode).toBe(200);
    expect((await days(a)).sort()).toEqual([15, 16, 17]);
  });

  // Undo puts a date back on the day it came from. Break: another of its dates has moved there since, and now both are.
  it("doesn't undo a move onto a day another date has taken", async () => {
    const a = await signedUp("America/New_York");
    await gym(a, [await friend(a, "June")]);
    const [tuesday, thursday] = [await idOn(a, 15), await idOn(a, 17)];
    await move(a, tuesday, 16);
    const changeId = (await move(a, tuesday, 18)).json<{ changeId: string }>().changeId;
    const second = (await move(a, thursday, 16)).json<{ changeId: string }>().changeId;
    const undo = (id: string, change: string) => call(a, "POST", `/v1/bubbles/${id}/undo`, { changeId: change });
    const late = await undo(tuesday, changeId);
    expect([late.statusCode, late.json()]).toEqual([409, { error: "too_late" }]);
    expect(await days(a)).toEqual([16, 18]);
    expect((await undo(thursday, second)).statusCode).toBe(200);
    expect((await undo(tuesday, changeId)).statusCode).toBe(200);
    expect(await days(a)).toEqual([16, 17]);
  });

  // Break: Thursday's moved to Wednesday, then Tuesday's restored there from Recently deleted. Or, once you stop
  // repeating, a day still refused because of a date that went with it.
  it("counts a date in Recently deleted, until its repeat stops", async () => {
    const a = await signedUp("America/New_York");
    const id = await gym(a, [await friend(a, "June")]);
    const [tuesday, thursday] = [await idOn(a, 15), await idOn(a, 17)];
    await move(a, tuesday, 16);
    expect((await call(a, "DELETE", `/v1/bubbles/${tuesday}`)).statusCode).toBe(204);
    const refused = await move(a, thursday, 16);
    expect([refused.statusCode, refused.json()]).toEqual(SAME);
    expect((await call(a, "POST", `/v1/bubbles/${tuesday}/restore`)).statusCode).toBe(200);
    expect(await days(a)).toEqual([16, 17]);
    expect((await move(a, thursday, 18)).statusCode).toBe(200);
    await morningOf(16);
    await call(a, "POST", `/v1/bubbles/${tuesday}/call-off`, { actionId: randomUUID(), countsAsBroken: true });
    expect((await call(a, "POST", `/v1/regulars/${id}/end`)).statusCode).toBe(200);
    expect((await newDay(a, tuesday, 18)).statusCode).toBe(201);
  });

  // Break: Tuesday's make-up put on Thursday's day, moved there after, or Thursday's moved onto it.
  it("keeps a make-up off its repeat's other dates", async () => {
    const a = await signedUp("America/New_York");
    await gym(a, [await friend(a, "June")]);
    await morningOf(15);
    const [tuesday, thursday] = [await idOn(a, 15), await idOn(a, 17)];
    await call(a, "POST", `/v1/bubbles/${tuesday}/call-off`, { actionId: randomUUID(), countsAsBroken: true });
    const refused = await newDay(a, tuesday, 17);
    expect([refused.statusCode, refused.json()]).toEqual([400, { error: "bad_request" }]);
    expect((await newDay(a, tuesday, 24)).statusCode).toBe(400);
    const madeUp = await newDay(a, tuesday, 16);
    expect(madeUp.statusCode).toBe(201);
    expect((await move(a, madeUp.json<Shown>().id, 17)).json()).toEqual({ error: "same_rule_day" });
    expect((await move(a, thursday, 16)).json()).toEqual({ error: "same_rule_day" });
    expect((await move(a, madeUp.json<Shown>().id, 18)).statusCode).toBe(200);
  });

  // Tuesday's make-up is on Wednesday when Gym changes to every day. Break: a second Gym on Wednesday, made for the new
  // repeat beside the make-up.
  it("makes no date on the day of a make-up when the repeat changes", async () => {
    const a = await signedUp("America/New_York");
    const id = await gym(a, [await friend(a, "June")]);
    await morningOf(15);
    const tuesday = await idOn(a, 15);
    await call(a, "POST", `/v1/bubbles/${tuesday}/call-off`, { actionId: randomUUID(), countsAsBroken: true });
    expect((await newDay(a, tuesday, 16)).statusCode).toBe(201);
    expect((await call(a, "PATCH", `/v1/regulars/${id}`, { repeat: { every: "day", startsOn: "2026-12-14" } })).statusCode).toBe(200);
    expect(await days(a)).toEqual([16, 17, 18, 19, 20, 21]);
  });

  // Tuesday's make-up is called off too and made up on Friday, then Gym changes to every Friday. Break: only the first
  // make-up counted, so Friday has Gym twice.
  it("makes no date on the day of a make-up of a make-up either", async () => {
    const a = await signedUp("America/New_York");
    const id = await gym(a, [await friend(a, "June")]);
    await morningOf(15);
    const tuesday = await idOn(a, 15);
    await call(a, "POST", `/v1/bubbles/${tuesday}/call-off`, { actionId: randomUUID(), countsAsBroken: true });
    const wednesday = (await newDay(a, tuesday, 16)).json<Shown>().id;
    await call(a, "POST", `/v1/bubbles/${wednesday}/call-off`, { actionId: randomUUID(), countsAsBroken: false });
    expect((await newDay(a, wednesday, 18)).statusCode).toBe(201);
    const fridays = { every: "week", weekdays: [5], startsOn: "2026-12-14" };
    expect((await call(a, "PATCH", `/v1/regulars/${id}`, { repeat: fridays })).statusCode).toBe(200);
    expect(await days(a)).toEqual([18]);
  });

  // The check-in makes one make-up per friend. Break: June's on Thursday's day, Noah's refused because June's is on
  // Friday too, or June's first answer lost with the one that was refused.
  it("does the same from the check-in", async () => {
    const a = await signedUp("America/New_York");
    const [june, noah] = [await friend(a, "June"), await friend(a, "Noah")];
    await gym(a, [june, noah]);
    await morningOf(15);
    const tuesday = await idOn(a, 15);
    await morningOf(16);
    const no = (friendId: string, day: number) =>
      call(a, "POST", "/v1/check-in/answers", {
        actionId: randomUUID(), bubbleId: tuesday, friendId, day: dec(15), answer: "no", after: "new_day", newDay: dec(day),
      });
    const refused = await no(june, 17);
    expect([refused.statusCode, refused.json()]).toEqual([400, { error: "bad_request" }]);
    expect((await no(june, 18)).statusCode).toBe(200);
    expect((await no(noah, 18)).statusCode).toBe(200);
    expect((await no(june, 17)).statusCode).toBe(400);
    expect(await days(a)).toEqual([17, 18, 18, 22]);
  });
});
