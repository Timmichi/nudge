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
}
const tap = (who: Signed, body: Tap, actionId = randomUUID()) => call(who, "POST", "/v1/check-in/answers", { day: SAT, ...body, actionId });
const stateOf = async (bubbleId: string, friendId: string | null) =>
  (await pool.query<{ state: string; done_on: string | null }>(
    "select state, done_on::text as done_on from bubble_members where bubble_id = $1 and friend_id is not distinct from $2::uuid",
    [bubbleId, friendId],
  )).rows[0];
const totalStars = async (userId: string) =>
  (await pool.query<{ n: number }>("select coalesce(sum(amount), 0)::int as n from star_events where user_id = $1", [userId])).rows[0]?.n;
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
  // nudge Yes or Skip". Break: any answer taken for any row.
  it("refuses an answer the row doesn't offer", async () => {
    const id = await basketball();
    const refused = [
      { bubbleId: id, friendId: sam, answer: "skip" },
      { bubbleId: id, friendId: sam, answer: "move_to_today" },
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
