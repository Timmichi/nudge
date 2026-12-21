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

describe("a settled day", () => {
  // A row answered and settled waits no more. Break: an answer rewriting a day already counted.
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
