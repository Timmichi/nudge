import { randomUUID } from "node:crypto";
import pg from "pg";
import { afterAll, beforeAll, beforeEach, describe, expect, it } from "vitest";
import { testAccounts, type TestAccounts } from "../support/accounts.js";
import { promiseHelpers, type Signed } from "../support/promises.js";

// GET /v1/today and a friend's rhythm: when "Catch up with Sam" is there (specs/008-stars-streak), and what a bubble
// reads (specs/006-nudges, "A bubble reads"). Expected answers from the specs.
const pool = new pg.Pool({ connectionString: process.env.DATABASE_URL, max: 2 });
let accounts: TestAccounts;
const { call, signedUp, friend, make } = promiseHelpers(() => accounts);

// Los Angeles (UTC-8). Thursday 10 December 2026, 10 am there.
const la = (local: string) => new Date(new Date(`${local}Z`).getTime() + 8 * 3600_000);
let a: Signed;
let sam: string;

// An open rhythm nudge for `who` (Sam unless named), made for `day` and due on `dueOn`. They were added one
// rhythm (14 days, friend()'s) before the due day, as the nightly job would have found them.
async function rhythmNudge(day: string, dueOn: string, who?: string): Promise<string> {
  const friendId = who ?? sam;
  const added = new Date(`${dueOn}T12:00:00Z`);
  added.setUTCDate(added.getUTCDate() - 14);
  await pool.query("update friends set created_at = $2 where id = $1", [friendId, la(added.toISOString().slice(0, 19))]);
  const made = await pool.query<{ id: string }>(
    `insert into bubbles (kind, nudge_type, text, counts_as, day, due_on, rerolls_left, written_by)
     values ('nudge', 'rhythm', 'Send that playlist', 'text', $1, $2, 3, 'nudge') returning id`,
    [day, dueOn],
  );
  const id = made.rows[0]?.id ?? "";
  await pool.query("insert into bubble_members (bubble_id, user_id, friend_id, nudge_key) values ($1, $2, $3, $4)", [
    id,
    a.id,
    friendId,
    `rhythm:${friendId}`,
  ]);
  return id;
}

interface TodayBubble {
  id: string;
  daysLate?: number;
  writtenBy: string;
  rerollsLeft?: number;
  notToday?: string;
}
const today = async (): Promise<{ bubbles: TodayBubble[]; total: number }> => {
  const day = (await call(a, "GET", "/v1/today")).json<{ days: { bubbles: TodayBubble[]; total: number }[] }>().days[0];
  return { bubbles: day?.bubbles ?? [], total: day?.total ?? -1 };
};
const ids = async (): Promise<string[]> => (await today()).bubbles.map((b) => b.id);
const promiseOn = async (day: string): Promise<string> =>
  (await make(a, { day, friendIds: [sam] })).json<{ id: string }>().id;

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

// specs/008-stars-streak, "Being late" and "The bubbles". Sam's rhythm is 14 days; he's due on Friday the 11th unless a
// test says otherwise.
describe("'Catch up with Sam' on Today", () => {
  const on = (day: string) => (accounts.clock.now = la(`${day}T10:00:00`));

  // "Nothing about the due day shows on Today before it." Break: the bubble a day early, in the strip's count, or gone
  // once he's late.
  it("comes on his due day and stays while he's late", async () => {
    const bubble = await rhythmNudge("2026-12-11", "2026-12-11");
    expect(await today()).toMatchObject({ bubbles: [], total: 0 });
    on("2026-12-11");
    const due = await today();
    expect(due).toMatchObject({ bubbles: [{ id: bubble }], total: 1 });
    expect(due.bubbles[0]).not.toHaveProperty("daysLate");
    on("2026-12-13");
    expect((await today()).bubbles).toMatchObject([{ id: bubble, daysLate: 2 }]);
  });

  // "Unless Leo has another bubble that day." Break: both on Today, or Sam gone from Today for good once the other one
  // is skipped.
  it("waits behind another bubble of his on the due day, and is back once that's skipped", async () => {
    const bubble = await rhythmNudge("2026-12-11", "2026-12-11");
    on("2026-12-11");
    const made = await pool.query<{ id: string }>(
      "insert into bubbles (kind, nudge_type, text, counts_as, day) values ('nudge', 'just_in_time', 'Ask how the job is going', 'text', '2026-12-11') returning id",
    );
    const ask = made.rows[0]?.id ?? "";
    await pool.query("insert into bubble_members (bubble_id, user_id, friend_id) values ($1, $2, $3)", [ask, a.id, sam]);
    expect(await ids()).toEqual([ask]);
    await call(a, "POST", `/v1/bubbles/${ask}/skip`, { actionId: randomUUID() });
    expect(await ids()).toEqual([bubble]);
  });

  // Break: someone else's bubble hiding Sam's.
  it("shows beside another friend's bubble", async () => {
    const bubble = await rhythmNudge("2026-12-11", "2026-12-11");
    on("2026-12-11");
    const run = (await make(a, { day: "2026-12-11" })).json<{ id: string }>().id;
    expect((await ids()).sort()).toEqual([bubble, run].sort());
  });

  // "A promise never moves a due day. Leo is due Wednesday and you promise a call on Friday: Leo is late on Thursday,
  // and 'Catch up with Leo' stays on Today until you do something." Break: the promise hiding it, or Sam not late.
  it("stays when a promise is for a day after the due day", async () => {
    const bubble = await rhythmNudge("2026-12-11", "2026-12-11");
    await promiseOn("2026-12-13");
    on("2026-12-11");
    expect(await ids()).toEqual([bubble]);
    on("2026-12-12");
    expect((await today()).bubbles).toMatchObject([{ id: bubble, daysLate: 1 }]);
  });

  // "A promise dated from today to the due day stands in for the due bubble until its day, and one missed day is never
  // two misses." Break: two bubbles about the same missed Friday.
  it("lets a promise for the due day stand in, also once that's missed", async () => {
    await rhythmNudge("2026-12-11", "2026-12-11");
    const dinner = await promiseOn("2026-12-11");
    on("2026-12-11");
    expect(await ids()).toEqual([dinner]);
    on("2026-12-12");
    expect((await today()).bubbles).toMatchObject([{ id: dinner, daysLate: 1 }]);
  });
});

describe("a bubble on Today reads", () => {
  // Spec "A bubble reads": writtenBy, rerollsLeft (rhythm only). notToday stays for the app on TestFlight, always
  // locked. Break: a field missing or wrong, or rerolls on a promise.
  it("whose words it is, its rerolls left, and Not today locked", async () => {
    const nudge = await rhythmNudge("2026-12-10", "2026-12-10");
    // A promise with someone else, so Sam's is still there.
    const run = (await make(a, { day: "2026-12-10" })).json<{ id: string }>().id;
    const [first, second] = (await today()).bubbles;
    expect([first, second]).toEqual([
      expect.objectContaining({ id: run, writtenBy: "you" }),
      expect.objectContaining({ id: nudge, writtenBy: "nudge", rerollsLeft: 3, notToday: "locked_due_today" }),
    ]);
    expect(first).not.toHaveProperty("rerollsLeft");
    expect(first).not.toHaveProperty("notToday");
  });

  // Spec "A bubble reads": a birthday nudge's label is "BIRTHDAY · DEC 19" and its line "Turns 30", from the friend's
  // birthday. Break: Today still sending F3's "Birthday · today" for the week-before nudge, or no age.
  it("a birthday nudge's date and the age it turns", async () => {
    await pool.query("update friends set birthday_month = 12, birthday_day = 19, birthday_year = 1996 where id = $1", [sam]);
    const made = await pool.query<{ id: string }>(
      "insert into bubbles (kind, nudge_type, text, counts_as, day) values ('nudge', 'birthday', 'Plan something special', 'think_of_them', '2026-12-10') returning id",
    );
    await pool.query("insert into bubble_members (bubble_id, user_id, friend_id) values ($1, $2, $3)", [made.rows[0]?.id, a.id, sam]);
    expect((await today()).bubbles[0]).toMatchObject({ label: "Birthday · Dec 19", line: "Turns 30", birthdayToday: false });
  });

  // Review of #229: answering a birthday nudge with Promise keeps its nudge type. Break: the promise reading as a
  // birthday ("Birthday · today", the rainbow) instead of "Promise · 6 PM".
  it("a promise made from a birthday nudge reads as a promise", async () => {
    await pool.query("update friends set birthday_month = 12, birthday_day = 10 where id = $1", [sam]);
    const made = await pool.query<{ id: string }>(
      "insert into bubbles (kind, nudge_type, text, counts_as, day) values ('nudge', 'birthday', 'Text happy birthday', 'text', '2026-12-10') returning id",
    );
    const id = made.rows[0]?.id ?? "";
    await pool.query("insert into bubble_members (bubble_id, user_id, friend_id) values ($1, $2, $3)", [id, a.id, sam]);
    await call(a, "POST", `/v1/bubbles/${id}/promise`, { day: "2026-12-10", time: "18:00" });
    const promise = (await today()).bubbles[0];
    expect(promise).toMatchObject({ id, label: "Promise · 6 PM" });
    expect(promise).not.toHaveProperty("birthdayToday");
  });

  // Spec "A bubble reads": renewsRhythmFor (whose rhythm it renews, and the next due day if done on its day); a
  // promise's friends gain rhythmDueOn. Sam weekly, added Thu Dec 3: due today, Thu Dec 10. Break: the mark missing on
  // Today, the wrong next due day, or no due day for the move warning.
  it("whose rhythm it renews, and a promise's friends' due day", async () => {
    await pool.query("update friends set rhythm_days = 7, created_at = $2 where id = $1", [sam, la("2026-12-03T12:00:00")]);
    const made = await pool.query<{ id: string }>(
      "insert into bubbles (kind, nudge_type, text, counts_as, day) values ('nudge', 'just_in_time', 'Ask how the job is going', 'text', '2026-12-10') returning id",
    );
    await pool.query("insert into bubble_members (bubble_id, user_id, friend_id) values ($1, $2, $3)", [made.rows[0]?.id, a.id, sam]);
    const dinner = await promiseOn("2026-12-10");
    const bubbles = (await call(a, "GET", "/v1/today")).json<{ days: { bubbles: { id: string }[] }[] }>().days[0]?.bubbles ?? [];
    const mark = { renewsRhythmFor: [{ friendId: sam, nextDueOn: "2026-12-17" }] };
    expect(bubbles.find((b) => b.id === made.rows[0]?.id)).toMatchObject(mark);
    expect(bubbles.find((b) => b.id === dinner)).toMatchObject({ ...mark, friends: [{ id: sam, rhythmDueOn: "2026-12-10", rhythmOverdue: false }] });
  });

  // Spec "A bubble reads": no warning when another open promise with Sam also stands in, since moving one loses
  // nothing. Break: the app warns about a move that still leaves Sam's due day kept by the other promise.
  it("leaves out the due day when two promises stand in for the same friend", async () => {
    await pool.query("update friends set rhythm_days = 7, created_at = $2 where id = $1", [sam, la("2026-12-04T12:00:00")]);
    const coffee = await promiseOn("2026-12-10");
    const dinner = await promiseOn("2026-12-11");
    type Shown = { id: string; friends: { id: string }[] };
    const days = (await call(a, "GET", "/v1/today")).json<{ days: { bubbles: Shown[] }[] }>().days;
    for (const [day, id] of [[0, coffee], [1, dinner]] as const) {
      const promise = days[day]?.bubbles.find((b) => b.id === id);
      expect(promise?.friends).toEqual([expect.objectContaining({ id: sam })]);
      expect(promise?.friends[0]).not.toHaveProperty("rhythmDueOn");
      expect(promise?.friends[0]).not.toHaveProperty("rhythmOverdue");
    }
  });

  // A promise after the due day never stood in for it, so moving it changes nothing. Sam weekly, due Tue Dec 1. Break:
  // the app warning about moving a promise that isn't what keeps Sam from being late.
  it("leaves out the due day of a promise dated after it", async () => {
    await pool.query("update friends set rhythm_days = 7, created_at = $2 where id = $1", [sam, la("2026-11-24T12:00:00")]);
    await promiseOn("2026-12-12");
    const days = (await call(a, "GET", "/v1/today")).json<{ days: { bubbles: { friends: object[] }[] }[] }>().days;
    expect(days[2]?.bubbles[0]?.friends[0]).toMatchObject({ id: sam });
    expect(days[2]?.bubbles[0]?.friends[0]).not.toHaveProperty("rhythmDueOn");
  });
});
