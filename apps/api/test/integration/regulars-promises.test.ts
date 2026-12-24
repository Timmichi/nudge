import { randomUUID } from "node:crypto";
import pg from "pg";
import { afterAll, beforeAll, beforeEach, describe, expect, it } from "vitest";
import { wipeRecentlyDeleted } from "../../src/modules/promises/wipe.js";
import { topUpDates } from "../../src/modules/regulars/dates.js";
import { testAccounts, type TestAccounts } from "../support/accounts.js";
import { promiseHelpers, type Signed } from "../support/promises.js";

// Saving a repeating promise and making its dates (specs/016-repeats, tasks S4), on the real database. Expected answers
// from the spec, on Mon Dec 14 2026 at 10 AM in New York: "Gym with June, every Tue".
const pool = new pg.Pool({ connectionString: process.env.DATABASE_URL, max: 4 });
const MONDAY = new Date("2026-12-14T15:00:00Z");
let accounts: TestAccounts;
const { call, signedUp, friend } = promiseHelpers(() => accounts);

beforeAll(async () => {
  accounts = await testAccounts(pool);
});
beforeEach(() => {
  accounts.clock.now = MONDAY;
});
afterAll(async () => {
  await accounts.app.close();
  await pool.end();
});

interface Made {
  regular: { id: string; next: string | null };
  dates: string[];
}
const tuesdays = { every: "week", weekdays: [2], startsOn: "2026-12-14" };
const daily = { every: "day", startsOn: "2026-12-14" };
const save = (who: Signed, friendIds: string[], body: Record<string, unknown> = {}) =>
  call(who, "POST", "/v1/regulars", {
    actionId: randomUUID(),
    makes: "promise",
    friendIds,
    text: "Gym",
    countsAs: "meet_up",
    repeat: tuesdays,
    ...body,
  });

// The promises on Today and the next 6 days, as the app reads them.
interface Shown {
  id: string;
  day: string;
  friends: { id: string }[];
}
const shown = async (who: Signed): Promise<Shown[]> =>
  (await call(who, "GET", "/v1/today")).json<{ days: { bubbles: Shown[] }[] }>().days.flatMap((day) => day.bubbles);
const days = async (who: Signed) => (await shown(who)).map((bubble) => bubble.day);
const december = (...dates: number[]) => dates.map((date) => `2026-12-${String(date)}`);

// The hourly job at a moment. It runs for everyone in the database, so only this file's people may not fail.
const job = async (who: Signed, at: string): Promise<void> => {
  const failed: unknown[] = [];
  await topUpDates(pool, new Date(at), {
    pretendDays: false,
    onError: (error, userId) => {
      if (userId === who.id) failed.push(error);
    },
  });
  expect(failed).toEqual([]);
};

describe("POST /v1/regulars for a promise", () => {
  // Break: the rule saved without its dates, or a date missing what the card said.
  it("makes a promise for each date in the next 7 days", async () => {
    const a = await signedUp("America/New_York");
    const june = await friend(a, "June");
    const answer = await save(a, [june], { details: "Bring shoes", time: "18:00", place: "The Y" });
    expect(answer.statusCode).toBe(201);
    const card = { text: "Gym", details: "Bring shoes", countsAs: "meet_up", time: "18:00", place: "The Y" };
    expect(answer.json()).toMatchObject({
      regular: { ...card, friendIds: [june], words: "Every Tue", next: "2026-12-15", recent: null },
      dates: ["2026-12-15"],
    });
    expect(await shown(a)).toMatchObject([{ ...card, kind: "promise", day: "2026-12-15", friends: [{ id: june }] }]);
  });

  // Spec: "A repeating promise can start today, like any promise", also after its time. Break: a repeating reminder's
  // rule used for it, which leaves today out once its ping has passed.
  it("can start today", async () => {
    const a = await signedUp("America/New_York");
    const made = (await save(a, [await friend(a, "June")], { repeat: daily, time: "09:00" })).json<Made>();
    expect(made.dates).toEqual(december(14, 15, 16, 17, 18, 19, 20, 21));
    expect(made.regular.next).toBe("2026-12-14");
  });

  // Break: a resend making a second repeat, also when both arrive at once.
  it("answers a resend with the repeat already made", async () => {
    const a = await signedUp("America/New_York");
    const [june, actionId] = [await friend(a, "June"), randomUUID()];
    const [first, second] = await Promise.all([save(a, [june], { actionId }), save(a, [june], { actionId })]);
    expect([first.statusCode, second.statusCode].sort()).toEqual([200, 201]);
    expect(second.json<Made>()).toEqual(first.json<Made>());
    expect(await days(a)).toEqual(december(15));
  });

  // Break: someone else's friend put on your promise, or a promise saved that the one-time card would refuse.
  it("answers 404 for someone else's friend and 400 for what a promise can't be", async () => {
    const [a, b] = [await signedUp("America/New_York"), await signedUp("America/New_York")];
    const [june, noah] = [await friend(a, "June"), await friend(b, "Noah")];
    expect((await save(b, [noah, june])).statusCode).toBe(404);
    const refused = async (friendIds: string[], body: Record<string, unknown> = {}) => {
      const answer = await save(b, friendIds, body);
      return [answer.statusCode, answer.json<{ error: string }>().error];
    };
    const bad = [400, "bad_request"];
    // Nobody, six friends, the same one twice.
    expect(await refused([])).toEqual(bad);
    expect(await refused(Array.from({ length: 6 }, () => randomUUID()))).toEqual(bad);
    expect(await refused([noah, noah.toUpperCase()])).toEqual(bad);
    // No kind, a place on a call, 41 characters, a day before today, over before its first Tuesday.
    expect(await refused([noah], { countsAs: undefined })).toEqual(bad);
    expect(await refused([noah], { countsAs: "call", place: "The Y" })).toEqual(bad);
    expect(await refused([noah], { text: "a".repeat(41) })).toEqual(bad);
    expect(await refused([noah], { repeat: { ...tuesdays, startsOn: "2026-12-13" } })).toEqual([400, "past_day"]);
    expect(await refused([noah], { repeat: { ...tuesdays, endsOn: "2026-12-14" } })).toEqual(bad);
    // What only a promise or only a reminder has.
    expect(await refused([noah], { fromReminderId: randomUUID() })).toEqual(bad);
    expect(await refused([noah], { makes: "reminder" })).toEqual(bad);
    expect(await refused([noah, randomUUID()], { makes: "reminder", countsAs: undefined })).toEqual(bad);
    expect(await shown(b)).toEqual([]);
  });
});

describe("the hourly job, for a promise", () => {
  // Break: a date made twice by two runs at once, one you deleted made again, or the next Tuesday never made.
  it("adds the next dates once", async () => {
    const a = await signedUp("America/New_York");
    await save(a, [await friend(a, "June")], { repeat: { ...tuesdays, weekdays: [2, 4] } });
    expect(await days(a)).toEqual(december(15, 17));
    const thursday = (await shown(a)).find((bubble) => bubble.day === "2026-12-17")?.id ?? "";
    expect((await call(a, "DELETE", `/v1/bubbles/${thursday}`)).statusCode).toBe(204);
    // Both connections open first, or the second run starts only once the first is done.
    await Promise.all([1, 2].map(() => pool.query("select pg_sleep(0.05)")));
    await Promise.all([job(a, "2026-12-15T15:00:00Z"), job(a, "2026-12-15T15:00:00Z")]);
    accounts.clock.now = new Date("2026-12-17T15:00:00Z");
    expect(await days(a)).toEqual(december(22));
  });

  // Spec: deleting a friend takes them off, and only a promise left with nobody stops; while everyone on it is in
  // Recently deleted it makes no dates. A friend there keeps their part, so restoring them brings it back, as on a
  // one-time promise. Break: June's gym stopping because Noah is deleted, or a promise made with nobody on it.
  it("goes on for the friends still on it, and stops with the last", async () => {
    const a = await signedUp("America/New_York");
    const [june, noah] = [await friend(a, "June"), await friend(a, "Noah")];
    await save(a, [noah, june]);
    const on = async () => (await shown(a)).map((bubble) => [bubble.day, bubble.friends.map((f) => f.id)]);
    expect(await on()).toEqual([["2026-12-15", [noah, june]]]);
    await call(a, "DELETE", `/v1/friends/${noah}`);
    await job(a, "2026-12-16T15:00:00Z");
    accounts.clock.now = new Date("2026-12-16T15:00:00Z");
    expect(await on()).toEqual([["2026-12-22", [june]]]);
    await call(a, "POST", `/v1/friends/${noah}/restore`);
    expect(await on()).toEqual([["2026-12-22", [noah, june]]]);
    // Both deleted: nothing for Dec 29. June back: it goes on from that day.
    for (const id of [noah, june]) await call(a, "DELETE", `/v1/friends/${id}`);
    await job(a, "2026-12-23T15:00:00Z");
    accounts.clock.now = new Date("2026-12-24T15:00:00Z");
    const made = await pool.query("select b.day::text as day from bubbles b join regulars g on g.id = b.regular_id where g.user_id = $1 order by b.day", [a.id]);
    expect(made.rows).toEqual([{ day: "2026-12-15" }, { day: "2026-12-22" }]);
    await call(a, "POST", `/v1/friends/${june}/restore`);
    expect(await on()).toEqual([["2026-12-29", [june]]]);
    // Gone for good, Noah first, then June.
    await wipe(noah);
    await job(a, "2026-12-30T15:00:00Z");
    accounts.clock.now = new Date("2026-12-30T15:00:00Z");
    expect(await on()).toEqual([["2027-01-05", [june]]]);
    await wipe(june);
    await job(a, "2027-01-06T15:00:00Z");
    expect((await pool.query("select 1 from regulars where user_id = $1", [a.id])).rows).toEqual([]);
  });
  const wipe = async (friendId: string) => {
    await pool.query("update friends set deleted_at = '2026-11-01' where id = $1", [friendId]);
    await wipeRecentlyDeleted(pool, MONDAY);
  };

  // Stop repeating a promise, and changing more than its Remind me, come with the next steps. Break: one of them ending
  // or changing the rule with its promises left behind.
  it("can't be stopped or changed yet", async () => {
    const a = await signedUp("America/New_York");
    const { regular } = (await save(a, [await friend(a, "June")])).json<Made>();
    expect((await call(a, "POST", `/v1/regulars/${regular.id}/end`)).statusCode).toBe(404);
    expect((await call(a, "POST", `/v1/regulars/${regular.id}/undo`)).statusCode).toBe(404);
    expect((await call(a, "PATCH", `/v1/regulars/${regular.id}`, { text: "Swim" })).statusCode).toBe(400);
  });
});
