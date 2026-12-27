import { randomUUID } from "node:crypto";
import pg from "pg";
import { afterAll, beforeAll, beforeEach, describe, expect, it } from "vitest";
import { testAccounts, type TestAccounts } from "../support/accounts.js";
import { promiseHelpers, type Signed } from "../support/promises.js";

// What a repeating promise says on each of its dates and in a friend's list (specs/016-repeats, 5 and 9), on the real
// database. Expected answers from the spec, from Mon Dec 14 2026 at 10 AM in New York: "Gym with June, every Tue".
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

const startsOn = "2026-12-14";
const tuesdays = { every: "week", weekdays: [2], startsOn };
// Saves a repeat and gives its id.
const repeats = async (who: Signed, friendIds: string[], text: string, repeat: object, more: object = { makes: "promise", countsAs: "meet_up" }) => {
  const made = await call(who, "POST", "/v1/regulars", { actionId: randomUUID(), friendIds, text, repeat, ...more });
  expect(made.statusCode).toBe(201);
  return made.json<{ regular: { id: string } }>().regular.id;
};
interface Listed {
  text: string;
  friendIds: string[];
  words: string;
  next: string;
  recent: object | null;
}
const list = (who: Signed, friendId: string) => call(who, "GET", `/v1/regulars?friendId=${friendId}`);
const listed = async (who: Signed, friendId: string) => (await list(who, friendId)).json<{ regulars: Listed[] }>().regulars;
interface Shown {
  id: string;
  text: string;
  repeat?: { words: string; regularId: string };
}
const shown = async (who: Signed) =>
  (await call(who, "GET", "/v1/today")).json<{ days: { bubbles: Shown[] }[] }>().days.flatMap((day) => day.bubbles);

describe("a promise that repeats", () => {
  // Break: the repeat missing from a promise, so the app can't ask "Just Tue Dec 15 or Every Tuesday from now", or said
  // on a promise that doesn't repeat.
  it("says its repeat, on Today and when it's kept, and a one-time promise says none", async () => {
    const a = await signedUp("America/New_York");
    const june = await friend(a, "June");
    const regularId = await repeats(a, [june], "Gym", tuesdays);
    const once = (await make(a, { friendIds: [june], text: "Dinner", day: "2026-12-15" })).json<Shown>();
    expect(once).not.toHaveProperty("repeat");
    const bubbles = await shown(a);
    const repeat = { words: "Every Tue", regularId };
    expect(bubbles.map((b) => [b.text, b.repeat]).sort()).toEqual([["Dinner", undefined], ["Gym", repeat]]);
    const gym = bubbles.find((b) => b.text === "Gym")?.id ?? "";
    const kept = await call(a, "POST", `/v1/bubbles/${gym}/done`, { actionId: randomUUID() });
    expect(kept.json<{ bubble: Shown }>().bubble.repeat).toEqual(repeat);
  });
});

// A date more than 7 days ahead isn't made yet, so Coming up answers with the repeat itself (rule 9). Its line names its
// friends as a made date's does (docs/copy.md, "Names in sentences").
describe("a repeat's own line", () => {
  type Line = { shortSentence: string };
  const comingUp = async (who: Signed) => {
    const answer = await call(who, "GET", "/v1/coming-up");
    expect(answer.statusCode).toBe(200);
    const { days, repeating } = answer.json<{ days: { items: { type: string; repeat?: Line }[] }[]; repeating: Line[] }>();
    return {
      days: days.flatMap(({ items }) => items.map(({ type, repeat }) => [type, repeat?.shortSentence])),
      repeating: repeating.map(({ shortSentence }) => shortSentence),
    };
  };

  // Break: only "Gym" on the row and card of a date not made yet, while next week's says "Gym with June".
  it("names its friends on a date not made yet, and in every list", async () => {
    const a = await signedUp("America/New_York");
    const [june, noah, sam] = [await friend(a, "June"), await friend(a, "Noah"), await friend(a, "Sam")];
    const later = { ...tuesdays, startsOn: "2026-12-22" };
    await repeats(a, [june], "Gym", later);
    await repeats(a, [june, noah], "Dinner", { ...later, weekdays: [3] });
    await repeats(a, [sam, june, noah], "Hotpot", { ...later, weekdays: [4] });
    await repeats(a, [june], "Water the plants", { ...later, weekdays: [5] }, { makes: "reminder" });
    await repeats(a, [], "Take vitamins", { ...later, weekdays: [6] }, { makes: "reminder" });
    const lines = ["Gym with June", "Dinner with June & Noah", "Hotpot with Sam +2", "Water the plants with June", "Take vitamins"];
    expect(await comingUp(a)).toEqual({ days: lines.map((line) => ["repeat", line]), repeating: lines });
    expect((await list(a, sam)).json<{ regulars: Line[] }>().regulars.map((r) => r.shortSentence)).toEqual(["Hotpot with Sam +2"]);
  });

  // Break: someone in Recently deleted still named, or two Junes that read the same.
  it("leaves out a friend in Recently deleted, and tells two Junes apart", async () => {
    const a = await signedUp("America/New_York");
    const named = (firstName: string, lastName: string) => call(a, "POST", "/v1/friends", { firstName, lastName, rhythmDays: 14 });
    const [june, noah] = [(await named("June", "Park")).json<{ id: string }>().id, await friend(a, "Noah")];
    await repeats(a, [june, noah], "Gym", { ...tuesdays, startsOn: "2026-12-22" });
    await call(a, "DELETE", `/v1/friends/${noah}`);
    expect((await comingUp(a)).days).toEqual([["repeat", "Gym with June"]]);
    expect((await named("June", "Lee")).statusCode).toBe(201);
    expect((await comingUp(a)).days).toEqual([["repeat", "Gym with June P."]]);
  });
});

describe("GET /v1/regulars, with promises", () => {
  // "The friend's page lists the rules for that friend", each with its next date still to do. Break: promises left out,
  // counted like a reminder ("Done 0 of the last 1 times"), or `next` staying on a Tuesday already kept.
  it("lists a friend's promises and reminders, soonest first", async () => {
    const [a, b] = [await signedUp("America/New_York"), await signedUp("America/New_York")];
    const [june, noah] = [await friend(a, "June"), await friend(a, "Noah")];
    await repeats(a, [june], "Call June", { every: "week", weekdays: [4], startsOn }, { makes: "reminder" });
    await repeats(a, [june, noah], "Gym", tuesdays);
    await repeats(a, [noah], "Lunch", { every: "week", weekdays: [3], startsOn });
    const brief = async (friendId: string) => (await listed(a, friendId)).map(({ text, words, next, recent }) => [text, words, next, recent]);
    expect(await brief(june)).toEqual([["Gym", "Every Tue", "2026-12-15", null], ["Call June", "Every Thu", "2026-12-17", null]]);
    expect(await brief(noah)).toEqual([["Gym", "Every Tue", "2026-12-15", null], ["Lunch", "Every Wed", "2026-12-16", null]]);
    accounts.clock.now = new Date("2026-12-15T15:00:00Z");
    const gym = (await shown(a)).find((bubble) => bubble.text === "Gym")?.id ?? "";
    expect((await call(a, "POST", `/v1/bubbles/${gym}/done`, { actionId: randomUUID() })).statusCode).toBe(200);
    expect(await brief(noah)).toEqual([["Lunch", "Every Wed", "2026-12-16", null], ["Gym", "Every Tue", "2026-12-22", null]]);
    expect((await list(b, june)).statusCode).toBe(404);
  });

  // As on a one-time promise, someone in Recently deleted isn't shown on it. Break: an id the app has no friend for.
  it("leaves out a friend in Recently deleted, until they're restored", async () => {
    const a = await signedUp("America/New_York");
    const [june, noah] = [await friend(a, "June"), await friend(a, "Noah")];
    await repeats(a, [noah, june], "Gym", tuesdays);
    await call(a, "DELETE", `/v1/friends/${noah}`);
    expect((await listed(a, june))[0]?.friendIds).toEqual([june]);
    await call(a, "POST", `/v1/friends/${noah}/restore`);
    expect((await listed(a, june))[0]?.friendIds).toEqual([noah, june]);
  });
});
