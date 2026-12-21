import { randomUUID } from "node:crypto";
import pg from "pg";
import { afterAll, beforeAll, beforeEach, describe, expect, it } from "vitest";
import { testAccounts, type TestAccounts } from "../support/accounts.js";
import { promiseHelpers, type Signed } from "../support/promises.js";

// POST /v1/check-in/answers (specs/008-stars-streak "Each tap counts"): each tap counts at once, and another tap on
// the row replaces it, taking away what the first one made. End to end on the real database with the clock faked.
// Expected answers are the spec's, worked out by hand: a Meet up is 80 stars, Sam and Priya start at 3 pips. Paris
// days: Sat Dec 12 2026 is the promise's day; on Sun Dec 13 at 10 AM it waits in the check-in.
const pool = new pg.Pool({ connectionString: process.env.DATABASE_URL, max: 2 });
let accounts: TestAccounts;
const { call, signedUp, friend, make } = promiseHelpers(() => accounts);
const at = (iso: string) => new Date(iso);
const SAT_10AM = at("2026-12-12T09:00:00Z");
const SUN_10AM = at("2026-12-13T09:00:00Z");
const SAT = "2026-12-12";
const NO_STARS = { kind: 0, keptYourWord: 0, noneBecause: null, weekFull: false };

let a: Signed;
let sam: string;
let priya: string;

interface Tap {
  bubbleId: string;
  friendId: string | null;
  day?: string;
  answer: string;
  after?: string;
  doneOn?: string;
  newDay?: string;
}
const tap = (who: Signed, body: Tap, actionId = randomUUID()) => call(who, "POST", "/v1/check-in/answers", { day: SAT, ...body, actionId });
const stateOf = async (bubbleId: string, friendId: string | null) =>
  (await pool.query<{ state: string; done_on: string | null }>(
    "select state, done_on::text as done_on from bubble_members where bubble_id = $1 and friend_id is not distinct from $2::uuid",
    [bubbleId, friendId],
  )).rows[0];
const totalStars = async (userId: string) =>
  (await pool.query<{ n: number }>("select coalesce(sum(amount), 0)::int as n from star_events where user_id = $1", [userId])).rows[0]?.n;
const makeUps = async (bubbleId: string) =>
  (await pool.query<{ day: string }>("select day::text as day from bubbles where makes_up_for_bubble_id = $1", [bubbleId])).rows;
const reminders = async (userId: string) =>
  (await pool.query<{ what: string; friend_id: string | null }>(
    "select what, friend_id from reminders where user_id = $1 and promise_id is null",
    [userId],
  )).rows;
const caughtUpOn = async (friendId: string) =>
  (await pool.query<{ d: string | null }>("select last_caught_up_on::text as d from friends where id = $1", [friendId])).rows[0]?.d;

beforeAll(async () => {
  accounts = await testAccounts(pool);
});

beforeEach(async () => {
  accounts.clock.now = SAT_10AM;
  a = await signedUp("Europe/Paris");
  sam = await friend(a, "Sam");
  priya = await friend(a, "Priya");
  // Joined the Saturday, so settling starts there.
  await pool.query("update users set created_at = $2 where id = $1", [a.id, SAT_10AM]);
});

afterAll(async () => {
  await accounts.app.close();
  await pool.end();
});

// A Meet up on Saturday with these friends, waiting in Sunday's check-in.
async function basketball(friendIds: string[] = [sam]): Promise<string> {
  const id = (await make(a, { day: SAT, friendIds })).json<{ id: string }>().id;
  accounts.clock.now = SUN_10AM;
  return id;
}

// Sam's rhythm nudge on Saturday, made by the job at 2 AM that day.
async function rhythmNudge(): Promise<string> {
  const nudge = await pool.query<{ id: string }>(
    `insert into bubbles (kind, nudge_type, text, counts_as, day, due_on, created_at, written_by)
     values ('nudge', 'rhythm', 'Send that playlist', 'text', $1, $1, $2, 'nudge') returning id`,
    [SAT, at("2026-12-12T01:00:00Z")],
  );
  const id = nudge.rows[0]?.id ?? "";
  await pool.query("insert into bubble_members (bubble_id, user_id, friend_id, nudge_key) values ($1, $2, $3, $4)", [
    id,
    a.id,
    sam,
    `rhythm:${sam}`,
  ]);
  return id;
}

describe("one tap", () => {
  // "A tap counts at once." Break: a Yes waiting for Submit, counting on today, or paying nothing.
  it("keeps a Yes on its row's day at once, paying its stars and renewing the rhythm", async () => {
    const id = await basketball();
    const answer = await tap(a, { bubbleId: id, friendId: sam, answer: "yes" });
    expect(answer.statusCode).toBe(200);
    expect(answer.json()).toMatchObject({
      row: { bubbleId: id, friendId: sam, day: SAT, answer: "yes" },
      stars: { ...NO_STARS, kind: 80 },
      starsNow: { total: 80, week: 80 },
      closed: [],
      dayAnswered: true,
    });
    expect(await stateOf(id, sam)).toEqual({ state: "done", done_on: SAT });
    expect(await caughtUpOn(sam)).toBe(SAT);
  });

  // "The same answer sent twice counts once." Break: a resend paying again, or answering 409.
  it("counts a resend once and answers the same", async () => {
    const id = await basketball();
    const actionId = randomUUID();
    const first = await tap(a, { bubbleId: id, friendId: sam, answer: "yes" }, actionId);
    const again = await tap(a, { bubbleId: id, friendId: sam, answer: "yes" }, actionId);
    expect(again.statusCode).toBe(200);
    expect(again.json<{ changeId: string }>().changeId).toBe(first.json<{ changeId: string }>().changeId);
    expect(await totalStars(a.id)).toBe(80);
  });

  // Main spec F7: "a promise Yes (counts) or No (breaks it), a rhythm nudge Yes or Move to today, a just-in-time
  // nudge Yes or Skip"; what's under a No follows only a No. Break: any answer taken for any row.
  it("refuses an answer the row doesn't offer, or a pick under a No that doesn't fit", async () => {
    const id = await basketball();
    const run = (await make(a, { day: SAT, friendIds: [], text: "Go for a run", countsAs: "play" })).json<{ id: string }>().id;
    const refused = [
      { bubbleId: id, friendId: sam, answer: "skip" },
      { bubbleId: id, friendId: sam, answer: "yes", after: "remind_me" },
      { bubbleId: id, friendId: sam, answer: "no", after: "another_day" },
      // The last 7 days only, today included.
      { bubbleId: id, friendId: sam, answer: "no", after: "another_day", doneOn: "2026-12-06" },
      // The next 7 days only.
      { bubbleId: id, friendId: sam, answer: "no", after: "new_day", newDay: "2026-12-13" },
      { bubbleId: id, friendId: sam, answer: "no", after: "new_day", newDay: "2026-12-21" },
      // "Priya cancelled" and Did it another day are a friend's.
      { bubbleId: run, friendId: null, answer: "no", after: "friend_cancelled" },
    ];
    for (const body of refused) expect((await tap(a, body)).statusCode, JSON.stringify(body)).toBe(400);
    expect(await stateOf(id, sam)).toMatchObject({ state: "open" });
  });

  // A kept promise renews Sam's rhythm, so his rhythm nudge waiting the same day floats off (as in check-in.test.ts's
  // Submit with both). Break: the app left showing a row that no longer waits.
  it("says which other rows it took away", async () => {
    // Sam was added two weeks before, so his 14-day rhythm is due Saturday; the kept promise starts a new stretch.
    await pool.query("update friends set created_at = '2026-11-28T09:00:00Z' where id = $1", [sam]);
    const id = await basketball();
    const nudgeId = await rhythmNudge();
    const answer = await tap(a, { bubbleId: id, friendId: sam, answer: "yes" });
    expect(answer.json<{ closed: unknown[] }>().closed).toEqual([{ bubbleId: nudgeId, friendId: sam, day: SAT }]);
  });

  // A lost answer retried after the row was changed: the answer standing now comes back, not the old one
  // (/code-review). Break: the app shown Yes while the server holds No.
  it("answers a retried tap with the answer standing now when the row has changed since", async () => {
    const id = await basketball();
    const first = randomUUID();
    await tap(a, { bubbleId: id, friendId: sam, answer: "yes" }, first);
    await tap(a, { bubbleId: id, friendId: sam, answer: "no" });
    const again = await tap(a, { bubbleId: id, friendId: sam, answer: "yes" }, first);
    expect([again.statusCode, again.json<{ row: { answer: string } }>().row.answer]).toEqual([200, "no"]);
    expect(await stateOf(id, sam)).toMatchObject({ state: "missed" });
  });

  // specs/012-reminders: a kept promise's reminder is done once nothing of it is open, whichever part was answered
  // last (as Submit does). Break: Priya's No leaving the reminder in the tray after Sam's Yes.
  it("marks the promise's reminder done when its last part is answered No", async () => {
    const id = await basketball([sam, priya]);
    const doneAt = async () =>
      (await pool.query<{ done: boolean }>("select done_at is not null as done from reminders where promise_id = $1", [id])).rows;
    await tap(a, { bubbleId: id, friendId: sam, answer: "yes" });
    expect(await doneAt()).toEqual([{ done: false }]);
    await tap(a, { bubbleId: id, friendId: priya, answer: "no" });
    expect(await doneAt()).toEqual([{ done: true }]);
  });

  // "Two accounts": B can't answer A's check-in. Break: a row found by bubble id alone.
  it("never answers someone else's row", async () => {
    const id = await basketball();
    const b = await signedUp("Europe/Paris");
    expect((await tap(b, { bubbleId: id, friendId: sam, answer: "yes" })).statusCode).toBe(409);
    expect(await stateOf(id, sam)).toMatchObject({ state: "open" });
    expect(await totalStars(a.id)).toBe(0);
  });
});

describe("changing your mind", () => {
  // Tim's example: Priya was "Broken"; tapping Yes changed it. Break: a second answer refused, or stacked on the first.
  it("turns a No into a Yes", async () => {
    const id = await basketball([priya]);
    await tap(a, { bubbleId: id, friendId: priya, answer: "no" });
    expect(await stateOf(id, priya)).toMatchObject({ state: "missed" });
    const yes = await tap(a, { bubbleId: id, friendId: priya, answer: "yes" });
    expect(yes.json()).toMatchObject({ row: { answer: "yes" }, starsNow: { total: 80 } });
    expect(await stateOf(id, priya)).toEqual({ state: "done", done_on: SAT });
  });

  // "Its stars and the rhythm it renewed put back." Break: Yes's stars or catch-up left after changing to a No.
  it("takes a Yes's stars and catch-up back when it becomes a No", async () => {
    const id = await basketball();
    await tap(a, { bubbleId: id, friendId: sam, answer: "yes" });
    const no = await tap(a, { bubbleId: id, friendId: sam, answer: "no" });
    expect(no.json()).toMatchObject({ row: { answer: "no" }, stars: NO_STARS, starsNow: { total: 0, week: 0 } });
    expect(await stateOf(id, sam)).toEqual({ state: "missed", done_on: null });
    expect(await caughtUpOn(sam)).toBeNull();
  });

  // "On a promise with two friends each friend's row changes on its own." Break: changing Priya's answer putting back
  // Sam's.
  it("changes one friend's row on a promise with two, leaving the other's", async () => {
    const id = await basketball([sam, priya]);
    await tap(a, { bubbleId: id, friendId: sam, answer: "yes" });
    await tap(a, { bubbleId: id, friendId: priya, answer: "no" });
    await tap(a, { bubbleId: id, friendId: priya, answer: "yes" });
    expect([await stateOf(id, sam), await stateOf(id, priya)]).toEqual([
      { state: "done", done_on: SAT },
      { state: "done", done_on: SAT },
    ]);
    expect(await totalStars(a.id)).toBe(160);
    await tap(a, { bubbleId: id, friendId: sam, answer: "no" });
    expect([(await stateOf(id, sam))?.state, (await stateOf(id, priya))?.state]).toEqual(["missed", "done"]);
    expect(await totalStars(a.id)).toBe(80);
  });

  // A rhythm nudge moved to today goes back to its day when the row becomes a Yes. Break: it stays on Today too.
  it("puts a nudge moved to today back on its day when it becomes a Yes", async () => {
    const id = await rhythmNudge();
    accounts.clock.now = SUN_10AM;
    await tap(a, { bubbleId: id, friendId: sam, answer: "move_to_today" });
    const dayOf = async () => (await pool.query<{ day: string }>("select day::text as day from bubbles where id = $1", [id])).rows[0]?.day;
    expect(await dayOf()).toBe("2026-12-13");
    await tap(a, { bubbleId: id, friendId: sam, answer: "yes" });
    expect(await dayOf()).toBe(SAT);
    expect(await stateOf(id, sam)).toEqual({ state: "done", done_on: SAT });
  });

  // A Move to today whose nudge is hidden by a break started since can't be changed: nothing of the change stays
  // (/code-review). Break: a 500, or the nudge put back on Saturday with the answer refused.
  it("refuses a change whose row wouldn't wait again, and leaves the first answer", async () => {
    const id = await rhythmNudge();
    accounts.clock.now = SUN_10AM;
    await tap(a, { bubbleId: id, friendId: sam, answer: "move_to_today" });
    await pool.query("update friends set break_started_on = $2, break_until = '2026-12-31' where id = $1", [sam, SAT]);
    const changed = await tap(a, { bubbleId: id, friendId: sam, answer: "yes" });
    expect([changed.statusCode, changed.json()]).toEqual([409, { error: "not_waiting" }]);
    const dayOf = (await pool.query<{ day: string }>("select day::text as day from bubbles where id = $1", [id])).rows[0]?.day;
    expect(dayOf).toBe("2026-12-13");
  });

  // "A make-up promise … it made deleted." Break: Pick a new day's promise left on Monday after a Yes.
  it("deletes Pick a new day's promise when the row becomes a Yes", async () => {
    const id = await basketball();
    await tap(a, { bubbleId: id, friendId: sam, answer: "no", after: "new_day", newDay: "2026-12-14" });
    expect(await makeUps(id)).toEqual([{ day: "2026-12-14" }]);
    await tap(a, { bubbleId: id, friendId: sam, answer: "yes" });
    expect(await makeUps(id)).toEqual([]);
    expect(await stateOf(id, sam)).toMatchObject({ state: "done" });
  });

  // "… or a reminder it made deleted." Break: Remind me's reminder left in the tray after Did it another day.
  it("deletes Remind me's reminder when the row becomes Did it another day", async () => {
    const id = await basketball();
    await tap(a, { bubbleId: id, friendId: sam, answer: "no", after: "remind_me" });
    expect(await reminders(a.id)).toEqual([{ what: "Basketball", friend_id: sam }]);
    // Friday, before its day: kept, counted on Friday.
    const kept = await tap(a, { bubbleId: id, friendId: sam, answer: "no", after: "another_day", doneOn: "2026-12-11" });
    expect(kept.json()).toMatchObject({ stars: { kind: 80 }, starsNow: { total: 80 } });
    expect(await reminders(a.id)).toEqual([]);
    expect(await stateOf(id, sam)).toEqual({ state: "done", done_on: "2026-12-11" });
  });

  // Did it another day on a later day makes up the broken promise with one kept that day, paying its stars. Skip
  // goes back to the plain No. Break: the kept make-up or its stars left behind.
  it("deletes a kept make-up and its stars when Did it another day goes back to a plain No", async () => {
    const id = await basketball();
    const later = await tap(a, { bubbleId: id, friendId: sam, answer: "no", after: "another_day", doneOn: "2026-12-13" });
    expect(later.json()).toMatchObject({ stars: { kind: 80 }, starsNow: { total: 80 } });
    expect(await makeUps(id)).toEqual([{ day: "2026-12-13" }]);
    await tap(a, { bubbleId: id, friendId: sam, answer: "no" });
    expect(await makeUps(id)).toEqual([]);
    expect(await totalStars(a.id)).toBe(0);
    expect(await caughtUpOn(sam)).toBeNull();
    expect(await stateOf(id, sam)).toMatchObject({ state: "missed" });
  });

  // "Priya cancelled" takes the No back as not counting. Break: a Yes's stars kept after it.
  it("turns a Yes into Priya cancelled, with the stars taken back", async () => {
    const id = await basketball([priya]);
    await tap(a, { bubbleId: id, friendId: priya, answer: "yes" });
    await tap(a, { bubbleId: id, friendId: priya, answer: "no", after: "friend_cancelled" });
    expect(await stateOf(id, priya)).toMatchObject({ state: "friend_cancelled" });
    expect(await totalStars(a.id)).toBe(0);
  });

  // "Priya cancelled" back to a Yes: kept and paid on its day. Break: the row left as cancelled, or the Yes unpaid.
  it("turns Priya cancelled into a Yes", async () => {
    const id = await basketball([priya]);
    await tap(a, { bubbleId: id, friendId: priya, answer: "no", after: "friend_cancelled" });
    const yes = await tap(a, { bubbleId: id, friendId: priya, answer: "yes" });
    expect(yes.json()).toMatchObject({ stars: { kind: 80 }, starsNow: { total: 80 } });
    expect(await stateOf(id, priya)).toEqual({ state: "done", done_on: SAT });
    expect(await caughtUpOn(priya)).toBe(SAT);
  });

  // On a promise with two friends, switching one friend's pick under a No takes away only what that pick made.
  // Break: Priya's change deleting Sam's make-up, or her Pick a new day's promise left behind.
  it("swaps one friend's pick under a No, leaving the other friend's make-up", async () => {
    const id = await basketball([sam, priya]);
    await tap(a, { bubbleId: id, friendId: sam, answer: "no", after: "new_day", newDay: "2026-12-14" });
    await tap(a, { bubbleId: id, friendId: priya, answer: "no", after: "new_day", newDay: "2026-12-15" });
    await tap(a, { bubbleId: id, friendId: priya, answer: "no", after: "remind_me" });
    expect(await makeUps(id)).toEqual([{ day: "2026-12-14" }]);
    expect(await reminders(a.id)).toEqual([{ what: "Basketball", friend_id: priya }]);
    expect([(await stateOf(id, sam))?.state, (await stateOf(id, priya))?.state]).toEqual(["missed", "missed"]);
  });
});

describe("when a day settles", () => {
  const settled = async (userId: string) =>
    (await pool.query<{ day: string; result: string }>("select day::text as day, result from settled_days where user_id = $1 order by day", [
      userId,
    ])).rows;

  // "Never within 10 seconds of its last answer, and the hourly job and the check-in's own read wait 15 minutes."
  // Break: the day settling on its last tap, so a changed answer comes too late; or Today's read waiting 15 minutes.
  it("settles a day answered by tap on Today's read after 10 seconds, and on other reads after 15 minutes", async () => {
    const id = await basketball();
    await tap(a, { bubbleId: id, friendId: sam, answer: "yes" });
    await call(a, "GET", "/v1/today");
    expect(await settled(a.id)).toEqual([]);
    accounts.clock.now = at("2026-12-13T09:00:11Z");
    await call(a, "GET", "/v1/check-in");
    expect(await settled(a.id)).toEqual([]);
    await call(a, "GET", "/v1/today");
    expect(await settled(a.id)).toEqual([{ day: SAT, result: "showed_up" }]);
  });

  // Main spec F7: "Misses are judged by date, not by when the app was opened"; days settle in date order. Saturday
  // answered last still settles first. Break: Sunday settling as soon as it's answered, ahead of Saturday.
  it("settles days answered out of order in date order", async () => {
    const saturday = await basketball();
    accounts.clock.now = at("2026-12-13T10:00:00Z");
    const sunday = (await make(a, { day: "2026-12-13", friendIds: [priya] })).json<{ id: string }>().id;
    accounts.clock.now = at("2026-12-14T09:00:00Z");
    await tap(a, { bubbleId: sunday, friendId: priya, day: "2026-12-13", answer: "no" });
    accounts.clock.now = at("2026-12-14T09:01:00Z");
    await call(a, "GET", "/v1/today");
    expect(await settled(a.id)).toEqual([]);
    await tap(a, { bubbleId: saturday, friendId: sam, answer: "yes" });
    accounts.clock.now = at("2026-12-14T09:02:00Z");
    await call(a, "GET", "/v1/today");
    expect(await settled(a.id)).toEqual([
      { day: SAT, result: "showed_up" },
      { day: "2026-12-13", result: "missed" },
    ]);
  });

  const settledBy = async () =>
    (await pool.query<{ day: string; settled_by: string | null }>(
      "select day::text as day, settled_by from check_in_days where user_id = $1 order by day",
      [a.id],
    )).rows;

  // check_in_days.settled_by is the product-market-fit report's "check-in answered or closed unanswered". Break: a day
  // all answered by tap settling with no settled_by.
  it("marks a day all answered by tap as answered", async () => {
    const id = await basketball();
    await call(a, "GET", "/v1/check-in");
    await tap(a, { bubbleId: id, friendId: sam, answer: "yes" });
    accounts.clock.now = at("2026-12-13T09:00:11Z");
    await call(a, "GET", "/v1/today");
    expect(await settledBy()).toEqual([{ day: SAT, settled_by: "answered" }]);
  });

  // A promise to yourself left blank never holds the day up, but waits until the check-in closes (12 hours after it was
  // first shown), then counts as broken. Break: the day marked answered while it waits, so its 12-hour close is lost.
  it("keeps a day open for a promise to yourself left blank until its check-in closes", async () => {
    const run = (await make(a, { day: SAT, friendIds: [], text: "Go for a run", countsAs: "play" })).json<{ id: string }>().id;
    const id = await basketball();
    await call(a, "GET", "/v1/check-in");
    await tap(a, { bubbleId: id, friendId: sam, answer: "yes" });
    accounts.clock.now = at("2026-12-13T09:00:11Z");
    await call(a, "GET", "/v1/today");
    expect(await settled(a.id)).toEqual([{ day: SAT, result: "showed_up" }]);
    expect(await settledBy()).toEqual([{ day: SAT, settled_by: null }]);
    accounts.clock.now = at("2026-12-13T21:01:00Z");
    await call(a, "GET", "/v1/today");
    expect(await settledBy()).toEqual([{ day: SAT, settled_by: "closed" }]);
    expect(await stateOf(run, null)).toMatchObject({ state: "missed" });
  });

  // A kept promise on Sunday floats off Sam's Saturday rhythm nudge: Saturday waits out the guard too, so the answer
  // can still change (/code-review). Break: Saturday settling at once, then reopened on a settled day.
  it("holds a day whose rows a tap took away, like the tapped day", async () => {
    await pool.query("update friends set created_at = '2026-11-28T09:00:00Z' where id = $1", [sam]);
    await rhythmNudge();
    accounts.clock.now = at("2026-12-13T10:00:00Z");
    const sunday = (await make(a, { day: "2026-12-13", friendIds: [sam] })).json<{ id: string }>().id;
    accounts.clock.now = at("2026-12-14T09:00:00Z");
    const kept = await tap(a, { bubbleId: sunday, friendId: sam, day: "2026-12-13", answer: "yes" });
    expect(kept.json<{ closed: { day: string }[] }>().closed.map((r) => r.day)).toEqual([SAT]);
    await call(a, "GET", "/v1/today");
    expect(await settled(a.id)).toEqual([]);
    accounts.clock.now = at("2026-12-14T09:00:11Z");
    await call(a, "GET", "/v1/today");
    expect((await settled(a.id)).map((d) => d.day)).toEqual([SAT, "2026-12-13"]);
  });

  // "Once the day has settled" its rows can't be changed. Break: an answer rewriting a day already counted.
  it("refuses an answer once its day has settled", async () => {
    const id = await basketball();
    await tap(a, { bubbleId: id, friendId: sam, answer: "yes" });
    accounts.clock.now = at("2026-12-13T10:00:00Z");
    await call(a, "GET", "/v1/today");
    const late = await tap(a, { bubbleId: id, friendId: sam, answer: "no" });
    expect([late.statusCode, late.json()]).toEqual([409, { error: "not_waiting" }]);
    expect(await stateOf(id, sam)).toMatchObject({ state: "done" });
  });

  // "Older builds keep POST /check-in (Submit)." Break: a Submit refusing a day some of whose rows were tapped.
  it("lets an older build's Submit settle the rest of a day answered partly by tap", async () => {
    const id = await basketball([sam, priya]);
    await tap(a, { bubbleId: id, friendId: sam, answer: "yes" });
    const submit = await call(a, "POST", "/v1/check-in", {
      actionId: randomUUID(),
      answers: [{ bubbleId: id, friendId: priya, answer: "yes" }],
    });
    expect(submit.statusCode).toBe(200);
    expect(submit.json()).toMatchObject({ days: [{ day: SAT, result: "showed_up" }] });
    expect(await totalStars(a.id)).toBe(160);
  });
});

describe("opening the check-in again", () => {
  interface Day {
    day: string;
    rows: { friendId: string | null }[];
    answered: { bubbleId: string; answer: string }[];
  }
  const read = async (who: Signed) => (await call(who, "GET", "/v1/check-in")).json<{ days: Day[] }>().days;

  // "Settle opens the sheet with the answers already given." Break: a reopened sheet showing Sam's row unanswered
  // (or not at all), so he answers it again.
  it("shows the rows already answered, and the ones still waiting", async () => {
    const id = await basketball([sam, priya]);
    await tap(a, { bubbleId: id, friendId: sam, answer: "yes" });
    const [day] = await read(a);
    expect(day?.rows.map((r) => r.friendId)).toEqual([priya]);
    expect(day?.answered).toMatchObject([{ bubbleId: id, friendId: sam, day: SAT, answer: "yes", after: null, stars: { kind: 80 } }]);
  });

  // "A day all answered is listed with rows empty", until it settles. Break: the day dropping out of the sheet while
  // its answers can still change, or listed twice after a change.
  it("lists a day all answered with no rows waiting, showing only the latest answer", async () => {
    const id = await basketball();
    await tap(a, { bubbleId: id, friendId: sam, answer: "yes" });
    await tap(a, { bubbleId: id, friendId: sam, answer: "no", after: "new_day", newDay: "2026-12-15" });
    const days = await read(a);
    expect(days.map((d) => [d.day, d.rows.length])).toEqual([[SAT, 0]]);
    expect(days[0]?.answered).toMatchObject([{ answer: "no", after: "new_day", newDay: "2026-12-15" }]);
    accounts.clock.now = at("2026-12-13T09:16:00Z");
    expect(await read(a)).toEqual([]);
  });

  // "Two accounts": B's check-in never lists A's answers. Break: answers read by bubble id or day alone.
  it("never shows someone else's answers", async () => {
    const id = await basketball();
    await tap(a, { bubbleId: id, friendId: sam, answer: "yes" });
    const b = await signedUp("Europe/Paris");
    expect(await read(b)).toEqual([]);
  });
});

describe("what a day comes to as it stands", () => {
  const standing = async () =>
    (await call(a, "GET", "/v1/check-in")).json<{ days: { day: string; standing: string }[] }>().days.map((d) => [d.day, d.standing]);
  const standingAfter = async (body: Tap) => (await tap(a, body)).json<{ standing: string }>().standing;

  // "The last row answered, on a cleared day: the day's header turns maroon" (specs/008-stars-streak "Finishing the
  // check-in"): the sheet reads this. Break: a day all answered with a Yes for a friend not read as showed up.
  it("says a day with something done for a friend shows up, on the tap and on a read", async () => {
    const id = await basketball();
    expect(await standingAfter({ bubbleId: id, friendId: sam, answer: "yes" })).toBe("showed_up");
    expect(await standing()).toEqual([[SAT, "showed_up"]]);
  });

  // Break: a day with a row still waiting called cleared or missed before it's all answered.
  it("says a day with a row still waiting is open", async () => {
    const id = await basketball([sam, priya]);
    expect(await standingAfter({ bubbleId: id, friendId: sam, answer: "yes" })).toBe("open");
    expect(await standing()).toEqual([[SAT, "open"]]);
  });

  // "A changed answer that breaks the day takes the header back." Break: the standing kept from the first answer.
  it("says a No on a promise with a friend makes the day missed, also after a Yes", async () => {
    const id = await basketball();
    await tap(a, { bubbleId: id, friendId: sam, answer: "yes" });
    expect(await standingAfter({ bubbleId: id, friendId: sam, answer: "no" })).toBe("missed");
  });

  // A quiet day keeps the usual words. Break: a day where nothing was done for anyone read as showed up.
  it("says a day with nothing done for anyone is quiet", async () => {
    const nudge = await rhythmNudge();
    accounts.clock.now = SUN_10AM;
    expect(await standingAfter({ bubbleId: nudge, friendId: sam, answer: "move_to_today" })).toBe("quiet");
  });

  // A settled day's result stands. Break: a tap sent again after its day settled (missed, with a row left unanswered)
  // working the standing out from the rows again, which no longer show the unanswered one, and saying it showed up.
  it("gives a tap sent again after its day settled the result the day settled with", async () => {
    await rhythmNudge();
    const id = await basketball();
    await call(a, "GET", "/v1/check-in");
    const actionId = randomUUID();
    await tap(a, { bubbleId: id, friendId: sam, answer: "yes" }, actionId);
    accounts.clock.now = at("2026-12-13T22:00:00Z");
    expect(await standing()).toEqual([]);
    const again = await tap(a, { bubbleId: id, friendId: sam, answer: "yes" }, actionId);
    expect(again.json<{ standing: string }>().standing).toBe("missed");
  });

  // Why the server says it: a promise called off on Today that day broke it, which the check-in's rows don't show.
  // Break: the standing worked out from the check-in's own answers, calling the day cleared while it will settle
  // missed.
  it("counts a promise called off on Today that day", async () => {
    const dinner = (await make(a, { day: SAT, friendIds: [priya] })).json<{ id: string }>().id;
    await call(a, "POST", `/v1/bubbles/${dinner}/call-off`, { actionId: randomUUID(), countsAsBroken: true });
    const id = await basketball();
    expect(await standingAfter({ bubbleId: id, friendId: sam, answer: "yes" })).toBe("missed");
  });
});
