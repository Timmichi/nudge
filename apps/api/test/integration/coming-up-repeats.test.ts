import { randomUUID } from "node:crypto";
import pg from "pg";
import { afterAll, beforeAll, beforeEach, describe, expect, it } from "vitest";
import { topUpDates } from "../../src/modules/regulars/dates.js";
import { testAccounts, type TestAccounts } from "../support/accounts.js";
import { promiseHelpers, type Signed } from "../support/promises.js";

// Repeating promises and reminders in GET /v1/coming-up (specs/016-repeats, 9), on the real database: "In the next 2
// weeks each repeat shows only its next date", and "a date you moved by itself also shows, on its new day". Expected
// answers from the spec, from Mon Dec 14 2026 at 10 AM in New York.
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

interface Shown {
  id: string;
  repeat?: { regularId: string; words: string };
}
interface Listed {
  date: string;
  items: { type: string; promise?: Shown & { text: string }; reminder?: Shown & { what: string }; repeat?: Repeating }[];
}
interface Repeating {
  id: string;
  text: string;
  countsAs: string | null;
  friendIds: string[];
  words: string;
  next: string;
  nextDates: string[];
}
interface Answer {
  days: Listed[];
  months: { month: string; count: number; days: Listed[] }[];
  repeating: Repeating[];
}
const startsOn = "2026-12-14";
// Saves a repeat and gives its id: a promise unless it has nobody on it.
const repeats = async (who: Signed, text: string, friendIds: string[], repeat: object, body: object = {}): Promise<string> => {
  const kind = friendIds.length === 0 ? { makes: "reminder" } : { makes: "promise", countsAs: "meet_up" };
  const sent = { actionId: randomUUID(), ...kind, friendIds, text, repeat: { startsOn, ...repeat }, ...body };
  const made = await call(who, "POST", "/v1/regulars", sent);
  expect(made.statusCode).toBe(201);
  return made.json<{ regular: { id: string } }>().regular.id;
};
const comingUp = async (who: Signed): Promise<Answer> => (await call(who, "GET", "/v1/coming-up")).json<Answer>();
const shown = ({ date, items }: Listed) =>
  `${date.slice(5)} ${items.map((item) => item.promise?.text ?? item.reminder?.what ?? item.repeat?.text ?? "?").join(", ")}`;
const days = async (who: Signed) => (await comingUp(who)).days.map(shown);
const repeating = async (who: Signed) => (await comingUp(who)).repeating.map(({ text, next }) => `${text} ${next}`);
// The open date Coming up shows for the promise with these words.
const idOf = async (who: Signed, text: string): Promise<string> => {
  const items = (await comingUp(who)).days.flatMap((day) => day.items);
  return items.find((item) => item.promise?.text === text)?.promise?.id ?? "";
};
const move = async (who: Signed, id: string, day: string): Promise<void> => {
  expect((await call(who, "PATCH", `/v1/bubbles/${id}`, { actionId: randomUUID(), day })).statusCode).toBe(200);
};
const change = async (who: Signed, id: string, repeat: object): Promise<void> => {
  expect((await call(who, "PATCH", `/v1/regulars/${id}`, { repeat: { startsOn, ...repeat } })).statusCode).toBe(200);
};
const monWedFri = { every: "week", weekdays: [1, 3, 5] };

describe("a repeating promise in Coming up", () => {
  // Break: one row per date, two repeats with the same words taken for one, or a one-time promise with the same words
  // hidden with them.
  it("shows once, on its next date, with its repeat; one-time promises all stay", async () => {
    const [a, b] = [await signedUp("America/New_York"), await signedUp("America/New_York")];
    const [june, noah] = [await friend(a, "June"), await friend(a, "Noah")];
    const regularId = await repeats(a, "Gym", [june], monWedFri, { time: "18:00" });
    await repeats(a, "Gym", [noah], { every: "day" }, { time: "07:00" });
    await make(a, { text: "Gym", day: "2026-12-16", friendIds: [noah] });
    await make(a, { text: "Gym", day: "2026-12-18", friendIds: [noah] });
    await repeats(b, "Walk", [await friend(b, "Sam")], { every: "day" });
    expect(await days(a)).toEqual(["12-15 Gym", "12-16 Gym, Gym", "12-18 Gym"]);
    const [, wednesday, friday] = (await comingUp(a)).days;
    expect(wednesday?.items.map((item) => item.promise?.repeat)).toEqual([{ regularId, words: "Mon, Wed, Fri" }, undefined]);
    expect(friday?.items[0]?.promise?.repeat).toBeUndefined();
    expect(await days(b)).toEqual(["12-15 Walk"]);
  });

  // Mondays, Wednesdays and Fridays until Mon Dec 21. Break: a skipped or kept date hiding the next one, or a moved one
  // on its old day, missing from its new one or left out of its month's count.
  it("passes over a date you skipped or kept, and shows a moved one where it is now", async () => {
    const a = await signedUp("America/New_York");
    const id = await repeats(a, "Gym", [await friend(a, "June")], { ...monWedFri, endsOn: "2026-12-21" });
    expect((await call(a, "POST", `/v1/regulars/${id}/skip`, { actionId: randomUUID(), day: "2026-12-16" })).statusCode).toBe(200);
    expect(await days(a)).toEqual(["12-18 Gym"]);
    const friday = await idOf(a, "Gym");
    await move(a, friday, "2026-12-26");
    expect(await days(a)).toEqual(["12-21 Gym", "12-26 Gym"]);
    await move(a, await idOf(a, "Gym"), "2027-01-04");
    const january = { month: "2027-01", count: 1, days: [{ date: "2027-01-04" }] };
    expect(await comingUp(a)).toMatchObject({ days: [{ date: "2026-12-26" }], months: [january] });
    expect((await call(a, "POST", `/v1/bubbles/${friday}/done`, { actionId: randomUUID() })).statusCode).toBe(200);
    expect(await comingUp(a)).toMatchObject({ days: [], months: [january] });
  });

  // For a phone with no connection: what is next on each day until Mon Dec 21. Break: a date you skipped among them, one
  // past the last date, or fewer than the week an offline phone shows.
  it("says its next date for each of the next 7 days", async () => {
    const a = await signedUp("America/New_York");
    const june = await friend(a, "June");
    const gym = await repeats(a, "Gym", [june], monWedFri);
    await repeats(a, "Walk", [june], { every: "day", endsOn: "2026-12-16" });
    await repeats(a, "Rent", [], { every: "month", monthDay: 22 });
    expect((await call(a, "POST", `/v1/regulars/${gym}/skip`, { actionId: randomUUID(), day: "2026-12-16" })).statusCode).toBe(200);
    const dates = Object.fromEntries((await comingUp(a)).repeating.map(({ text, nextDates }) => [text, nextDates]));
    expect(dates).toEqual({
      Gym: ["2026-12-14", "2026-12-18", "2026-12-21"],
      Walk: ["2026-12-14", "2026-12-15", "2026-12-16"],
      Rent: ["2026-12-22"],
    });
  });

  // Tuesday's Gym is moved to Friday, before the next Tuesday. Break: the next Tuesday there too, though Friday's is next.
  it("shows one you moved to before the next date once, as the next", async () => {
    const a = await signedUp("America/New_York");
    await repeats(a, "Gym", [await friend(a, "June")], { every: "week", weekdays: [2] });
    await move(a, await idOf(a, "Gym"), "2026-12-18");
    expect(await days(a)).toEqual(["12-18 Gym"]);
    expect(await repeating(a)).toEqual(["Gym 2026-12-18"]);
  });
});

describe("a day a changed repeat already has something on", () => {
  // Dinner on the 17th is made up on Jan 5, then moves to the 5th of the month. Break: Jan 5 called its next date, so
  // Dinner is there twice and skipping the second finds nothing.
  it("isn't its next date when a make-up is there", async () => {
    const a = await signedUp("America/New_York");
    const id = await repeats(a, "Dinner", [await friend(a, "June")], { every: "month", monthDay: 17 });
    const dinner = await idOf(a, "Dinner");
    await call(a, "POST", `/v1/bubbles/${dinner}/call-off`, { actionId: randomUUID(), countsAsBroken: false });
    expect((await call(a, "POST", `/v1/bubbles/${dinner}/new-day`, { id: randomUUID(), day: "2027-01-05" })).statusCode).toBe(201);
    await change(a, id, { every: "month", monthDay: 5 });
    const { months } = await comingUp(a);
    expect(months.map(({ month, count, days: on }) => [month, count, on.map(shown)])).toEqual([
      ["2027-01", 1, ["01-05 Dinner"]],
      ["2027-02", 1, ["02-05 Dinner"]],
    ]);
    expect(await repeating(a)).toEqual(["Dinner 2027-02-05"]);
  });

  // Tuesday's Gym is moved to Dec 31 and kept early, then Gym changes to the 31st of the month. Break: Dec 31 called its
  // next date, though nothing more is made there.
  it("isn't its next date when you moved one there and kept it", async () => {
    const a = await signedUp("America/New_York");
    const id = await repeats(a, "Gym", [await friend(a, "June")], { every: "week", weekdays: [2] });
    const tuesday = await idOf(a, "Gym");
    await move(a, tuesday, "2026-12-31");
    expect((await call(a, "POST", `/v1/bubbles/${tuesday}/done`, { actionId: randomUUID() })).statusCode).toBe(200);
    await change(a, id, { every: "month", monthDay: 31 });
    expect(await repeating(a)).toEqual(["Gym 2027-01-31"]);
  });

  // Bins goes out on Tuesdays; tomorrow's is moved to Jan 2. Break: Jan 2's gone from Coming up, though it still pings.
  it("shows a reminder you moved past its next date, and its next date", async () => {
    const a = await signedUp("America/New_York");
    await repeats(a, "Bins", [], { every: "week", weekdays: [2] }, { time: "20:00" });
    const bins = (await comingUp(a)).days.flatMap((day) => day.items)[0]?.reminder?.id ?? "";
    expect((await call(a, "POST", `/v1/reminders/${bins}/new-day`, { actionId: randomUUID(), day: "2027-01-02" })).statusCode).toBe(200);
    const january = { month: "2027-01", count: 0, days: [{ date: "2027-01-02", items: [{ type: "reminder", reminder: { id: bins } }] }] };
    expect(await comingUp(a)).toMatchObject({ days: [{ date: "2026-12-22", items: [{ type: "repeat" }] }], months: [january] });
  });
});

describe("Repeating in Coming up", () => {
  // "Each rule once, with who, its repeat and its next date." Break: one per date, promises or reminders left out, one
  // that stopped or ended still there, or another account's.
  it("lists every repeat that goes on once, soonest first", async () => {
    const [a, b] = [await signedUp("America/New_York"), await signedUp("America/New_York")];
    const june = await friend(a, "June");
    await repeats(a, "Dinner", [june], { every: "month", monthDay: 31 });
    await repeats(a, "Gym", [june], { every: "week", weekdays: [2] }, { time: "18:00" });
    await repeats(a, "Take vitamins", [], { every: "day" }, { time: "11:00" });
    await repeats(a, "Call June", [june], { every: "day", endsOn: startsOn });
    const stopped = await repeats(a, "Walk", [june], { every: "day" });
    expect((await call(a, "POST", `/v1/regulars/${stopped}/end`)).statusCode).toBe(200);
    await repeats(b, "Read", [], { every: "day" }, { time: "20:00" });
    accounts.clock.now = new Date("2026-12-15T15:00:00Z");
    expect((await comingUp(a)).repeating).toMatchObject([
      { text: "Gym", countsAs: "meet_up", friendIds: [june], words: "Every Tue", next: "2026-12-15" },
      { text: "Take vitamins", countsAs: null, friendIds: [], words: "Every day", next: "2026-12-15" },
      { text: "Dinner", countsAs: "meet_up", friendIds: [june], words: "Every month on the 31st", next: "2026-12-31" },
    ]);
    expect(await repeating(b)).toEqual(["Read 2026-12-15"]);
  });

  // As in a friend's own list. Break: `next` staying on today's once it's kept, or skipping today's while it's open.
  it("says today's date is next until you answer it", async () => {
    const a = await signedUp("America/New_York");
    const id = await repeats(a, "Gym", [await friend(a, "June")], monWedFri);
    expect(await repeating(a)).toEqual(["Gym 2026-12-14"]);
    const today = (await call(a, "GET", "/v1/today")).json<{ days: { bubbles: { id: string }[] }[] }>().days[0]?.bubbles[0]?.id ?? "";
    expect((await call(a, "POST", `/v1/bubbles/${today}/done`, { actionId: randomUUID() })).statusCode).toBe(200);
    expect(await repeating(a)).toEqual(["Gym 2026-12-16"]);
    expect((await call(a, "POST", `/v1/regulars/${id}/skip`, { actionId: randomUUID(), day: "2026-12-16" })).statusCode).toBe(200);
    expect(await repeating(a)).toEqual(["Gym 2026-12-18"]);
  });

  // Break: a repeat whose dates are hidden with its friend still listed, or its friend shown while deleted.
  it("leaves out one whose friend is in Recently deleted, until they're restored", async () => {
    const a = await signedUp("America/New_York");
    const [june, noah] = [await friend(a, "June"), await friend(a, "Noah")];
    await repeats(a, "Gym", [june], monWedFri);
    await repeats(a, "Call June", [], monWedFri, { friendIds: [june] });
    await repeats(a, "Lunch", [june, noah], monWedFri);
    expect((await call(a, "DELETE", `/v1/friends/${june}`)).statusCode).toBeLessThan(300);
    expect((await comingUp(a)).repeating.map(({ text, friendIds }) => [text, friendIds])).toEqual([["Lunch", [noah]]]);
    expect((await call(a, "POST", `/v1/friends/${june}/restore`)).statusCode).toBe(200);
    expect((await comingUp(a)).repeating.map(({ text }) => text)).toEqual(["Gym", "Call June", "Lunch"]);
  });

  // Both saved for Jan 20 and then made to repeat on the 20th. Break: Jan 20 still said to be next after its promise was
  // moved or its reminder deleted, though nothing is made for it again.
  it("passes over a first date you moved or deleted", async () => {
    const a = await signedUp("America/New_York");
    const june = await friend(a, "June");
    const monthly = { every: "month", monthDay: 20, startsOn: "2027-01-20" };
    const fromBubbleId = (await make(a, { text: "Dinner", day: "2027-01-20", friendIds: [june] })).json<{ id: string }>().id;
    await repeats(a, "Dinner", [june], monthly, { fromBubbleId });
    const saved = await call(a, "POST", "/v1/reminders", { actionId: randomUUID(), what: "Pay rent", happensOn: "2027-01-20" });
    const fromReminderId = saved.json<{ id: string }>().id;
    await repeats(a, "Pay rent", [], monthly, { fromReminderId });
    expect(await repeating(a)).toEqual(["Dinner 2027-01-20", "Pay rent 2027-01-20"]);
    await move(a, fromBubbleId, "2027-01-25");
    expect((await call(a, "DELETE", `/v1/reminders/${fromReminderId}`)).statusCode).toBeLessThan(300);
    expect(await repeating(a)).toEqual(["Dinner 2027-01-25", "Pay rent 2027-02-20"]);
    expect((await comingUp(a)).months.map((month) => month.days.map(shown))).toEqual([["01-25 Dinner"], ["02-20 Pay rent"]]);
  });
});

// "Coming up's next monthly one" (plan.md): dates are made 7 days ahead, so on Mon Dec 14 up to Mon Dec 21.
describe("a next date that isn't made yet", () => {
  const monthly = (monthDay: number) => ({ every: "month", monthDay });
  const months = async (who: Signed) => (await comingUp(who)).months.map(({ month, count, days }) => [month, count, days.map(shown)]);

  // Break: a monthly or every-2-weeks one missing until a week before, a month counting its reminders, or another
  // account's shown.
  it("is on its day as a repeat, in the 2 weeks or its month, and a month counts the promises", async () => {
    const [a, b] = [await signedUp("America/New_York"), await signedUp("America/New_York")];
    const june = await friend(a, "June");
    const id = await repeats(a, "Dinner", [june], monthly(22), { time: "19:00" });
    await repeats(a, "Call June", [june], monthly(5));
    await repeats(a, "Pay rent", [], monthly(1), { time: "09:00" });
    await repeats(a, "Swim", [june], { every: "week", interval: 2, weekdays: [5] });
    expect(await days(a)).toEqual(["12-18 Swim", "12-22 Dinner"]);
    expect(await months(a)).toEqual([["2027-01", 1, ["01-01 Pay rent", "01-05 Call June"]]]);
    const [item] = (await comingUp(a)).days[1]?.items ?? [];
    expect(item).toMatchObject({ type: "repeat", repeat: { id, friendIds: [june], words: "Every month on the 22nd", next: "2026-12-22" } });
    expect(await comingUp(b)).toMatchObject({ days: [], months: [], repeating: [] });
    // The job makes the 22nd's promise a week before, in its place.
    await topUpDates(pool, new Date("2026-12-15T07:05:00Z"), { pretendDays: false, onError: () => undefined });
    accounts.clock.now = new Date("2026-12-15T15:00:00Z");
    expect(await days(a)).toEqual(["12-18 Swim", "12-22 Dinner"]);
    expect((await comingUp(a)).days[1]?.items.map(({ type }) => type)).toEqual(["promise"]);
  });

  // Break: a date you moved past it hiding it, or hidden by it, or today's own date holding the next one back.
  it("is there with a made one you moved past it, and after today's", async () => {
    const a = await signedUp("America/New_York");
    const june = await friend(a, "June");
    await repeats(a, "Gym", [june], { every: "week", weekdays: [2] });
    await move(a, await idOf(a, "Gym"), "2027-01-04");
    expect([await days(a), await months(a)]).toEqual([["12-22 Gym"], [["2027-01", 1, ["01-04 Gym"]]]]);
    await repeats(a, "Dinner", [june], monthly(14));
    expect(await months(a)).toEqual([["2027-01", 2, ["01-04 Gym", "01-14 Dinner"]]]);
    expect((await comingUp(a)).months[0]?.days[1]?.items[0]?.repeat?.next).toBe("2027-01-14");
    expect(await repeating(a)).toEqual(["Dinner 2026-12-14", "Gym 2026-12-22"]);
  });

  // "Within a day: timed before untimed, earliest first" (specs/005-promises), then the reminders by next ping. Break: a
  // repeat's promise after the untimed ones or among the reminders, or its reminder in the order it was saved in, so it
  // jumps to another place once it's made.
  it("is in its day's order: promises by time, then reminders by ping", async () => {
    const a = await signedUp("America/New_York");
    const june = await friend(a, "June");
    await repeats(a, "Buy a card", [], monthly(22));
    await repeats(a, "Pay rent", [], monthly(22), { time: "21:00" });
    await repeats(a, "Water the plants", [], monthly(22), { time: "07:00" });
    const saved = { actionId: randomUUID(), what: "Take the bins out", pings: [{ day: "2026-12-22", time: "20:00" }] };
    expect((await call(a, "POST", "/v1/reminders", saved)).statusCode).toBe(201);
    await repeats(a, "Dinner", [june], monthly(22), { time: "19:00" });
    await repeats(a, "Read together", [june], monthly(22));
    await make(a, { text: "Run", day: "2026-12-22", friendIds: [june], time: "08:00" });
    await make(a, { text: "Call", day: "2026-12-22", friendIds: [june] });
    const inOrder = ["12-22 Run, Dinner, Call, Read together, Water the plants, Take the bins out, Pay rent, Buy a card"];
    expect(await days(a)).toEqual(inOrder);
    await topUpDates(pool, new Date("2026-12-15T07:05:00Z"), { pretendDays: false, onError: () => undefined });
    accounts.clock.now = new Date("2026-12-15T15:00:00Z");
    expect(await days(a)).toEqual(inOrder);
  });
});
