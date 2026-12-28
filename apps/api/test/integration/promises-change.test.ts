import { randomUUID } from "node:crypto";
import pg from "pg";
import { afterAll, beforeAll, beforeEach, describe, expect, it } from "vitest";
import { testAccounts, type TestAccounts } from "../support/accounts.js";
import { promiseHelpers, type Signed } from "../support/promises.js";

// PATCH /v1/bubbles/:id and POST /v1/bubbles/:id/promise (specs/005-promises, "Editing", "The API"). Expected answers
// come from the spec: before its day anything changes; on its day not the day and nobody taken off; a move past
// its first day ends the bonus until it's moved back to that day or before it (Tim, 2026-12-16 and 2026-12-27); the promised kind follows changes only before its day.
const pool = new pg.Pool({ connectionString: process.env.DATABASE_URL, max: 2 });
let accounts: TestAccounts;
const { call, signedUp, friend, make } = promiseHelpers(() => accounts);
const patch = (who: Signed, id: string, body: object) => call(who, "PATCH", `/v1/bubbles/${id}`, body);
// Who's on a promise as Coming up lists them, read again.
const friendsOn = async (id: string) => {
  type Listed = { items: { promise: { id: string; friends: { id: string }[] } }[] };
  const listed = (await call(a, "GET", "/v1/coming-up")).json<{ days: Listed[] }>().days.flatMap((d) => d.items);
  return listed.find((i) => i.promise.id === id)?.promise.friends.map((f) => f.id);
};

// Thursday 10 December 2026, 10 am in Paris; Basketball with Sam is on Saturday the 12th.
const thursday = new Date("2026-12-10T09:00:00Z");
const saturday = new Date("2026-12-12T09:00:00Z");
let a: Signed;
let sam: string;
let basketball: string;

beforeAll(async () => {
  accounts = await testAccounts(pool);
});

beforeEach(async () => {
  accounts.clock.now = thursday;
  a = await signedUp("Europe/Paris");
  sam = await friend(a, "Sam");
  basketball = (await make(a, { day: "2026-12-12", place: "The park", friendIds: [sam] })).json<{ id: string }>().id;
});

afterAll(async () => {
  await accounts.app.close();
  await pool.end();
});

describe("PATCH /v1/bubbles/:id", () => {
  // Break: the bonus staying on offer after a move, not coming back on its first day again, the first day changing, no
  // changeId, or a resend making a second move.
  it("moves it before its day, ending the bonus until it's back on its first day", async () => {
    const actionId = randomUUID();
    expect((await patch(a, basketball, { day: "2026-12-13" })).statusCode).toBe(400);
    const moved = await patch(a, basketball, { day: "2026-12-13", actionId });
    expect(moved.json()).toMatchObject({ bubble: { day: "2026-12-13", firstDay: "2026-12-12", keptYourWord: false } });
    const back = await patch(a, basketball, { day: "2026-12-12", actionId: randomUUID() });
    expect(back.json()).toMatchObject({ bubble: { day: "2026-12-12", firstDay: "2026-12-12", keptYourWord: true } });
    // The first move resent: nothing new (the day stays where the second move put it), the same change.
    const resent = await patch(a, basketball, { day: "2026-12-13", actionId });
    expect(resent.json()).toMatchObject({ bubble: { day: "2026-12-12" }, changeId: moved.json<{ changeId: string }>().changeId });
    // An edit that sends the same day isn't a move: no Undo offered for it.
    expect((await patch(a, basketball, { day: "2026-12-12", text: "Hoops" })).json()).not.toHaveProperty("changeId");
  });

  // Tim, 2026-12-27: moved to today, then done, earlier keeps the bonus. Break: any move ending it, so doing it straight
  // from its later day pays 10 more than moving it to today first.
  it("keeps the bonus when it's moved to an earlier day and kept there", async () => {
    accounts.clock.now = new Date("2026-12-11T09:00:00Z");
    const moved = await patch(a, basketball, { day: "2026-12-11", actionId: randomUUID() });
    expect(moved.json()).toMatchObject({ bubble: { day: "2026-12-11", firstDay: "2026-12-12", keptYourWord: true } });
    const kept = await call(a, "POST", `/v1/bubbles/${basketball}/done`, { actionId: randomUUID() });
    expect(kept.json()).toMatchObject({ stars: { kind: 40, keptYourWord: 10 } });
  });

  // Break: a promise moved to Friday, missed, and done on Saturday, its first day, still paying the bonus.
  it("ends the bonus when it's moved to an earlier day and missed there", async () => {
    accounts.clock.now = new Date("2026-12-10T15:00:00Z");
    await patch(a, basketball, { day: "2026-12-11", actionId: randomUUID() });
    accounts.clock.now = saturday;
    const late = await call(a, "POST", `/v1/bubbles/${basketball}/done`, { actionId: randomUUID() });
    expect(late.json()).toMatchObject({ stars: { kind: 40, keptYourWord: 0 } });
  });

  // Tim, 2026-12-16: "if the original day wasn't changed, even if you move it back, it should still count as keeping
  // your word". Break: moved away and back, kept on its day, paying no bonus; or a promise kept while still moved away
  // (on the day after) paying one.
  it("pays the bonus when it's kept on its first day after moving back", async () => {
    await patch(a, basketball, { day: "2026-12-13", actionId: randomUUID() });
    await patch(a, basketball, { day: "2026-12-12", actionId: randomUUID() });
    accounts.clock.now = saturday;
    const kept = await call(a, "POST", `/v1/bubbles/${basketball}/done`, { actionId: randomUUID() });
    expect(kept.json()).toMatchObject({ stars: { kind: 40, keptYourWord: 10 } });

    accounts.clock.now = thursday;
    const run = (await make(a, { text: "Run", day: "2026-12-12", friendIds: [sam] })).json<{ id: string }>().id;
    await patch(a, run, { day: "2026-12-13", actionId: randomUUID() });
    accounts.clock.now = new Date("2026-12-13T09:00:00Z");
    const late = await call(a, "POST", `/v1/bubbles/${run}/done`, { actionId: randomUUID() });
    expect(late.json()).toMatchObject({ stars: { kind: 40, keptYourWord: 0 } });
  });

  // Break: a make-up (Pick a new day counts as moved: no bonus) earning one by being moved away and back to its day,
  // also once its link to the broken promise is gone (the original deleted for good empties it).
  it("never gives a make-up the bonus, moved back or not", async () => {
    await pool.query("update bubble_members set state = 'missed' where bubble_id = $1", [basketball]);
    accounts.clock.now = saturday;
    const id = randomUUID();
    await call(a, "POST", `/v1/bubbles/${basketball}/new-day`, { id, day: "2026-12-14" });
    await patch(a, id, { day: "2026-12-15", actionId: randomUUID() });
    const back = await patch(a, id, { day: "2026-12-14", actionId: randomUUID() });
    expect(back.json()).toMatchObject({ bubble: { day: "2026-12-14", firstDay: "2026-12-14", keptYourWord: false } });
    await pool.query("update bubbles set makes_up_for_bubble_id = null where id = $1", [id]);
    await patch(a, id, { day: "2026-12-15", actionId: randomUUID() });
    const unlinked = await patch(a, id, { day: "2026-12-14", actionId: randomUUID() });
    expect(unlinked.json()).toMatchObject({ bubble: { day: "2026-12-14", makesUpForBubbleId: null, keptYourWord: false } });
  });

  // Break: Undo of the move back leaving the bonus on offer though the promise is on the later day again.
  it("takes the bonus away again when the move back is undone", async () => {
    await patch(a, basketball, { day: "2026-12-13", actionId: randomUUID() });
    const back = await patch(a, basketball, { day: "2026-12-12", actionId: randomUUID() });
    const changeId = back.json<{ changeId: string }>().changeId;
    const undone = await call(a, "POST", `/v1/bubbles/${basketball}/undo`, { changeId });
    expect(undone.json()).toMatchObject({ day: "2026-12-13", keptYourWord: false });
  });

  // Break: a move saved on the bubble but Today's strip or Coming up still reading the old day (or both days).
  it("shows a moved promise on its new day, in Today's strip and in Coming up", async () => {
    await patch(a, basketball, { day: "2026-12-13", actionId: randomUUID() });
    type Day = { date: string; bubbles: { text: string; state: string }[] };
    const days = (await call(a, "GET", "/v1/today")).json<{ days: Day[] }>().days;
    const on = (date: string) => days.find((d) => d.date === date)?.bubbles.map((b) => b.text);
    expect([on("2026-12-12"), on("2026-12-13")]).toEqual([[], ["Basketball"]]);
    type Listed = { date: string; items: { promise: { text: string } }[] };
    const listed = (await call(a, "GET", "/v1/coming-up")).json<{ days: Listed[] }>().days;
    expect(listed.map((d) => [d.date, d.items.map((i) => i.promise.text)])).toEqual([["2026-12-13", ["Basketball"]]]);
  });

  // Break: the day or a person's removal left open on its day, or the lock also stopping an added person or edits.
  it("locks the day and taking someone off on its day, and nothing else", async () => {
    accounts.clock.now = saturday;
    const priya = await friend(a, "Priya");
    expect((await patch(a, basketball, { day: "2026-12-13", actionId: randomUUID() })).json()).toEqual({ error: "locked_on_its_day" });
    const added = await patch(a, basketball, { friendIds: [sam, priya], text: "Basketball at noon", time: "12:00" });
    expect(added.json()).toMatchObject({ bubble: { text: "Basketball at noon", time: "12:00", friends: [{ id: sam }, { id: priya }] } });
    expect((await patch(a, basketball, { friendIds: [priya] })).json()).toEqual({ error: "locked_on_its_day" });
  });

  // Late is "from the promise's day" (specs/008-stars-streak). Break: Priya, added the day after, late for a day nobody
  // promised her.
  it("adds nobody once its day has passed", async () => {
    const priya = await friend(a, "Priya");
    accounts.clock.now = new Date(saturday.getTime() + 24 * 60 * 60 * 1000);
    expect((await patch(a, basketball, { friendIds: [sam, priya] })).json()).toEqual({ error: "locked_on_its_day" });
    expect((await patch(a, basketball, { friendIds: [sam], text: "Basketball at noon" })).statusCode).toBe(200);
  });

  // "Kept your word is always 10", and only for the kind you promised (Tim, 2026-12-26). Break: the bonus following the
  // kind, or the card or Today still offering it once the kind changed on its day.
  it("keeps Kept your word at 10 before its day, and drops it for another kind on its day until it's changed back", async () => {
    const text = (await make(a, { countsAs: "text", day: "2026-12-12", friendIds: [sam] })).json<{ id: string }>().id;
    expect((await patch(a, text, { countsAs: "meet_up" })).json()).toMatchObject({ bubble: { stars: 40, bonusStars: 10 } });
    await patch(a, text, { countsAs: "text" });
    accounts.clock.now = saturday;
    const onToday = async () =>
      (await call(a, "GET", "/v1/today"))
        .json<{ days: { bubbles: { id: string; stars: number; keptYourWord: boolean }[] }[] }>()
        .days[0]?.bubbles.find((b) => b.id === text);
    expect((await patch(a, text, { countsAs: "meet_up" })).json()).toMatchObject({ bubble: { stars: 40, keptYourWord: false } });
    expect(await onToday()).toMatchObject({ stars: 40, keptYourWord: false });
    expect((await patch(a, text, { countsAs: "text" })).json()).toMatchObject({ bubble: { stars: 10, bonusStars: 10, keptYourWord: true } });
    expect(await onToday()).toMatchObject({ stars: 10, keptYourWord: true, bonusStars: 10 });
  });

  // Break: a place left on a kind that can't have one, or remove not clearing.
  it("empties the place when the kind changes, and clears what remove names", async () => {
    expect((await patch(a, basketball, { countsAs: "text", place: "Home" })).statusCode).toBe(400);
    expect((await patch(a, basketball, { countsAs: "text" })).json()).toMatchObject({ bubble: { place: null } });
    await patch(a, basketball, { time: "18:00" });
    expect((await patch(a, basketball, { remove: ["time"] })).json()).toMatchObject({ bubble: { time: null } });
    expect((await patch(a, basketball, { time: "18:00", remove: ["time"] })).statusCode).toBe(400);
  });

  // Break: Sam's part (called off, or kept with its stars) deleted by taking him off.
  it("takes off only someone whose part is still open", async () => {
    const priya = await friend(a, "Priya");
    await patch(a, basketball, { friendIds: [sam, priya] });
    await pool.query("update bubble_members set state = 'cancelled' where bubble_id = $1 and friend_id = $2", [basketball, sam]);
    expect((await patch(a, basketball, { friendIds: [priya] })).json()).toEqual({ error: "not_open" });
  });

  // The app's "Saved · Undo" sends everyone again, in the old order. Break: a friend put back coming last once it's read
  // again, instead of in their old place.
  it("puts a friend taken off and put back in their old place", async () => {
    const priya = await friend(a, "Priya");
    const mom = await friend(a, "Mom");
    const lunch = (await make(a, { text: "Lunch", day: "2026-12-12", friendIds: [sam, priya, mom] })).json<{ id: string }>().id;
    await patch(a, lunch, { friendIds: [sam, mom] });
    await patch(a, lunch, { friendIds: [sam, priya, mom] });
    expect(await friendsOn(lunch)).toEqual([sam, priya, mom]);
  });

  // Break: a friend back from Recently deleted jumping to the front, because who's on it was changed meanwhile.
  it("keeps the place of a friend in Recently deleted", async () => {
    const priya = await friend(a, "Priya");
    const mom = await friend(a, "Mom");
    const leo = await friend(a, "Leo");
    const lunch = (await make(a, { text: "Lunch", day: "2026-12-12", friendIds: [sam, priya, mom] })).json<{ id: string }>().id;
    await call(a, "DELETE", `/v1/friends/${priya}`);
    await patch(a, lunch, { friendIds: [sam, mom, leo] });
    await call(a, "POST", `/v1/friends/${priya}/restore`);
    expect(await friendsOn(lunch)).toEqual([sam, priya, mom, leo]);
  });

  // Break: the last friend taken off, which leaves a promise for nobody (or deletes it).
  it("refuses to take off the only friend, and changes nothing", async () => {
    const res = await patch(a, basketball, { friendIds: [], text: "Shoot hoops" });
    expect([res.statusCode, res.json()]).toEqual([400, { error: "no_friend" }]);
    expect((await patch(a, basketball, { friendIds: [sam] })).json()).toMatchObject({ bubble: { text: "Basketball", friends: [{ id: sam }] } });
  });

  // Break: a move into the past, or editing a promise already kept.
  it("refuses a past day, and a promise that isn't open", async () => {
    expect((await patch(a, basketball, { day: "2026-12-09", actionId: randomUUID() })).json()).toEqual({ error: "past_day" });
    await pool.query("update bubble_members set state = 'done', done_on = '2026-12-10' where bubble_id = $1", [basketball]);
    expect((await patch(a, basketball, { text: "Late" })).json()).toEqual({ error: "not_open" });
  });
});

describe("POST /v1/bubbles/:id/promise", () => {
  // Break: the nudge copied instead of becoming the promise, or no first day / promised-on date (no bonus on offer).
  it("makes the nudge the promise, and answers one already made", async () => {
    const nudge = await pool.query<{ id: string }>(
      "insert into bubbles (kind, nudge_type, text, counts_as, due_on) values ('nudge', 'rhythm', 'Ask how it went', 'call', '2026-12-14') returning id",
    );
    const id = nudge.rows[0]?.id ?? "";
    await pool.query("insert into bubble_members (bubble_id, user_id, friend_id) values ($1, $2, $3)", [id, a.id, sam]);
    expect((await call(a, "POST", `/v1/bubbles/${id}/promise`, { day: "2026-12-09" })).statusCode).toBe(400);
    const promised = await call(a, "POST", `/v1/bubbles/${id}/promise`, { day: "2026-12-11", time: "19:00" });
    expect(promised.json()).toMatchObject({ id, kind: "promise", nudgeType: "rhythm", day: "2026-12-11", firstDay: "2026-12-11", keptYourWord: true });
    expect((await call(a, "POST", `/v1/bubbles/${id}/promise`, { day: "2026-12-14" })).json()).toEqual(promised.json());
    // Spec F1, two accounts: B can't promise A's nudge. Break: finding the nudge by id alone.
    const b = await signedUp("Europe/Paris");
    expect((await call(b, "POST", `/v1/bubbles/${id}/promise`, { day: "2026-12-14" })).statusCode).toBe(404);
  });

  // Break: a nudge promised for another day staying on today's board, or missing from the day it was promised for.
  it("moves a nudge promised for tomorrow off today and onto tomorrow", async () => {
    const nudge = await pool.query<{ id: string }>(
      "insert into bubbles (kind, nudge_type, text, counts_as, day) values ('nudge', 'just_in_time', 'Ask how it went', 'call', '2026-12-10') returning id",
    );
    const id = nudge.rows[0]?.id ?? "";
    await pool.query("insert into bubble_members (bubble_id, user_id, friend_id) values ($1, $2, $3)", [id, a.id, sam]);
    await call(a, "POST", `/v1/bubbles/${id}/promise`, { day: "2026-12-11" });
    type Day = { date: string; bubbles: { text: string; state: string }[] };
    const days = (await call(a, "GET", "/v1/today")).json<{ days: Day[] }>().days;
    const on = (date: string) => days.find((d) => d.date === date)?.bubbles.map((b) => b.text);
    expect([on("2026-12-10"), on("2026-12-11")]).toEqual([[], ["Ask how it went"]]);
  });

  // Break: promising a nudge already answered, or a place on a kind that can't have one.
  it("refuses an answered nudge, and a place on a Call", async () => {
    const nudge = await pool.query<{ id: string }>(
      "insert into bubbles (kind, nudge_type, text, counts_as, due_on) values ('nudge', 'rhythm', 'Call Sam', 'call', '2026-12-14') returning id",
    );
    const id = nudge.rows[0]?.id ?? "";
    await pool.query("insert into bubble_members (bubble_id, user_id, friend_id) values ($1, $2, $3)", [id, a.id, sam]);
    expect((await call(a, "POST", `/v1/bubbles/${id}/promise`, { day: "2026-12-11", place: "Home" })).statusCode).toBe(400);
    await pool.query("update bubble_members set state = 'skipped' where bubble_id = $1", [id]);
    expect((await call(a, "POST", `/v1/bubbles/${id}/promise`, { day: "2026-12-11" })).json()).toEqual({ error: "not_open" });
  });
});

// Spec F1: two accounts. Break: a change or promise reaching a bubble by id alone.
it("never lets B change or promise A's bubbles", async () => {
  const b = await signedUp("Europe/Paris");
  expect((await patch(b, basketball, { text: "Mine" })).statusCode).toBe(404);
  expect((await call(b, "POST", `/v1/bubbles/${basketball}/promise`, { day: "2026-12-14" })).statusCode).toBe(404);
  expect((await patch(b, "not-an-id", { text: "Mine" })).statusCode).toBe(404);
  expect((await patch(a, basketball, {})).json()).toMatchObject({ bubble: { text: "Basketball", day: "2026-12-12" } });
});
