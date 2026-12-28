import { randomUUID } from "node:crypto";
import pg from "pg";
import { afterAll, beforeAll, beforeEach, describe, expect, it } from "vitest";
import { testAccounts, type TestAccounts } from "../support/accounts.js";
import { promiseHelpers, type Signed } from "../support/promises.js";

// "Every Tuesday from now" (specs/016-repeats, 7), on the real database: the rule changes, and every promise of it still
// open from today on. Expected answers from the spec, from Mon Dec 14 2026 at 10 AM in New York.
const pool = new pg.Pool({ connectionString: process.env.DATABASE_URL, max: 4 });
let accounts: TestAccounts;
const { call, signedUp, friend } = promiseHelpers(() => accounts);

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
const weekly = (...weekdays: number[]) => ({ every: "week", weekdays, startsOn });
// Saves "Gym" on Mondays, Tuesdays and Thursdays unless it says otherwise, and gives the repeat's id.
const gym = async (who: Signed, friendIds: string[], body: object = {}): Promise<string> => {
  const sent = { actionId: randomUUID(), makes: "promise", friendIds, text: "Gym", countsAs: "meet_up", place: "The Y", repeat: weekly(1, 2, 4), ...body };
  const made = await call(who, "POST", "/v1/regulars", sent);
  expect(made.statusCode).toBe(201);
  return made.json<{ regular: { id: string } }>().regular.id;
};
const change = (who: Signed, id: string, body: object) => call(who, "PATCH", `/v1/regulars/${id}`, body);
const changed = async (who: Signed, id: string, body: object) => {
  const answer = await change(who, id, body);
  expect(answer.statusCode).toBe(200);
  return answer.json<{ regular: object; dates: string[] }>();
};
interface Shown {
  id: string;
  day: string;
  text: string;
  time: string | null;
  place: string | null;
  countsAs: string;
  friends: { id: string }[];
  reminder: { on: boolean; pings: { time: string }[] } | null;
}
const shown = async (who: Signed) =>
  (await call(who, "GET", "/v1/today")).json<{ days: { bubbles: Shown[] }[] }>().days.flatMap((day) => day.bubbles);
const lines = async (who: Signed) =>
  (await shown(who)).map((b) => [b.day.slice(8), b.text, b.time, b.place, b.countsAs].filter((part) => part !== null).join(" "));
const idOn = async (who: Signed, day: number) => (await shown(who)).find((b) => b.day.endsWith(String(day)))?.id ?? "";
const moved = async (who: Signed, from: number, to: number) => {
  const answer = await call(who, "PATCH", `/v1/bubbles/${await idOn(who, from)}`, { actionId: randomUUID(), day: `2026-12-${String(to)}` });
  expect(answer.statusCode).toBe(200);
};

describe("PATCH /v1/regulars/:id, for a promise", () => {
  // Break: only later dates changed, a kept one rewritten, a moved one put back on its day, or another account's changed.
  it("changes today's open one and every later one, never one you kept", async () => {
    const [a, b] = [await signedUp("America/New_York"), await signedUp("America/New_York")];
    const id = await gym(a, [await friend(a, "June")]);
    expect((await call(a, "POST", `/v1/bubbles/${await idOn(a, 15)}/done`, { actionId: randomUUID() })).statusCode).toBe(200);
    await moved(a, 17, 18);
    expect((await change(b, id, { text: "Swim" })).statusCode).toBe(404);
    const answer = await changed(a, id, { text: "Swim", time: "18:00", place: "The pool", details: "Bring goggles" });
    expect(answer.regular).toMatchObject({ text: "Swim", time: "18:00", place: "The pool", details: "Bring goggles", words: "Mon, Tue, Thu" });
    expect(await lines(a)).toEqual(["14 Swim 18:00 The pool meet_up", "15 Gym The Y meet_up", "18 Swim 18:00 The pool meet_up"]);
    // Its date on Dec 21, past Today's 7 days, is changed too.
    accounts.clock.now = new Date("2026-12-15T15:00:00Z");
    expect((await lines(a)).at(-1)).toBe("21 Swim 18:00 The pool meet_up");
    // A call has no place, so changing the kind empties it; no time is any time. Monday's, now late, stays as it was.
    await changed(a, id, { countsAs: "call", remove: ["time"] });
    expect(await lines(a)).toEqual(["14 Swim 18:00 The pool meet_up", "18 Swim call", "21 Swim call"]);
  });

  // Break: the place left on the rule, so later dates get it again, or on a date already made; or one place kept and
  // emptied at once.
  it("empties the place on every open date and on the ones after", async () => {
    const a = await signedUp("America/New_York");
    const id = await gym(a, [await friend(a, "June")], { repeat: weekly(1, 2) });
    expect((await change(a, id, { place: "The pool", remove: ["place"] })).json()).toEqual({ error: "bad_request" });
    expect(await lines(a)).toEqual(["14 Gym The Y meet_up", "15 Gym The Y meet_up"]);
    expect((await changed(a, id, { remove: ["time", "place"] })).regular).toMatchObject({ time: null, place: null });
    expect(await lines(a)).toEqual(["14 Gym meet_up", "15 Gym meet_up"]);
    await changed(a, id, { repeat: weekly(1, 3) });
    expect(await lines(a)).toEqual(["14 Gym meet_up", "16 Gym meet_up"]);
  });

  // "A new repeat (Tue to Thu) remakes the dates after today. Today's date never changes day." Break: today's promise gone
  // or moved, a moved one put back or doubled, or a kept one gone with its stars.
  it("makes the dates after today again for a new repeat", async () => {
    const a = await signedUp("America/New_York");
    const id = await gym(a, [await friend(a, "June")], { repeat: weekly(1, 2, 3) });
    const [today, tuesday] = [await idOn(a, 14), await idOn(a, 15)];
    await moved(a, 15, 18);
    expect((await call(a, "POST", `/v1/bubbles/${await idOn(a, 16)}/done`, { actionId: randomUUID() })).statusCode).toBe(200);
    const thursdays = await changed(a, id, { repeat: weekly(4) });
    expect(thursdays).toMatchObject({ regular: { words: "Every Thu" }, dates: ["2026-12-14", "2026-12-16", "2026-12-17", "2026-12-18"] });
    expect(await idOn(a, 14)).toBe(today);
    const daily = await changed(a, id, { repeat: { every: "day", startsOn } });
    expect(daily.dates).toEqual([14, 15, 16, 17, 18, 19, 20, 21].map((day) => `2026-12-${String(day)}`));
    expect([await idOn(a, 14), await idOn(a, 18)]).toEqual([today, tuesday]);
  });

  // On Monday, Tuesdays become Mondays: with today as its first date there's one today, as on a new repeat; first date
  // unchanged, it starts next Monday. Break: today's promise missing, or one appearing that nobody asked for.
  it("makes one today only when it's told to start today", async () => {
    const a = await signedUp("America/New_York");
    const june = await friend(a, "June");
    const later = await gym(a, [june], { repeat: { ...weekly(2), startsOn: "2026-12-15" } });
    expect((await changed(a, later, { repeat: weekly(1) })).dates).toEqual(["2026-12-14", "2026-12-21"]);
    const id = await gym(a, [june], { repeat: weekly(3) });
    accounts.clock.now = new Date("2026-12-15T15:00:00Z");
    // Only today is left before it ends, and today has no promise of it to keep: refused, or the repeat would be over.
    expect((await change(a, id, { repeat: { ...weekly(2), endsOn: "2026-12-15" } })).statusCode).toBe(400);
    expect((await changed(a, id, { repeat: weekly(2) })).dates).toEqual(["2026-12-22"]);
    // With one today, ending it today keeps that one.
    const today = await gym(a, [june], { repeat: { ...weekly(2), startsOn: "2026-12-15" } });
    expect((await changed(a, today, { repeat: { ...weekly(2), startsOn: "2026-12-15", endsOn: "2026-12-15" } })).dates).toEqual(["2026-12-15"]);
  });

  // "Before its day … nobody is taken off on its day" (specs/005-promises). Break: Noah taken off today's promise, so its
  // miss with him never counts, left on later ones, or lost for good because he's in Recently deleted.
  it("changes who it's with, and keeps everyone on today's", async () => {
    const a = await signedUp("America/New_York");
    const [june, noah, sam] = [await friend(a, "June"), await friend(a, "Noah"), await friend(a, "Sam")];
    const id = await gym(a, [june, noah], { repeat: weekly(1, 2) });
    const on = async () => (await shown(a)).map((bubble) => bubble.friends.map((f) => f.id));
    expect((await changed(a, id, { friendIds: [sam, june] })).regular).toMatchObject({ friendIds: [sam, june] });
    expect((await on()).map((ids) => [...ids].sort())).toEqual([[june, noah, sam].sort(), [june, sam].sort()]);
    await call(a, "DELETE", `/v1/friends/${sam}`);
    expect((await changed(a, id, { friendIds: [noah] })).regular).toMatchObject({ friendIds: [noah] });
    expect((await on())[1]).toEqual([noah]);
    await call(a, "POST", `/v1/friends/${sam}/restore`);
    expect(new Set((await on())[1])).toEqual(new Set([noah, sam]));
  });

  // A one-time promise's Remind me follows gaining or losing its time (Tim, 2026-12-21) unless you switched it. Break: a
  // promise at 6 PM with no ping, one pinging at its old time, or your own off switched on.
  it("moves its reminders with its time", async () => {
    const a = await signedUp("America/New_York");
    const id = await gym(a, [await friend(a, "June")], { repeat: weekly(2) });
    const reminder = async () => (await shown(a))[0]?.reminder;
    expect(await reminder()).toMatchObject({ on: false, pings: [{ time: "09:00" }] });
    expect((await changed(a, id, { time: "18:00" })).regular).toMatchObject({ remind: { on: true, pings: null } });
    expect(await reminder()).toMatchObject({ on: true, pings: [{ time: "17:00" }] });
    await changed(a, id, { remind: { on: false } });
    await changed(a, id, { time: "19:00" });
    expect(await reminder()).toMatchObject({ on: false, pings: [{ time: "18:00" }] });
  });

  // A new time keeps what you set on one date, as on a one-time promise (Tim, 2026-12-21). Break: a reminder you switched
  // off on one date back on, or one still pinging for the time that date had by itself.
  it("keeps the switch you set on one date, and moves the ping of one with its own time", async () => {
    const a = await signedUp("America/New_York");
    const id = await gym(a, [await friend(a, "June")], { repeat: weekly(2, 4), time: "18:00" });
    const reminders = async () => (await shown(a)).map((b) => [b.time, b.reminder?.on, ...(b.reminder?.pings ?? []).map((p) => p.time)]);
    const own = await pool.query<{ id: string }>("select id from reminders where promise_id = $1", [await idOn(a, 15)]);
    expect((await call(a, "PATCH", `/v1/reminders/${own.rows[0]?.id ?? ""}`, { on: false })).statusCode).toBe(200);
    const later = await call(a, "PATCH", `/v1/bubbles/${await idOn(a, 17)}`, { actionId: randomUUID(), time: "20:00" });
    expect(later.statusCode).toBe(200);
    expect(await reminders()).toEqual([["18:00", false, "17:00"], ["20:00", true, "19:00"]]);
    // The time the rule already has: only the date with its own changes.
    await changed(a, id, { time: "18:00" });
    expect(await reminders()).toEqual([["18:00", false, "17:00"], ["18:00", true, "17:00"]]);
    await changed(a, id, { time: "19:00" });
    expect(await reminders()).toEqual([["19:00", false, "18:00"], ["19:00", true, "18:00"]]);
  });

  // Break: the pings you picked for the repeat ringing after its new, earlier time, or gone once it has no time.
  it("moves the repeat's own pings with its time, and keeps them without one", async () => {
    const a = await signedUp("America/New_York");
    const pings = [{ daysBefore: 1, time: "20:00" }, { daysBefore: 0, time: "09:00" }, { daysBefore: 0, time: "17:30" }];
    const id = await gym(a, [await friend(a, "June")], { repeat: weekly(4), time: "18:00", remind: { on: true, pings } });
    // Ten hours earlier: the 9 AM ping is now at 11 PM the night before.
    const earlier = { on: true, pings: [{ daysBefore: 1, time: "10:00" }, { daysBefore: 1, time: "23:00" }, { daysBefore: 0, time: "07:30" }] };
    const made = { on: true, pings: [{ day: "2026-12-16", time: "10:00" }, { day: "2026-12-16", time: "23:00" }, { day: "2026-12-17", time: "07:30" }] };
    for (const body of [{ time: "08:00" }, { remove: ["time"] }]) {
      expect((await changed(a, id, body)).regular).toMatchObject({ remind: earlier });
      expect((await shown(a))[0]?.reminder).toMatchObject(made);
    }
  });

  // Break: this week's promise on the default for its new time while next week's keeps the ping you picked, because yours
  // was the default's too (9 AM with no time). One at the usual time of a promise with a time isn't a pick (Tim,
  // 2026-12-27: part-of-day-repeats.test.ts).
  it("keeps a ping you picked on every date when it gains or loses its time", async () => {
    const a = await signedUp("America/New_York");
    const june = await friend(a, "June");
    const picked = (time: string) => ({ remind: { on: true, pings: [{ daysBefore: 0, time }] } });
    const morning = await gym(a, [june], { repeat: weekly(2), ...picked("09:00") });
    const evening = await gym(a, [june], { repeat: weekly(4), time: "18:00", ...picked("17:30") });
    expect((await changed(a, morning, { time: "18:00" })).regular).toMatchObject(picked("09:00"));
    expect((await changed(a, evening, { remove: ["time"] })).regular).toMatchObject(picked("17:30"));
    expect((await shown(a)).map((b) => [b.time, b.reminder?.on, b.reminder?.pings.map((p) => p.time)])).toEqual([["18:00", true, ["09:00"]], [null, true, ["17:30"]]]);
  });

  // "A kept one is never changed", also the part of a friend now in Recently deleted. Break: their part gone for good, so
  // restoring them no longer shows it.
  it("keeps a date with a deleted friend's finished part under a new repeat", async () => {
    const a = await signedUp("America/New_York");
    const [june, leo] = [await friend(a, "June"), await friend(a, "Leo")];
    const id = await gym(a, [june, leo], { repeat: weekly(4) });
    const thursday = await idOn(a, 17);
    expect((await call(a, "POST", `/v1/bubbles/${thursday}/done`, { actionId: randomUUID(), friendIds: [leo] })).statusCode).toBe(200);
    await call(a, "DELETE", `/v1/friends/${leo}`);
    expect((await changed(a, id, { repeat: weekly(6) })).dates).toEqual(["2026-12-17", "2026-12-19"]);
    expect(await idOn(a, 17)).toBe(thursday);
  });

  // Break: a promise saved that its card would refuse, someone else's friend put on it, or a reminder given a kind.
  it("refuses what a promise can't be, and changes nothing", async () => {
    const [a, b] = [await signedUp("America/New_York"), await signedUp("America/New_York")];
    const june = await friend(a, "June");
    const id = await gym(a, [june], { countsAs: "call", place: undefined, repeat: weekly(2) });
    const refused = async (body: object, of = id) => {
      const answer = await change(a, of, body);
      return [answer.statusCode, answer.json<{ error: string }>().error];
    };
    const bad = [400, "bad_request"];
    for (const body of [{ friendIds: [] }, { friendIds: [june, june] }, { text: "a".repeat(41) }, { place: "The Y" }]) {
      expect(await refused({ details: "Bring shoes", ...body })).toEqual(bad);
    }
    expect(await refused({ repeat: { ...weekly(2), endsOn: "2026-12-14" } })).toEqual(bad);
    expect(await refused({ repeat: { ...weekly(2), startsOn: "2026-12-13" } })).toEqual([400, "past_day"]);
    expect(await refused({ friendIds: [await friend(b, "Noah")] })).toEqual([404, "not_found"]);
    expect(await lines(a)).toEqual(["15 Gym call"]);
    const reminder = { actionId: randomUUID(), makes: "reminder", friendIds: [], text: "Take vitamins", repeat: weekly(2) };
    const vitamins = (await call(a, "POST", "/v1/regulars", reminder)).json<{ regular: { id: string } }>().regular.id;
    for (const body of [{ countsAs: "call" }, { place: "Home" }, { remove: ["place"] }, { friendIds: [june, randomUUID()] }]) expect(await refused(body, vitamins)).toEqual(bad);
  });
});
