import { randomUUID } from "node:crypto";
import pg from "pg";
import { afterAll, beforeAll, describe, expect, it } from "vitest";
import { testAccounts, type TestAccounts } from "../support/accounts.js";
import { dueBubble } from "../support/due-friend.js";
import { promiseHelpers } from "../support/promises.js";

// madeAt: an answer tapped with no connection and sent later (specs/020-offline "Saving": Tuesday night's Did it counts
// for Tuesday). The expected answer is what the same tap leaves when it gets here at once.
const pool = new pg.Pool({ connectionString: process.env.DATABASE_URL, max: 2 });
let accounts: TestAccounts;
const { call, signedUp, friend, make } = promiseHelpers(() => accounts);

beforeAll(async () => {
  accounts = await testAccounts(pool);
});
afterAll(async () => {
  accounts.clock.now = null;
  await accounts.app.close();
  await pool.end();
});

// Los Angeles (UTC-8). 1 AM on Wednesday is still Tuesday, December 29.
const la = (local: string) => new Date(new Date(`${local}Z`).getTime() + 8 * 3600_000);
const TAPPED = la("2026-12-30T01:00:00");
const WEDNESDAY = la("2026-12-30T12:00:00");

// On Tuesday: a promise to call Mom, a nudge about Mom for that day only, and neither Mom nor Mia due for weeks. `late`:
// also Monday's promise to Mia, not kept. Nudge has an idea for each of them on Wednesday.
async function tuesday(late = false) {
  accounts.clock.now = la("2026-12-09T12:00:00");
  const who = await signedUp("America/Los_Angeles");
  const mom = await friend(who, "Mom");
  await dueBubble(pool, who.id, mom, "2026-12-09", "2027-01-20");
  const mia = await friend(who, "Mia");
  await dueBubble(pool, who.id, mia, "2026-12-09", "2027-01-20");
  accounts.clock.now = la("2026-12-28T12:00:00");
  const promise = (await make(who, { friendIds: [mom], day: "2026-12-29", text: "Call Mom", countsAs: "call" })).json<{ id: string }>().id;
  const monday = late
    ? (await make(who, { friendIds: [mia], day: "2026-12-28", text: "Call Mia", countsAs: "call" })).json<{ id: string }>().id
    : "";
  const idea = async (friendId: string, text: string, day: string) => {
    const made = await pool.query<{ id: string }>(
      "insert into bubbles (kind, nudge_type, text, counts_as, day) values ('nudge', 'just_in_time', $1, 'text', $2) returning id",
      [text, day],
    );
    const id = made.rows[0]?.id ?? "";
    await pool.query("insert into bubble_members (bubble_id, user_id, friend_id, state) values ($1, $2, $3, 'open')", [id, who.id, friendId]);
    return id;
  };
  const nudge = await idea(mom, "Ask about the trip", "2026-12-29");
  await idea(mom, "Ask about the garden", "2026-12-30");
  await idea(mia, "Ask about the new job", "2026-12-30");
  const send = (path: string, body: object, madeAt?: Date) =>
    call(who, "POST", path, { ...body, ...(madeAt === undefined ? {} : { madeAt: madeAt.toISOString() }) });
  const today = async () => (await call(who, "GET", "/v1/today")).json<{ streak: object; stars: object }>();
  return {
    who,
    mom,
    promise,
    monday,
    nudge,
    // The app's own id for the answer it sends.
    id: randomUUID(),
    send,
    today,
    left: async () => {
      const { streak, stars } = await today();
      const rows = async (sql: string) => (await pool.query<object>(sql, [who.id])).rows;
      const page = (await call(who, "GET", `/v1/friends/${mom}`)).json<{ standing: object; lastCaughtUpOn: string }>();
      // The two people compared each have a Mom of their own.
      return JSON.parse(JSON.stringify({
        streak,
        stars,
        standing: page.standing,
        lastCaughtUpOn: page.lastCaughtUpOn,
        answers: await rows(
          `select b.text, p.state, p.done_on::text from bubble_members p join bubbles b on b.id = p.bubble_id where p.user_id = $1 order by b.text, p.state, p.done_on`,
        ),
        paid: await rows("select day::text, amount, reason from star_events where user_id = $1 order by reason, amount"),
        misses: await rows("select day::text, ended_on::text, ended_by from misses where user_id = $1 order by day"),
      }).replaceAll(mom, "Mom")) as { lastCaughtUpOn: string };
    },
  };
}
type Someone = Awaited<ReturnType<typeof tuesday>>;

// The last word: whether it needs Monday's promise.
const ANSWERS: [string, (s: Someone, madeAt?: Date) => ReturnType<Someone["send"]>, late?: boolean][] = [
  ["Did it on a promise", (s, at) => s.send(`/v1/bubbles/${s.promise}/done`, { actionId: s.id }, at)],
  ["Did it on a late promise", (s, at) => s.send(`/v1/bubbles/${s.monday}/done`, { actionId: s.id }, at), true],
  ["Did it on a nudge that ended at 3 AM", (s, at) => s.send(`/v1/bubbles/${s.nudge}/done`, { actionId: s.id }, at)],
  ["Skip", (s, at) => s.send(`/v1/bubbles/${s.nudge}/skip`, { actionId: s.id }, at)],
  ["Call it off on its day", (s, at) => s.send(`/v1/bubbles/${s.promise}/call-off`, { actionId: s.id, countsAsBroken: true }, at)],
  ["Let it go", (s, at) => s.send(`/v1/bubbles/${s.monday}/let-go`, { actionId: s.id }, at), true],
  ["Mom cancelled", (s, at) => s.send(`/v1/bubbles/${s.promise}/friend-cancelled`, { friendId: s.mom }, at)],
  ["We caught up", (s, at) => s.send(`/v1/friends/${s.mom}/caught-up`, { id: s.id, countsAs: "call" }, at)],
];

describe("an answer tapped on Tuesday night and sent on Wednesday", () => {
  // Break: counting it for Wednesday (its stars, its catch-up, a miss for Tuesday, or the flame), refusing it because
  // Tuesday's nudge had ended by then, or ending Wednesday's idea for the same friend.
  it.each(ANSWERS)("%s leaves what it leaves when it's sent at once", async (_name, answer, withLate) => {
    const live = await tuesday(withLate);
    accounts.clock.now = TAPPED;
    expect((await answer(live)).statusCode).toBeLessThan(300);
    const late = await tuesday(withLate);
    accounts.clock.now = WEDNESDAY;
    // Wednesday's Today is read first, which settles Tuesday.
    await late.today();
    expect((await answer(late, TAPPED)).statusCode).toBeLessThan(300);
    expect(await late.left()).toEqual(await live.left());
  });

  // Break: Undo on a nudge's late Did it bringing back an open nudge from a day that's over.
  it("Undo leaves the nudge ended, as it was", async () => {
    const s = await tuesday();
    accounts.clock.now = WEDNESDAY;
    await s.today();
    const before = await s.left();
    const { changeId } = (await s.send(`/v1/bubbles/${s.nudge}/done`, { actionId: randomUUID() }, TAPPED)).json<{ changeId: string }>();
    expect((await s.send(`/v1/bubbles/${s.nudge}/undo`, { changeId })).statusCode).toBe(200);
    expect(await s.left()).toEqual(before);
  });
});

describe("how late an answer can be", () => {
  // Break: the limit off by a day, a refused answer changing something, or a late promise refused because it had turned
  // missed for good before the answer got here. Tuesday to the next Monday is 6 days.
  it.each(ANSWERS)("%s is taken 6 days later, and refused with nothing changed on the 7th", async (_name, answer, withLate) => {
    const sixth = await tuesday(withLate);
    accounts.clock.now = la("2027-01-04T12:00:00");
    await sixth.today();
    expect((await answer(sixth, TAPPED)).statusCode).toBeLessThan(300);

    const seventh = await tuesday(withLate);
    accounts.clock.now = la("2027-01-05T12:00:00");
    const before = await seventh.left();
    const refused = await answer(seventh, TAPPED);
    expect([refused.statusCode, refused.json()]).toEqual([409, { error: "too_old" }]);
    expect(await seventh.left()).toEqual(before);
  });

  // Break: telling you it couldn't be saved when it was, and only the server's reply got lost.
  it.each(ANSWERS)("%s already saved is answered again when it's sent after the 7th day", async (_name, answer, withLate) => {
    const s = await tuesday(withLate);
    accounts.clock.now = WEDNESDAY;
    await answer(s, TAPPED);
    accounts.clock.now = la("2027-01-06T12:00:00");
    const before = await s.left();
    expect((await answer(s, TAPPED)).statusCode).toBe(200);
    expect(await s.left()).toEqual(before);
  });

  // Break: taking Did it on any promise marked missed, and undoing that you let go of it.
  it("a promise you let go of stays let go when Did it gets here later", async () => {
    const s = await tuesday(true);
    accounts.clock.now = WEDNESDAY;
    await s.send(`/v1/bubbles/${s.monday}/let-go`, { actionId: randomUUID() });
    accounts.clock.now = la("2027-01-04T12:00:00");
    const before = await s.left();
    const refused = await s.send(`/v1/bubbles/${s.monday}/done`, { actionId: randomUUID() }, TAPPED);
    expect([refused.statusCode, refused.json()]).toEqual([409, { error: "not_open" }]);
    expect(await s.left()).toEqual(before);
  });

  // Break: counting the 6 days you can pick from the day it got here (Thursday), not the day you tapped it (Tuesday).
  it("takes the earlier day you picked", async () => {
    const s = await tuesday();
    accounts.clock.now = la("2026-12-22T12:00:00");
    const lunch = (await make(s.who, { friendIds: [s.mom], day: "2026-12-23", text: "Lunch", countsAs: "meet_up" })).json<{ id: string }>().id;
    accounts.clock.now = la("2026-12-31T12:00:00");
    const kept = await s.send(`/v1/bubbles/${lunch}/done`, { actionId: s.id, day: "2026-12-23" }, TAPPED);
    expect(kept.json()).toMatchObject({ bubble: { state: "done", friends: [{ doneOn: "2026-12-23" }] } });
    const caughtUp = await s.send(`/v1/friends/${s.mom}/caught-up`, { id: randomUUID(), countsAs: "call", day: "2026-12-23" }, TAPPED);
    expect(caughtUp.json()).toMatchObject({ bubble: { state: "done", friends: [{ doneOn: "2026-12-23" }] } });
  });

  // Break: a phone whose clock runs ahead putting a catch-up on a day still to come.
  it("counts for now when the phone's clock is ahead", async () => {
    const s = await tuesday();
    accounts.clock.now = WEDNESDAY;
    await s.send(`/v1/friends/${s.mom}/caught-up`, { id: randomUUID(), countsAs: "call" }, la("2027-02-01T12:00:00"));
    expect((await s.left()).lastCaughtUpOn).toBe("2026-12-30");
  });
});
