import { randomUUID } from "node:crypto";
import pg from "pg";
import { afterAll, beforeAll, beforeEach, describe, expect, it } from "vitest";
import { testAccounts, type TestAccounts } from "../support/accounts.js";
import { promiseHelpers, type Signed } from "../support/promises.js";

// POST /v1/bubbles/:id/skip and /not-today (specs/006-nudges, "The rules" and "The API"). Expected from the spec: Skip
// only on a just-in-time or birthday nudge, with Undo, and a resent actionId changes nothing. Not today is going:
// always refused.
const pool = new pg.Pool({ connectionString: process.env.DATABASE_URL, max: 2 });
let accounts: TestAccounts;
const { call, signedUp, friend, make } = promiseHelpers(() => accounts);
const skip = (who: Signed, id: string, actionId = randomUUID()) => call(who, "POST", `/v1/bubbles/${id}/skip`, { actionId });
const notToday = (who: Signed, id: string, actionId = randomUUID()) =>
  call(who, "POST", `/v1/bubbles/${id}/not-today`, { actionId });
const undo = (who: Signed, id: string, changeId: string) => call(who, "POST", `/v1/bubbles/${id}/undo`, { changeId });

// Los Angeles (UTC-8). Thursday 10 December 2026, 10 am there.
const la = (local: string) => new Date(new Date(`${local}Z`).getTime() + 8 * 3600_000);
let a: Signed;
let sam: string;

// A nudge from Nudge for Sam, shown from `day`; a rhythm one is due on `dueOn`.
async function nudge(type: "rhythm" | "just_in_time" | "birthday", text: string, day: string, dueOn?: string): Promise<string> {
  const made = await pool.query<{ id: string }>(
    `insert into bubbles (kind, nudge_type, text, counts_as, day, due_on) values ('nudge', $1, $2, 'text', $3, $4) returning id`,
    [type, text, day, dueOn ?? null],
  );
  const id = made.rows[0]?.id ?? "";
  await pool.query("insert into bubble_members (bubble_id, user_id, friend_id, state) values ($1, $2, $3, 'open')", [id, a.id, sam]);
  return id;
}

interface Board {
  days: { date: string; bubbles: { id: string }[]; total: number }[];
}
// The ids on each of the strip's days, today first.
const boards = async (who: Signed): Promise<{ ids: string[]; total: number }[]> =>
  (await call(who, "GET", "/v1/today")).json<Board>().days.map((d) => ({ ids: d.bubbles.map((b) => b.id), total: d.total }));

beforeAll(async () => {
  accounts = await testAccounts(pool);
});

beforeEach(async () => {
  accounts.clock.now = la("2026-12-10T10:00:00");
  a = await signedUp("America/Los_Angeles");
  sam = await friend(a, "Sam");
});

afterAll(async () => {
  await accounts.app.close();
  await pool.end();
});

describe("POST /v1/bubbles/:id/skip", () => {
  // Break: Skip leaving it on Today, a resend answering differently or making a second change, or Undo not bringing
  // it back.
  it("takes a just-in-time nudge off Today for good, the same when resent, and undoable", async () => {
    const offer = await nudge("just_in_time", "Ask how the interview went", "2026-12-10");
    const actionId = randomUUID();
    const skipped = await skip(a, offer, actionId);
    expect(skipped.json()).toMatchObject({ bubble: { id: offer, state: "skipped" } });
    expect((await skip(a, offer, actionId)).json()).toEqual(skipped.json());
    expect((await boards(a))[0]?.ids).not.toContain(offer);
    const undone = await undo(a, offer, skipped.json<{ changeId: string }>().changeId);
    expect(undone.json()).toMatchObject({ id: offer, state: "open" });
    expect((await boards(a))[0]?.ids).toContain(offer);
  });

  // Spec: "Skip: just-in-time and birthday only". Break: a birthday nudge refused.
  it("skips a birthday nudge", async () => {
    const birthday = await nudge("birthday", "Sam's birthday is Saturday", "2026-12-10");
    expect((await skip(a, birthday)).json()).toMatchObject({ bubble: { state: "skipped" } });
  });

  // Spec: 409 not_skippable (a rhythm nudge or a promise), 409 not_open. Break: skipping a rhythm nudge (it has no
  // Skip), a promise (that's Call it off), or one already answered.
  it("refuses a rhythm nudge, a promise, and one already skipped", async () => {
    const rhythm = await nudge("rhythm", "Text Sam", "2026-12-10", "2026-12-10");
    const promise = (await make(a, { day: "2026-12-11", friendIds: [sam] })).json<{ id: string }>().id;
    const offer = await nudge("just_in_time", "Ask how the interview went", "2026-12-10");
    await skip(a, offer);
    expect((await skip(a, rhythm)).json()).toEqual({ error: "not_skippable" });
    expect((await skip(a, promise)).json()).toEqual({ error: "not_skippable" });
    const again = await skip(a, offer);
    expect([again.statusCode, again.json()]).toEqual([409, { error: "not_open" }]);
  });
});

describe("POST /v1/bubbles/:id/not-today", () => {
  // specs/008-stars-streak, "Today": "Catch up with Leo" has no Not today, on the due day or late. The app on
  // TestFlight still sends it, and reads due_today as "can't wait". Break: the bubble leaving Today, or an answer the
  // old app can't read.
  it.each(["2026-12-10", "2026-12-08"])("is refused on a rhythm nudge due %s, which stays on Today", async (due) => {
    const rhythm = await nudge("rhythm", "Text Sam", due, due);
    const answer = await notToday(a, rhythm);
    expect([answer.statusCode, answer.json()]).toEqual([409, { error: "due_today" }]);
    expect((await boards(a))[0]?.ids).toEqual([rhythm]);
  });

  // Break: Not today on a just-in-time nudge or a promise answering as if it were the due day's bubble.
  it("is 409 not_rhythm on any other bubble", async () => {
    const offer = await nudge("just_in_time", "Ask how the interview went", "2026-12-10");
    const promise = (await make(a, { day: "2026-12-11", friendIds: [sam] })).json<{ id: string }>().id;
    expect((await notToday(a, offer)).json()).toEqual({ error: "not_rhythm" });
    expect((await notToday(a, promise)).json()).toEqual({ error: "not_rhythm" });
  });
});

// specs/003-friends, "Taking a break": no nudges for them, so none to answer. Break: Skip answering a nudge that's on
// no board.
describe("Skip for a friend you're taking a break from", () => {
  it("is 409 not_open", async () => {
    const offer = await nudge("just_in_time", "Ask how the interview went", "2026-12-10");
    await call(a, "PUT", `/v1/friends/${sam}/break`, {});
    expect((await skip(a, offer)).json()).toEqual({ error: "not_open" });
  });
});

describe("Skip and Not today on someone else's bubble or action", () => {
  // Break: answering another account's nudge, or a resent actionId answering for a different bubble.
  it("is 404 on another account's nudge, and 400 for an actionId used on another bubble", async () => {
    const offer = await nudge("just_in_time", "Ask how the interview went", "2026-12-10");
    const rhythm = await nudge("rhythm", "Text Sam", "2026-12-10", "2026-12-10");
    const b = await signedUp("America/Los_Angeles");
    expect((await skip(b, offer)).statusCode).toBe(404);
    expect((await notToday(b, rhythm)).statusCode).toBe(404);
    const actionId = randomUUID();
    await skip(a, offer, actionId);
    const other = await nudge("just_in_time", "Ask about the new flat", "2026-12-10");
    expect((await skip(a, other, actionId)).statusCode).toBe(400);
  });
});
