import { randomBytes, randomUUID } from "node:crypto";
import pg from "pg";
import { afterAll, beforeAll, beforeEach, describe, expect, it } from "vitest";
import type { Apns, Note } from "../../src/modules/reminders/apns.js";
import { sendOwnNotes } from "../../src/modules/reminders/own-notes.js";
import { testAccounts, type TestAccounts } from "../support/accounts.js";
import { dueBubble } from "../support/due-friend.js";
import { promiseHelpers, type Signed } from "../support/promises.js";

// Nudge's own notifications from the each-minute job (specs/012-reminders, spec 9; tasks S7), on the real database
// with a fake APNs and a fake clock. Mon Dec 14 2026 in New York: 8 PM is 01:00 UTC on the 15th, 6 PM is 23:00 UTC.
const pool = new pg.Pool({ connectionString: process.env.DATABASE_URL, max: 4 });
let accounts: TestAccounts;
const { call, signedUp, friend, make } = promiseHelpers(() => accounts);

beforeAll(async () => {
  accounts = await testAccounts(pool);
  accounts.clock.now = new Date("2026-12-14T15:00:00Z");
});
afterAll(async () => {
  await accounts.app.close();
  await pool.end();
});

// Apple, faked: what each phone was sent.
let pushed: { token: string; note: Note }[] = [];
const fake: Apns = {
  async send(device, note) {
    await new Promise((resolve) => setTimeout(resolve, 20));
    pushed.push({ token: device.token, note });
    return { status: "sent" };
  },
  close() {},
};
beforeEach(() => {
  pushed = [];
});

const at = (iso: string) => new Date(iso);
const rethrow = (error: unknown) => {
  throw error;
};
const notes = (now: Date, apns: Apns = fake, db: pg.Pool = pool, report: (error: unknown, userId: string) => void = rethrow) =>
  sendOwnNotes(db, apns, now, report);
// Someone in New York, signed up (an open) at 10 AM, with a phone: what their phone was sent.
const person = async (): Promise<{ who: Signed; got: () => Note[] }> => {
  const who = await signedUp("America/New_York");
  const token = randomBytes(32).toString("hex");
  await call(who, "POST", "/v1/devices", { token, environment: "sandbox" });
  return { who, got: () => pushed.filter((p) => p.token === token).map((p) => p.note) };
};
const settings = (who: Signed, notifications: object) => call(who, "PATCH", "/v1/me", { notifications });

describe("the evening review", () => {
  // Spec 9: the evening before, at 8 PM, one lists tomorrow's promises; tasks: once. Break: sent every minute of the
  // hour, or before its time.
  it("lists tomorrow's promises at 8 PM, once", async () => {
    const { who, got } = await person();
    const noah = await friend(who, "Noah");
    await make(who, { text: "Dinner", friendIds: [noah], day: "2026-12-15", time: "19:00" });
    await make(who, { text: "Gym", friendIds: [await friend(who, "Sam")], day: "2026-12-15", time: "07:00" });
    await notes(at("2026-12-15T00:59:20Z"));
    await notes(at("2026-12-15T01:00:20Z"));
    await notes(at("2026-12-15T01:01:20Z"));
    expect(got()).toEqual([
      { title: "Tomorrow: Gym with Sam, and 1 more plan", body: "Moving or calling off a promise tonight won't count against you.", open: "tomorrow" },
    ]);
  });

  // Tasks S7: none with nothing tomorrow; spec 10: its own switch and time. Break: an empty "Tomorrow:", the switch or
  // the time from Settings ignored.
  it("follows Settings, and says nothing with nothing tomorrow", async () => {
    const empty = await person();
    const late = await person();
    const off = await person();
    for (const { who } of [late, off]) await make(who, { text: "Gym", friendIds: [await friend(who, "Sam")], day: "2026-12-15" });
    await settings(late.who, { reviewAt: "21:30" });
    await settings(off.who, { reviewOn: false });
    await notes(at("2026-12-15T01:00:20Z"));
    expect([empty.got(), late.got(), off.got()]).toEqual([[], [], []]);
    await notes(at("2026-12-15T02:30:20Z"));
    expect(late.got().map((n) => n.title)).toEqual(["Tomorrow: Gym with Sam"]);
  });

  // Acceptance: two runs at the same moment send one. Break: the day marked after sending, not before.
  it("sends once when two runs go at once", async () => {
    const { who, got } = await person();
    await make(who, { text: "Gym", day: "2026-12-15" });
    await Promise.all([notes(at("2026-12-15T01:00:20Z")), notes(at("2026-12-15T01:00:20Z"))]);
    expect(got()).toHaveLength(1);
  });
});

describe("a review after midnight", () => {
  // From /code-review: set for 2:30 AM, its hour runs past 3 AM, when the Nudge day changes. It's Monday's review
  // (Tuesday's promises) at 2:30 and still Monday's at 3:10. Break: the day taken from now, so 3:00 sends a second one
  // for Wednesday.
  it("goes once across 3 AM", async () => {
    const { who, got } = await person();
    await settings(who, { reviewAt: "02:30" });
    const sam = await friend(who, "Sam");
    await make(who, { text: "Gym", friendIds: [sam], day: "2026-12-15" });
    await make(who, { text: "Swim", friendIds: [sam], day: "2026-12-16" });
    await notes(at("2026-12-15T07:30:20Z"));
    await notes(at("2026-12-15T08:10:20Z"));
    expect(got().map((n) => n.title)).toEqual(["Tomorrow: Gym with Sam"]);
  });
});

describe("who is due", () => {
  // Spec 9: the evening before, who is due tomorrow. Leo is due Tuesday; Mom on Wednesday; Sam on Tuesday with a promise
  // tonight, which stands in for his due day; Priya on Tuesday with the promise that's listed. Break: someone due another
  // day named, or a friend with a promise named as due beside it.
  it("is in the review, without friends you've promised something", async () => {
    const { who, got } = await person();
    const [leo, mom, sam, priya] = [await friend(who, "Leo"), await friend(who, "Mom"), await friend(who, "Sam"), await friend(who, "Priya")];
    const due = (friendId: string, on: string) => dueBubble(pool, who.id, friendId, "2026-12-08", on);
    for (const friendId of [leo, sam, priya]) await due(friendId, "2026-12-15");
    await due(mom, "2026-12-16");
    await make(who, { text: "Dinner", friendIds: [sam], day: "2026-12-14" });
    await make(who, { text: "Basketball", friendIds: [priya], day: "2026-12-15" });
    await notes(at("2026-12-15T01:00:20Z"));
    expect(got()).toEqual([
      {
        title: "Tomorrow: Basketball with Priya, and Leo is due",
        body: "Moving or calling off a promise tonight won't count against you.",
        open: "tomorrow",
      },
    ]);
  });

  // Spec 9: at 6 PM on the due day, if you haven't caught up. Leo due today; Mom due today and called; Sam due today with
  // a promise for today, so the promise is named and Sam isn't; Noah late since Sunday. Break: sent for a friend you've
  // caught up with, for a late one, or for one whose bubble isn't on Today.
  it("comes at 6 PM on the day, only for those you haven't caught up with", async () => {
    const { who, got } = await person();
    const [leo, mom, sam, noah] = [await friend(who, "Leo"), await friend(who, "Mom"), await friend(who, "Sam"), await friend(who, "Noah")];
    for (const friendId of [leo, mom, sam]) await dueBubble(pool, who.id, friendId, "2026-12-07", "2026-12-14");
    await dueBubble(pool, who.id, noah, "2026-12-07", "2026-12-13");
    await call(who, "POST", `/v1/friends/${mom}/caught-up`, { id: randomUUID(), countsAs: "call" });
    await make(who, { text: "Basketball", friendIds: [sam], day: "2026-12-14" });
    await notes(at("2026-12-14T23:00:20Z"));
    await notes(at("2026-12-14T23:01:20Z"));
    expect(got()).toEqual([
      { title: "Promised for today: Basketball with Sam, and Leo is due", body: "If you've done it, tap Did it in Nudge.", open: "today" },
    ]);
  });

  // From /code-review: Leo and Mom are both due today, and Leo is already late because of a promise for Saturday. Break:
  // "a call is enough" for Leo, which doesn't end the promise, or two that disagree about what's enough.
  it("isn't about a friend who is already late because of a promise", async () => {
    const { who, got } = await person();
    const [leo, mom] = [await friend(who, "Leo"), await friend(who, "Mom")];
    for (const friendId of [leo, mom]) await dueBubble(pool, who.id, friendId, "2026-12-07", "2026-12-14");
    accounts.clock.now = new Date("2026-12-10T15:00:00Z");
    await make(who, { friendIds: [leo], day: "2026-12-12" });
    accounts.clock.now = new Date("2026-12-14T15:00:00Z");
    await notes(at("2026-12-14T23:00:20Z"));
    expect(got()).toEqual([
      { title: "Mom is due today", body: "Anything you do for Mom counts.", open: "today" },
      { title: "Today is the last day to save your 6-day flame", body: "Do what you promised Leo to save it.", open: "today" },
    ]);
  });

  // Spec 9 (Tim, 2026-12-28): 6 PM names today's open promises with no reminder today. Call Leo has no time of day, and
  // Swim's only reminder was yesterday's; Gym's comes at 8 PM, Dinner's was turned off by hand, Lunch is kept, and Run is
  // tomorrow's. Break: two notifications about one promise, one you silenced, or one kept or not for today.
  it("names today's open promises with no reminder today", async () => {
    const { who, got } = await person();
    const sam = await friend(who, "Sam");
    const today = { friendIds: [sam], day: "2026-12-14" };
    accounts.clock.now = new Date("2026-12-13T15:00:00Z");
    await make(who, { ...today, text: "Swim", time: "07:00", reminder: { pings: [{ day: "2026-12-13", time: "20:00" }] } });
    accounts.clock.now = new Date("2026-12-14T15:00:00Z");
    await make(who, { ...today, text: "Call", friendIds: [await friend(who, "Leo")], countsAs: "call" });
    await make(who, { ...today, text: "Gym", time: "21:00" });
    const dinner = (await make(who, { ...today, text: "Dinner", time: "20:00" })).json<{ reminder: { id: string } }>();
    await call(who, "PATCH", `/v1/reminders/${dinner.reminder.id}`, { on: false });
    const lunch = (await make(who, { ...today, text: "Lunch" })).json<{ id: string }>();
    await call(who, "POST", `/v1/bubbles/${lunch.id}/done`, { actionId: randomUUID() });
    await make(who, { ...today, text: "Run", day: "2026-12-15" });
    await notes(at("2026-12-14T23:00:20Z"));
    expect(got()).toEqual([
      { title: "Promised for today: Swim with Sam, and 1 more plan", body: "If you've done one, tap Did it in Nudge.", open: "today" },
    ]);
  });

  // The same promises one at a time, so each is seen to be named or left out by itself. "Evening" pinged at 5 PM already.
  // Break: a reminder that has come counted as none, so 6 PM repeats it.
  it("leaves out a promise whose reminder has already come today", async () => {
    const reminded = await person();
    const evening = (
      await make(reminded.who, { text: "Dinner", friendIds: [await friend(reminded.who, "Sam")], day: "2026-12-14", partOfDay: "evening" })
    ).json<{ reminder: { id: string } }>();
    await pool.query("update reminder_pings set sent_at = '2026-12-14T22:00:00Z' where reminder_id = $1", [evening.reminder.id]);
    const plain = await person();
    await make(plain.who, { text: "Call", friendIds: [await friend(plain.who, "Leo")], day: "2026-12-14", countsAs: "call" });
    await notes(at("2026-12-14T23:00:20Z"));
    expect([reminded.got(), plain.got()]).toEqual([
      [],
      [{ title: "Promised for today: Call Leo", body: "If you've done it, tap Did it in Nudge.", open: "today" }],
    ]);
  });

  // Moved to today at 2 PM, Leo's own 9 AM ping would be in the past, so Nudge drops it and the row goes off; and Mom's 9 AM
  // one never went out (the server was down). Break: either taken for a reminder of its own, so nothing comes all day.
  it("names a promise whose own reminder won't come today", async () => {
    const moved = await person();
    const aCall = { text: "Call", countsAs: "call" };
    const leo = (
      await make(moved.who, { ...aCall, friendIds: [await friend(moved.who, "Leo")], day: "2026-12-18", reminder: { on: true } })
    ).json<{ id: string }>();
    const missed = await person();
    accounts.clock.now = new Date("2026-12-13T15:00:00Z");
    await make(missed.who, { ...aCall, friendIds: [await friend(missed.who, "Mom")], day: "2026-12-14", partOfDay: "morning" });
    accounts.clock.now = new Date("2026-12-14T19:00:00Z");
    expect((await call(moved.who, "PATCH", `/v1/bubbles/${leo.id}`, { day: "2026-12-14", actionId: randomUUID() })).statusCode).toBe(200);
    await notes(at("2026-12-14T23:00:20Z"));
    const body = "If you've done it, tap Did it in Nudge.";
    expect([moved.got(), missed.got()]).toEqual([
      [{ title: "Promised for today: Call Leo", body, open: "today" }],
      [{ title: "Promised for today: Call Mom", body, open: "today" }],
    ]);
  });

  // Spec 10: it shares Due today's switch, and an empty day sends nothing. Break: a promise named with the switch off, or
  // an empty "Promised for today:".
  it("follows Due today's switch, and says nothing on an empty day", async () => {
    const off = await person();
    const empty = await person();
    await make(off.who, { text: "Gym", friendIds: [await friend(off.who, "Sam")], day: "2026-12-14" });
    await settings(off.who, { stillOpenOn: false });
    await notes(at("2026-12-14T23:00:20Z"));
    expect([off.got(), empty.got()]).toEqual([[], []]);
  });
});

describe("the flame's two", () => {
  const lastDay = (names: string, days: number): Note => ({
    title: `Today is the last day to save your ${String(days)}-day flame`,
    body: `Anything you do for ${names} counts.`,
    open: "today",
  });
  const save = (names: string, days: number): Note => ({
    title: "Your flame is going out",
    body: `Catch up with ${names} today and it stays at ${String(days)}.`,
    open: "today",
  });
  // Leo, caught up on Mon Dec 7 and due on Fri Dec 11: a flame of 5, then Saturday, Sunday and Monday are the first,
  // second and third day late.
  const withLeoLate = async () => {
    const someone = await person();
    const leo = await friend(someone.who, "Leo");
    await dueBubble(pool, someone.who.id, leo, "2026-12-07", "2026-12-11");
    return { ...someone, leo };
  };
  const caughtUp = (who: Signed, friendId: string) =>
    call(who, "POST", `/v1/friends/${friendId}/caught-up`, { id: randomUUID(), countsAs: "call" });

  // Spec 9: 6 PM on the second day late, 10 AM on the third, each once, and both after 3 days without an open. Break: a
  // day early or late, sent again a minute later, or quiet for the very people whose flame is going out.
  it("come on the second day late and the third, though Nudge hasn't been opened", async () => {
    const { who, got } = await withLeoLate();
    await pool.query("update users set opened_at = '2026-12-08T15:00:00Z' where id = $1", [who.id]);
    await notes(at("2026-12-12T23:00:20Z"));
    await notes(at("2026-12-13T15:00:20Z"));
    expect(got()).toEqual([]);
    await notes(at("2026-12-13T23:00:20Z"));
    await notes(at("2026-12-13T23:01:20Z"));
    expect(got()).toEqual([lastDay("Leo", 5)]);
    await notes(at("2026-12-14T15:00:20Z"));
    await notes(at("2026-12-14T15:01:20Z"));
    await notes(at("2026-12-14T23:00:20Z"));
    await notes(at("2026-12-15T15:00:20Z"));
    expect(got()).toEqual([lastDay("Leo", 5), save("Leo", 5)]);
  });

  // Spec 10: one switch for both; and nobody late, nothing to say. Break: the switch ignored, or a flame that's safe
  // named as going out.
  it("follow their switch, and stop once you've caught up", async () => {
    const off = await withLeoLate();
    await settings(off.who, { checkInWarningOn: false });
    const safe = await withLeoLate();
    await caughtUp(safe.who, safe.leo);
    await notes(at("2026-12-14T15:00:20Z"));
    await notes(at("2026-12-14T23:00:20Z"));
    expect([off.got(), safe.got()]).toEqual([[], []]);
  });

  // Specs/008-stars-streak: one save a calendar month. Saved with Leo on Monday Dec 14; Mom's third day late is Friday
  // Dec 18, and the flame goes out that day. Break: 10 AM offering a save that's used.
  it("has no 10 AM one once this month's save is used", async () => {
    const { who, leo, got } = await withLeoLate();
    const mom = await friend(who, "Mom");
    await dueBubble(pool, who.id, mom, "2026-12-07", "2026-12-15");
    await caughtUp(who, leo);
    await notes(at("2026-12-17T23:00:20Z"));
    await notes(at("2026-12-18T15:00:20Z"));
    // Paused on 5 from Saturday to Monday, 6 on Tuesday (Mom's due day), then paused again.
    expect(got()).toEqual([lastDay("Mom", 6)]);
  });

  // From /code-review and specs/008-stars-streak, "Coming back": Leo is late because of a promise for Friday, which a call
  // doesn't end. Break: "a call is enough", and the flame gone though you called.
  it("ask for the promise when a call isn't enough, and keeping it saves the flame", async () => {
    const { who, got } = await person();
    const leo = await friend(who, "Leo");
    await dueBubble(pool, who.id, leo, "2026-12-07", "2027-01-04");
    accounts.clock.now = new Date("2026-12-10T15:00:00Z");
    const promise = (await make(who, { friendIds: [leo], day: "2026-12-11" })).json<{ id: string }>();
    accounts.clock.now = new Date("2026-12-14T15:00:00Z");
    await notes(at("2026-12-13T23:00:20Z"));
    await caughtUp(who, leo);
    await notes(at("2026-12-14T15:00:20Z"));
    expect(got().map((n) => n.body)).toEqual(["Do what you promised Leo to save it.", "Do what you promised Leo today and it stays at 5."]);
    await call(who, "POST", `/v1/bubbles/${promise.id}/done`, { actionId: randomUUID() });
    const { streak } = (await call(who, "GET", "/v1/today")).json<{ streak: unknown }>();
    expect(streak).toMatchObject({ days: 5, flame: "paused", save: { savedToday: true } });
  });

  // From /code-review: Leo's due day, Friday, was missed first, then a promise for Saturday. Break: "catch up with Leo", as
  // the call uses the save and the flame still goes out on Tuesday, three days after the promise.
  it("ask for a promise missed after the due day too", async () => {
    const { who, leo, got } = await withLeoLate();
    accounts.clock.now = new Date("2026-12-10T15:00:00Z");
    const promise = (await make(who, { friendIds: [leo], day: "2026-12-12" })).json<{ id: string }>();
    accounts.clock.now = new Date("2026-12-14T15:00:00Z");
    await notes(at("2026-12-13T23:00:20Z"));
    await notes(at("2026-12-14T15:00:20Z"));
    expect(got().map((n) => n.body)).toEqual(["Do what you promised Leo to save it.", "Do what you promised Leo today and it stays at 5."]);
    await call(who, "POST", `/v1/bubbles/${promise.id}/done`, { actionId: randomUUID() });
    expect((await call(who, "GET", "/v1/today")).json<{ streak: unknown }>().streak).toMatchObject({ days: 5, late: [], save: { savedToday: true } });
  });

  // From /code-review: Monday is Leo's third day late, with the save unused, and Mom's second. Leaving Mom out would put
  // the flame out on Tuesday. Break: nothing about Mom on Monday, or Leo, who is still needed today, left out at 6 PM.
  it("names a friend on the second day though another is on the third", async () => {
    const { who, got } = await withLeoLate();
    await dueBubble(pool, who.id, await friend(who, "Mom"), "2026-12-07", "2026-12-12");
    await notes(at("2026-12-14T15:00:20Z"));
    await notes(at("2026-12-14T23:00:20Z"));
    expect(got()).toEqual([
      save("Leo", 5),
      { title: "Today is the last day to save your 5-day flame", body: "Do something for Leo & Mom. Anything counts.", open: "today" },
    ]);
  });

  // Both 6 PM ones on one day, about different friends. Break: one marking the other's day as sent.
  it("comes beside who is due the same evening", async () => {
    const { who, got } = await withLeoLate();
    await dueBubble(pool, who.id, await friend(who, "Mom"), "2026-12-07", "2026-12-13");
    accounts.clock.now = new Date("2026-12-13T15:00:00Z");
    await call(who, "PUT", "/v1/me", { timeZone: "America/New_York" });
    accounts.clock.now = new Date("2026-12-14T15:00:00Z");
    await notes(at("2026-12-13T23:00:20Z"));
    expect(got()).toEqual([{ title: "Mom is due today", body: "Anything you do for Mom counts.", open: "today" }, lastDay("Leo", 5)]);
  });
});

describe("going quiet", () => {
  // Spec 9 and acceptance: after 3 days without opening Nudge, the review goes quiet, and comes back on the next open. Opened Monday 10 AM; Thursday 8 PM is over 72 hours on. Break: the quiet rule missing, or kept
  // after an open (PUT /v1/me on launch).
  it("stops after 3 days without an open, and comes back on the next", async () => {
    const { who, got } = await person();
    await make(who, { text: "Gym", friendIds: [await friend(who, "Sam")], day: "2026-12-18" });
    await notes(at("2026-12-18T01:00:20Z"));
    expect(got()).toEqual([]);
    accounts.clock.now = new Date("2026-12-17T20:00:00Z");
    await call(who, "PUT", "/v1/me", { timeZone: "America/New_York" });
    accounts.clock.now = new Date("2026-12-14T15:00:00Z");
    await notes(at("2026-12-18T01:00:20Z"));
    expect(got().map((n) => n.title)).toEqual(["Tomorrow: Gym with Sam"]);
  });

  // Spec 9 (Tim, 2026-12-29): opened Monday 10 AM, Leo is due Friday, over 3 days on. Break: the quiet rule on the
  // due-today one too, or a second one the next day for the same friend.
  it("still says who is due today, on that day only", async () => {
    const { who, got } = await person();
    await dueBubble(pool, who.id, await friend(who, "Leo"), "2026-12-11", "2026-12-18");
    await notes(at("2026-12-18T01:00:20Z"));
    await notes(at("2026-12-18T23:00:20Z"));
    await notes(at("2026-12-19T23:00:20Z"));
    expect(got().map((n) => n.title)).toEqual(["Leo is due today"]);
  });
});

describe("after an error", () => {
  // From the Claude review: reading one person's promises fails (a database blip). Their review isn't lost: the next
  // minute's run sends it; the other person's comes in the same run; the blip is reported. Break: the day marked sent
  // before the read, so theirs never comes; or the run stopping there, so the other's doesn't come either.
  it("sends the review the next minute, and the others' at once", async () => {
    const people = [await person(), await person()];
    for (const { who } of people) await make(who, { text: "Gym", day: "2026-12-15" });
    const ids = people.map((p) => p.who.id);
    const blipped: string[] = [];
    const blipping = (query: (text: string, params?: unknown[]) => unknown) => (text: string, params?: unknown[]) => {
      const userId = String(params?.[0]);
      if (blipped.length === 0 && text.includes("b.kind = 'promise' and b.day in ($2, $3)") && ids.includes(userId)) {
        blipped.push(userId);
        throw new Error("the database went away");
      }
      return query(text, params);
    };
    // The pool, and each client of a transaction, as they're used: a query, and a release.
    const flaky = {
      query: blipping((text, params) => pool.query(text, params)),
      connect: async () => {
        const client = await pool.connect();
        const release = () => {
          client.release();
        };
        return { query: blipping((text, params) => client.query(text, params)), release };
      },
    } as unknown as pg.Pool;
    const reported: string[] = [];
    await notes(at("2026-12-15T01:00:20Z"), fake, flaky, (_error, userId) => reported.push(userId));
    const first = people.map((p) => p.got().length);
    await notes(at("2026-12-15T01:01:20Z"));
    const blippedFirst = ids.indexOf(blipped[0] ?? "");
    expect([reported, first[blippedFirst], first[1 - blippedFirst], people.map((p) => p.got().length)]).toEqual([blipped, 0, 1, [1, 1]]);
  });
});
