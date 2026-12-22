import { randomUUID } from "node:crypto";
import pg from "pg";
import { afterAll, beforeAll, beforeEach, describe, expect, it } from "vitest";
import { testAccounts, type TestAccounts } from "../support/accounts.js";
import { promiseHelpers, type Signed } from "../support/promises.js";

// POST /v1/bubbles/:id/skip and /not-today (specs/006-nudges, "The rules" and "The API"). Expected from the spec: Skip
// only on a just-in-time or birthday nudge, Not today only on a rhythm nudge and never on its due day; Not today puts
// it on tomorrow's board and never moves due_on; both have Undo; a resent actionId changes nothing.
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
const dueOn = async (id: string): Promise<string | undefined> =>
  (await pool.query<{ due: string }>("select due_on::text as due from bubbles where id = $1", [id])).rows[0]?.due;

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
    const rhythm = await nudge("rhythm", "Text Sam", "2026-12-10", "2026-12-12");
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
  // Spec: "`day` = tomorrow; it shows on tomorrow's board and, with its friend's photo, on tomorrow in the strip";
  // "Not today never touches `due_on`". Break: it staying on Today, missing from Friday's board or Friday's pill, or
  // its due day moved.
  it("puts a rhythm nudge on tomorrow's board and in its pill, its due day kept", async () => {
    const rhythm = await nudge("rhythm", "Text Sam", "2026-12-10", "2026-12-12");
    const sent = await notToday(a, rhythm);
    expect(sent.json()).toMatchObject({ bubble: { id: rhythm, state: "open", day: "2026-12-11" } });
    const [today, friday] = await boards(a);
    expect(today?.ids).not.toContain(rhythm);
    expect(friday).toEqual({ ids: [rhythm], total: 1 });
    expect(await dueOn(rhythm)).toBe("2026-12-12");
    // Friday comes: it's on Today.
    accounts.clock.now = la("2026-12-11T03:00:00");
    expect((await boards(a))[0]?.ids).toEqual([rhythm]);
  });

  // Break: a resend moving it a second day, or Undo leaving it on tomorrow's board.
  it("is the same when resent, and undoable", async () => {
    const rhythm = await nudge("rhythm", "Text Sam", "2026-12-10", "2026-12-12");
    const actionId = randomUUID();
    const sent = await notToday(a, rhythm, actionId);
    expect((await notToday(a, rhythm, actionId)).json()).toEqual(sent.json());
    const undone = await undo(a, rhythm, sent.json<{ changeId: string }>().changeId);
    expect(undone.json()).toMatchObject({ day: "2026-12-10" });
    expect((await boards(a))[0]?.ids).toEqual([rhythm]);
  });

  // Spec: "never on its due day; from the day after, again every day". Break: allowed on the due day, or refused
  // again once overdue.
  it("is refused on its due day, and allowed every day once overdue", async () => {
    const dueToday = await nudge("rhythm", "Text Sam", "2026-12-10", "2026-12-10");
    const due = await notToday(a, dueToday);
    expect([due.statusCode, due.json()]).toEqual([409, { error: "due_today" }]);
    const overdue = await nudge("rhythm", "Call Sam", "2026-12-10", "2026-12-08"); // overdue: the check-in moved it to today (F7)
    expect((await notToday(a, overdue)).json()).toMatchObject({ bubble: { day: "2026-12-11" } });
    accounts.clock.now = la("2026-12-11T10:00:00");
    expect((await notToday(a, overdue)).json()).toMatchObject({ bubble: { day: "2026-12-12" } });
  });

  // Spec: 409 not_rhythm, 409 not_open. Break: Not today on a just-in-time nudge or a promise, or on one already sent
  // to tomorrow (it isn't on today's board to send).
  it("refuses any other bubble, and one already sent to tomorrow", async () => {
    const offer = await nudge("just_in_time", "Ask how the interview went", "2026-12-10");
    const promise = (await make(a, { day: "2026-12-11", friendIds: [sam] })).json<{ id: string }>().id;
    const rhythm = await nudge("rhythm", "Text Sam", "2026-12-10", "2026-12-12");
    expect((await notToday(a, offer)).json()).toEqual({ error: "not_rhythm" });
    expect((await notToday(a, promise)).json()).toEqual({ error: "not_rhythm" });
    await notToday(a, rhythm);
    expect((await notToday(a, rhythm)).json()).toEqual({ error: "not_open" });
  });
});

// specs/003-friends, "Taking a break": no nudges for them, so none to answer. Break: Skip or Not today answering a
// nudge that's on no board.
describe("Skip and Not today for a friend you're taking a break from", () => {
  it("is 409 not_open", async () => {
    const offer = await nudge("just_in_time", "Ask how the interview went", "2026-12-10");
    const rhythm = await nudge("rhythm", "Text Sam", "2026-12-10", "2026-12-12");
    await call(a, "PUT", `/v1/friends/${sam}/break`, {});
    expect((await skip(a, offer)).json()).toEqual({ error: "not_open" });
    expect((await notToday(a, rhythm)).json()).toEqual({ error: "not_open" });
  });
});

describe("Skip and Not today on someone else's bubble or action", () => {
  // Break: answering another account's nudge, or a resent actionId answering for a different bubble.
  it("is 404 on another account's nudge, and 400 for an actionId used on another bubble", async () => {
    const offer = await nudge("just_in_time", "Ask how the interview went", "2026-12-10");
    const rhythm = await nudge("rhythm", "Text Sam", "2026-12-10", "2026-12-12");
    const b = await signedUp("America/Los_Angeles");
    expect((await skip(b, offer)).statusCode).toBe(404);
    expect((await notToday(b, rhythm)).statusCode).toBe(404);
    const actionId = randomUUID();
    await skip(a, offer, actionId);
    expect((await notToday(a, rhythm, actionId)).statusCode).toBe(400);
  });
});
