import { randomUUID } from "node:crypto";
import pg from "pg";
import { afterAll, beforeAll, beforeEach, describe, expect, it } from "vitest";
import { testAccounts, type TestAccounts } from "../support/accounts.js";
import { dueBubble } from "../support/due-friend.js";
import { promiseHelpers, type Signed } from "../support/promises.js";

// Answering the check-in's questions (specs/008-stars-streak "The check-in"). Leo was last caught up on Wed, Dec 23 with
// a 7-day rhythm, so he was due Wed, Dec 30 and is late from Thursday. Dinner with Mia was promised for that Wednesday
// too. Expected answers from the spec.
const pool = new pg.Pool({ connectionString: process.env.DATABASE_URL, max: 2 });
let accounts: TestAccounts;
const { call, signedUp, friend, make } = promiseHelpers(() => accounts);
let a: Signed;
let leo: string;
let mia: string;
let dueLeo: string;
let dinner: string;

const at = (day: string) => {
  accounts.clock.now = new Date(`${day}T10:00:00-08:00`);
};
const answer = (who: Signed, bubbleId: string, friendId: string, body: object) =>
  call(who, "POST", "/v1/check-in/answers", { actionId: randomUUID(), bubbleId, friendId, day: "2026-12-30", ...body });
interface Asked {
  shortName: string;
  answer: string | null;
  doneOn: string | null;
}
const asked = async () =>
  (await call(a, "GET", "/v1/check-in")).json<{ questions: Asked[] }>().questions.map((q) => `${q.shortName} ${q.answer ?? "waiting"}`).sort();
const flame = async () => {
  const { streak } = (await call(a, "GET", "/v1/today")).json<{ streak: { days: number; flame: string } }>();
  return `${streak.flame} ${String(streak.days)}`;
};
const standing = async (friendId: string) =>
  (await call(a, "GET", `/v1/friends/${friendId}`)).json<{ standing: { tag: string; daysLate: number; dueOn: string | null } }>().standing;
const starsOf = async (bubbleId: string) =>
  (await pool.query<{ amount: number }>("select reason, amount, kind, day::text from star_events where bubble_id = $1 order by reason", [bubbleId])).rows;

beforeAll(async () => {
  accounts = await testAccounts(pool);
});

beforeEach(async () => {
  at("2026-12-28");
  a = await signedUp("America/Los_Angeles");
  leo = await friend(a, "Leo");
  mia = await friend(a, "Mia");
  await pool.query("update friends set created_at = '2026-12-23T20:00:00Z' where id = $1", [mia]);
  dueLeo = await dueBubble(pool, a.id, leo, "2026-12-23", "2026-12-30");
  dinner = (await make(a, { friendIds: [mia], day: "2026-12-30", text: "Dinner" })).json<{ id: string }>().id;
  at("2026-12-31");
});

afterAll(async () => {
  accounts.clock.now = null;
  await accounts.app.close();
  await pool.end();
});

describe("answering a question", () => {
  // Break: a Yes counted today, so Leo stays a day late and Wednesday's flame is lost.
  it("a Yes counts on the day itself, so nothing was late", async () => {
    await answer(a, dinner, mia, { answer: "cancelled" });
    expect(await flame()).toBe("paused 8");
    const res = await answer(a, dueLeo, leo, { answer: "yes", countsAs: "call" });
    expect(res.json()).toMatchObject({ row: { answer: "yes", doneOn: null }, stars: { kind: 20, keptYourWord: 0 }, dayAnswered: true });
    expect(await starsOf(dueLeo)).toEqual([{ reason: "kind", amount: 20, kind: "call", day: "2026-12-30" }]);
    // Seven days on from Wednesday.
    expect(await standing(leo)).toEqual({ tag: "caught_up", daysLate: 0, dueOn: "2027-01-06" });
    expect(await flame()).toBe("going 9");
  });

  // Break: what you picked under Yes ignored, paying the bubble's own kind.
  it("a Yes to a due day pays for what you did", async () => {
    await answer(a, dueLeo, leo, { answer: "yes", countsAs: "meet_up" });
    expect(await starsOf(dueLeo)).toEqual([{ reason: "kind", amount: 40, kind: "meet_up", day: "2026-12-30" }]);
  });

  // Break: Not yet asked again, or taken for a No that ends the promise.
  it("Not yet leaves it as it is and doesn't ask again the next day", async () => {
    expect((await answer(a, dinner, mia, { answer: "not_yet" })).statusCode).toBe(200);
    expect(await asked()).toEqual(["Leo waiting", "Mia not_yet"]);
    expect(await standing(mia)).toMatchObject({ daysLate: 1 });
    at("2027-01-01");
    expect(await asked()).toEqual(["Leo waiting"]);
    expect(await standing(mia)).toMatchObject({ daysLate: 2 });
  });

  // Break: a cancel costing the flame, or not counting as caught up from the promise's day.
  it("Mia cancelled costs nothing and starts her days again from that day", async () => {
    await answer(a, dueLeo, leo, { answer: "yes", countsAs: "call" });
    await answer(a, dinner, mia, { answer: "cancelled" });
    expect(await standing(mia)).toEqual({ tag: "caught_up", daysLate: 0, dueOn: "2027-01-13" });
    expect(await flame()).toBe("going 9");
  });

  // Break: Let it go waiting for the third day late.
  it("Let it go puts the flame out", async () => {
    await answer(a, dueLeo, leo, { answer: "yes", countsAs: "call" });
    expect((await answer(a, dinner, mia, { answer: "let_go" })).statusCode).toBe(200);
    expect(await flame()).toBe("out 0");
    expect((await standing(mia)).tag).toBe("drifting");
  });

  // Break: the second answer added to the first, so its stars or the flame going out stay.
  it("another answer replaces the first", async () => {
    await answer(a, dueLeo, leo, { answer: "yes", countsAs: "call" });
    await answer(a, dinner, mia, { answer: "let_go" });
    await answer(a, dinner, mia, { answer: "yes", doneOn: "2026-12-30" });
    expect(await flame()).toBe("going 9");
    expect((await starsOf(dinner)).map((s) => s.amount)).toEqual([10, 40]);
    await answer(a, dinner, mia, { answer: "not_yet" });
    expect(await starsOf(dinner)).toEqual([]);
    expect(await standing(mia)).toMatchObject({ daysLate: 1 });
    expect(await asked()).toEqual(["Leo yes", "Mia not_yet"]);
  });

  // Break: an old answer put back over a rhythm you set since, over a make-up promise for the same dinner (both would
  // count), or over Leo's next "Catch up with Leo" (one open at a time, so the request fails with a 500).
  it("an answer can't be changed once something was built on it", async () => {
    await answer(a, dueLeo, leo, { answer: "yes", countsAs: "call" });
    await answer(a, dinner, mia, { answer: "cancelled" });
    await call(a, "PATCH", `/v1/friends/${leo}`, { rhythm: { days: 30 } });
    expect((await answer(a, dueLeo, leo, { answer: "not_yet" })).statusCode).toBe(409);
    expect((await call(a, "POST", `/v1/bubbles/${dinner}/new-day`, { id: randomUUID(), day: "2027-01-02" })).statusCode).toBe(201);
    expect((await answer(a, dinner, mia, { answer: "yes", doneOn: "2026-12-30" })).statusCode).toBe(409);
    await pool.query("delete from friend_changes where friend_id = $1", [leo]);
    await dueBubble(pool, a.id, leo, "2026-12-30", "2027-01-06");
    expect((await answer(a, dueLeo, leo, { answer: "not_yet" })).statusCode).toBe(409);
  });

  // Break: the kind you picked staying on the bubble after you take the Yes back.
  it("taking back a Yes puts the bubble back as it was", async () => {
    await answer(a, dueLeo, leo, { answer: "yes", countsAs: "meet_up" });
    await answer(a, dueLeo, leo, { answer: "not_yet" });
    const bubble = await pool.query("select b.counts_as, m.state from bubbles b join bubble_members m on m.bubble_id = b.id where b.id = $1", [dueLeo]);
    expect(bubble.rows).toEqual([{ counts_as: "call", state: "open" }]);
    expect(await standing(leo)).toMatchObject({ daysLate: 1, dueOn: "2026-12-30" });
  });

  // Break: a day outside the last 6 rewriting days that are final, or a future one.
  it("refuses a day it can't have been, and words that don't fit", async () => {
    const statuses = [];
    for (const body of [
      { answer: "yes", doneOn: "2027-01-01" },
      { answer: "yes", doneOn: "2026-12-24" },
      { answer: "cancelled" },
      { answer: "let_go" },
      { answer: "not_yet", countsAs: "call" },
    ]) {
      statuses.push((await answer(a, dueLeo, leo, body)).statusCode);
    }
    expect(statuses).toEqual([400, 400, 400, 400, 400]);
    expect((await answer(a, dinner, mia, { answer: "yes", countsAs: "call" })).statusCode).toBe(400);
    expect(await asked()).toEqual(["Leo waiting", "Mia waiting"]);
  });

  // Break: a resend after a lost answer paying twice.
  it("a resend answers the same and pays once", async () => {
    const body = { actionId: randomUUID(), answer: "yes", countsAs: "call" };
    const first = (await answer(a, dueLeo, leo, body)).json<{ changeId: string }>();
    expect((await answer(a, dueLeo, leo, body)).json()).toMatchObject({ changeId: first.changeId });
    expect(await starsOf(dueLeo)).toHaveLength(1);
  });

  // Break: a row found by its bubble alone.
  it("someone else can't answer yours", async () => {
    const b = await signedUp("America/Los_Angeles");
    const res = await answer(b, dinner, mia, { answer: "let_go" });
    expect([res.statusCode, res.json()]).toEqual([409, { error: "not_waiting" }]);
    expect(await asked()).toEqual(["Leo waiting", "Mia waiting"]);
  });
});
