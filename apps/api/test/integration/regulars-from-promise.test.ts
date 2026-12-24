import { randomUUID } from "node:crypto";
import pg from "pg";
import { afterAll, beforeAll, beforeEach, describe, expect, it } from "vitest";
import { testAccounts, type TestAccounts } from "../support/accounts.js";
import { promiseHelpers, type Signed } from "../support/promises.js";

// Adding Repeats to a saved promise (specs/016-repeats, "Smaller rules"): it becomes the first date, never a second one
// beside it, on the real database. Expected answers from the spec, from Mon Dec 14 2026 at 10 AM in New York.
const pool = new pg.Pool({ connectionString: process.env.DATABASE_URL, max: 4 });
let accounts: TestAccounts;
const { call, signedUp, friend, make } = promiseHelpers(() => accounts);

beforeAll(async () => {
  accounts = await testAccounts(pool);
});
beforeEach(() => {
  accounts.clock.now = new Date("2026-12-14T15:00:00Z");
});
afterAll(async () => {
  await accounts.app.close();
  await pool.end();
});

const december = (date: number) => `2026-12-${String(date)}`;
const every = (weekdays: number[], from = 14) => ({ every: "week", weekdays, startsOn: december(from) });
// "Gym" at The Y on that day, any time.
const gym = async (who: Signed, day: number, friendIds: string[]): Promise<string> => {
  const made = await make(who, { friendIds, day: december(day), text: "Gym", place: "The Y" });
  expect(made.statusCode).toBe(201);
  return made.json<{ id: string }>().id;
};
const repeat = (who: Signed, fromBubbleId: string, friendIds: string[], body: object = {}) =>
  call(who, "POST", "/v1/regulars", {
    actionId: randomUUID(),
    makes: "promise",
    friendIds,
    text: "Swim",
    countsAs: "meet_up",
    place: "The pool",
    time: "18:00",
    repeat: every([4]),
    fromBubbleId,
    ...body,
  });
interface Shown {
  id: string;
  day: string;
  text: string;
  time: string | null;
  place: string | null;
  friends: { id: string }[];
  keptYourWord: boolean;
  reminder: { on: boolean; pings: { day: string; time: string }[] } | null;
  repeat?: { words: string };
}
const shown = async (who: Signed) =>
  (await call(who, "GET", "/v1/today")).json<{ days: { bubbles: Shown[] }[] }>().days.flatMap((day) => day.bubbles);
const lines = async (who: Signed) => (await shown(who)).map((b) => [b.day.slice(8), b.text, b.time, b.place].filter((part) => part !== null).join(" "));

describe("POST /v1/regulars with fromBubbleId", () => {
  // Break: a second Thursday beside the saved one, the saved one left at its old words or with no ping, its Kept your
  // word lost though its day never moved, or a resend making them again.
  it("makes a saved promise the first date, with what the card says now", async () => {
    const a = await signedUp("America/New_York");
    const [june, noah] = [await friend(a, "June"), await friend(a, "Noah")];
    const id = await gym(a, 17, [june]);
    const actionId = randomUUID();
    const answer = await repeat(a, id, [noah], { actionId, repeat: every([4, 6], 17) });
    expect(answer.statusCode).toBe(201);
    expect(answer.json()).toMatchObject({ regular: { next: december(17), friendIds: [noah] }, dates: [december(17), december(19)] });
    expect(await lines(a)).toEqual(["17 Swim 18:00 The pool", "19 Swim 18:00 The pool"]);
    expect((await shown(a))[0]).toMatchObject({
      id,
      friends: [{ id: noah }],
      keptYourWord: true,
      reminder: { on: true, pings: [{ day: december(17), time: "17:00" }] },
      repeat: { words: "Thu, Sat" },
    });
    expect((await repeat(a, id, [noah], { actionId, repeat: every([4, 6], 17) })).statusCode).toBe(200);
    expect(await shown(a)).toHaveLength(2);
  });

  // Saved for Wednesday, before promises had reminders, then set to every Thursday. Break: it staying on Wednesday
  // beside Thursday's, a move that keeps Kept your word, or a first date that never pings.
  it("moves it to the repeat's first date", async () => {
    const a = await signedUp("America/New_York");
    const june = await friend(a, "June");
    const id = await gym(a, 16, [june]);
    await pool.query("delete from reminders where promise_id = $1", [id]);
    expect((await repeat(a, id, [june])).statusCode).toBe(201);
    expect(await shown(a)).toMatchObject([
      { id, day: december(17), keptYourWord: false, reminder: { on: true, pings: [{ day: december(17), time: "17:00" }] } },
    ]);
  });

  // Thursday's with June and Noah, set to Monday and Thursday with June alone, from today. Break: Noah kept on it as if
  // Thursday were its day, or no promise left on Thursday.
  it("moves it to today, before its day, with only who the card says", async () => {
    const a = await signedUp("America/New_York");
    const [june, noah] = [await friend(a, "June"), await friend(a, "Noah")];
    const id = await gym(a, 17, [june, noah]);
    expect((await repeat(a, id, [june], { repeat: every([1, 4]) })).statusCode).toBe(201);
    expect(await lines(a)).toEqual(["14 Swim 18:00 The pool", "17 Swim 18:00 The pool"]);
    const [todays] = await shown(a);
    expect([todays?.id, todays?.friends.map((f) => f.id)]).toEqual([id, [june]]);
  });

  // "Today's date never changes day, as for any promise on its day", and nobody is taken off it (specs/005-promises).
  // Break: today's promise put off to Tuesday at no cost, or Noah taken off it, so missing him never counts.
  it("leaves today's on today with everyone on it, and starts with the next date", async () => {
    const a = await signedUp("America/New_York");
    const [june, noah] = [await friend(a, "June"), await friend(a, "Noah")];
    const id = await gym(a, 14, [june, noah]);
    expect((await repeat(a, id, [june], { repeat: every([2]) })).statusCode).toBe(201);
    expect(await lines(a)).toEqual(["14 Swim 18:00 The pool", "15 Swim 18:00 The pool"]);
    const [todays, next] = await shown(a);
    expect(todays).toMatchObject({ id, repeat: { words: "Every Tue" } });
    expect(new Set(todays?.friends.map((f) => f.id))).toEqual(new Set([june, noah]));
    expect(next?.friends.map((f) => f.id)).toEqual([june]);
  });

  // Break: B's repeat taking A's promise, a kept, past or already repeating one taken, or a rule left behind by a no.
  it("refuses one that isn't yours, isn't open or already repeats, and makes nothing", async () => {
    const [a, b] = [await signedUp("America/New_York"), await signedUp("America/New_York")];
    const [june, noah] = [await friend(a, "June"), await friend(b, "Noah")];
    const refused = async (answer: ReturnType<typeof repeat>) => [(await answer).statusCode, (await answer).json<{ error: string }>().error];
    const [notFound, bad] = [[404, "not_found"], [400, "bad_request"]];
    const saved = await gym(a, 17, [june]);
    expect(await refused(repeat(b, saved, [noah]))).toEqual(notFound);
    expect(await lines(b)).toEqual([]);
    const reminder = { makes: "reminder", countsAs: undefined, place: undefined };
    expect(await refused(repeat(a, saved, [june], reminder))).toEqual(bad);
    expect((await repeat(a, saved, [june])).statusCode).toBe(201);
    expect(await refused(repeat(a, saved, [june]))).toEqual(bad);
    const kept = await gym(a, 15, [june]);
    await call(a, "POST", `/v1/bubbles/${kept}/done`, { actionId: randomUUID() });
    expect(await refused(repeat(a, kept, [june]))).toEqual(bad);
    const deleted = await gym(a, 16, [june]);
    await call(a, "DELETE", `/v1/bubbles/${deleted}`);
    expect(await refused(repeat(a, deleted, [june]))).toEqual(notFound);
    // Wednesday's, not answered by Friday: the check-in asks about it.
    const past = await gym(a, 16, [june]);
    accounts.clock.now = new Date("2026-12-18T15:00:00Z");
    expect(await refused(repeat(a, past, [june], { repeat: every([5], 18) }))).toEqual(bad);
    const rules = await pool.query("select 1 from regulars where user_id = any($1::uuid[])", [[a.id, b.id]]);
    expect(rules.rowCount).toBe(1);
  });
});
