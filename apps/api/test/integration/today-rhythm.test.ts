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

// A nudge of another kind for Sam, for that day.
async function nudgeOn(type: "just_in_time" | "birthday", text: string, day: string): Promise<string> {
  const made = await pool.query<{ id: string }>(
    `insert into bubbles (kind, nudge_type, text, details, counts_as, day, written_by)
     values ('nudge', $1, $2, 'The Stripe one.', 'text', $3, 'nudge') returning id`,
    [type, text, day],
  );
  const id = made.rows[0]?.id ?? "";
  await pool.query("insert into bubble_members (bubble_id, user_id, friend_id) values ($1, $2, $3)", [id, a.id, sam]);
  return id;
}
const idea = (text: string, day: string) => nudgeOn("just_in_time", text, day);

interface TodayBubble {
  id: string;
  state: string;
  suggestion?: string;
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

  // "A nudge for a friend who's due is a small suggestion on 'Catch up with Leo', never its own bubble." Break: the idea
  // hiding Sam on his due day, a bubble of its own beside him, or gone from his bubble once he's late.
  it("holds Nudge's idea for him as its suggestion, on the due day and once late", async () => {
    const bubble = await rhythmNudge("2026-12-11", "2026-12-11");
    await idea("Ask how the offer went", "2026-12-11");
    on("2026-12-11");
    expect(await today()).toMatchObject({ bubbles: [{ id: bubble, suggestion: "Ask how the offer went", details: "The Stripe one." }], total: 1 });
    await idea("Send the hike photos", "2026-12-12");
    on("2026-12-12");
    expect(await today()).toMatchObject({ bubbles: [{ id: bubble, daysLate: 1, suggestion: "Send the hike photos" }], total: 1 });
  });

  // Break: no suggestion on a day Nudge had no idea, or an idea shown for a friend who isn't due.
  it("keeps its own suggestion with no idea, and an idea is a bubble of its own before he's due", async () => {
    const bubble = await rhythmNudge("2026-12-11", "2026-12-11");
    const ask = await idea("Ask how the offer went", "2026-12-10");
    expect(await ids()).toEqual([ask]);
    on("2026-12-11");
    expect((await today()).bubbles).toMatchObject([{ id: bubble, suggestion: "Send that playlist" }]);
  });

  // "... with Try another idea (the reroll) and your own words." Break: Nudge's idea over the words you typed.
  it("keeps the words you typed over Nudge's idea", async () => {
    const bubble = await rhythmNudge("2026-12-11", "2026-12-11");
    await idea("Ask how the offer went", "2026-12-11");
    on("2026-12-11");
    await call(a, "PATCH", `/v1/bubbles/${bubble}`, { text: "Borrow his drill", actionId: randomUUID() });
    expect((await today()).bubbles).toMatchObject([{ id: bubble, suggestion: "Borrow his drill" }]);
  });

  // "Popping the bubble with anything counts." Break: the idea left on Today as a bubble of its own once you've called
  // him, or lost when you undo the call.
  it("takes the idea with it when you catch up, and Undo brings back both", async () => {
    const bubble = await rhythmNudge("2026-12-11", "2026-12-11");
    await idea("Ask how the offer went", "2026-12-11");
    on("2026-12-11");
    const open = async () => (await today()).bubbles.filter((b) => b.state === "open");
    const done = await call(a, "POST", `/v1/bubbles/${bubble}/done`, { actionId: randomUUID() });
    expect(await open()).toEqual([]);
    await call(a, "POST", `/v1/bubbles/${bubble}/undo`, { changeId: done.json<{ changeId: string }>().changeId });
    expect(await open()).toMatchObject([{ id: bubble, suggestion: "Ask how the offer went" }]);
  });

  // "Leo's birthday nudge is a bubble of its own beside it." Break: Sam due on his birthday, and only the birthday on Today.
  it("shows beside his birthday nudge", async () => {
    const bubble = await rhythmNudge("2026-12-11", "2026-12-11");
    const birthday = await nudgeOn("birthday", "Text happy birthday", "2026-12-11");
    on("2026-12-11");
    expect((await ids()).sort()).toEqual([bubble, birthday].sort());
  });

  // A missed promise makes him late too ("Being late", 4), and an idea never shows as its own bubble then. Break: the
  // idea beside the promise you still have to answer.
  it("holds the idea back while a missed promise with him is open", async () => {
    const dinner = await promiseOn("2026-12-10");
    await idea("Ask how the offer went", "2026-12-11");
    on("2026-12-11");
    expect((await today()).bubbles).toMatchObject([{ id: dinner, daysLate: 1 }]);
  });

  // Sam isn't due for weeks, so only the missed promise held the idea back. Break: you keep the promise late, and Today
  // asks for Sam again at once.
  it("lets the idea go with that promise once you keep it, and Undo brings back only the promise", async () => {
    const dinner = await promiseOn("2026-12-10");
    await idea("Ask how the offer went", "2026-12-11");
    on("2026-12-11");
    const open = async () => (await today()).bubbles.filter((b) => b.state === "open").map((b) => b.id);
    const done = await call(a, "POST", `/v1/bubbles/${dinner}/done`, { actionId: randomUUID() });
    expect(await open()).toEqual([]);
    await call(a, "POST", `/v1/bubbles/${dinner}/undo`, { changeId: done.json<{ changeId: string }>().changeId });
    expect(await open()).toEqual([dinner]);
    const back = await pool.query("select 1 from bubble_members p join bubbles b on b.id = p.bubble_id where p.friend_id = $1 and p.state = 'open' and b.nudge_type = 'just_in_time'", [sam]);
    expect(back.rowCount).toBe(1);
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
    const birthday = await nudgeOn("birthday", "Text happy birthday", "2026-12-10");
    const dinner = await promiseOn("2026-12-10");
    const { bubbles } = await today();
    const mark = { renewsRhythmFor: [{ friendId: sam, nextDueOn: "2026-12-17" }] };
    expect(bubbles.find((b) => b.id === birthday)).toMatchObject(mark);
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
