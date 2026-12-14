import { randomUUID } from "node:crypto";
import type { LightMyRequestResponse } from "fastify";
import pg from "pg";
import { afterAll, beforeAll, beforeEach, describe, expect, it } from "vitest";
import { testAccounts, type TestAccounts } from "../support/accounts.js";
import { promiseHelpers, type Signed } from "../support/promises.js";

// The star limits in the done and "We caught up" answers (specs/008-stars-streak "The rules" and "The API"; spec F7).
// Expected values are the spec's: a Text 10, a Call 40, a Meet up 80; once per friend a day (the biggest counts, a
// bigger thing pays the difference); 30 a day from promises to yourself; 800 a week, Monday to Sunday.
const pool = new pg.Pool({ connectionString: process.env.DATABASE_URL, max: 2 });
let accounts: TestAccounts;
const { call, signedUp, friend, make } = promiseHelpers(() => accounts);
const idOf = (res: LightMyRequestResponse) => res.json<{ id: string }>().id;
const keep = (who: Signed, id: string, actionId: string = randomUUID()) => call(who, "POST", `/v1/bubbles/${id}/done`, { actionId });
const caughtUp = (who: Signed, friendId: string, body: object) =>
  call(who, "POST", `/v1/friends/${friendId}/caught-up`, { id: randomUUID(), ...body });
const starsOf = (res: LightMyRequestResponse) => res.json<{ stars: object }>().stars;
// Something for `friends` today, made on its day (no Kept your word).
const today = (who: Signed, countsAs: string, friendIds: string[], text = "Hi") =>
  make(who, { text, countsAs, day: "2026-12-10", friendIds }).then(idOf);
// What the week has already paid, as if earned on Monday for a friend since wiped.
const earlierThisWeek = (who: Signed, amount: number) =>
  pool.query(
    `insert into star_events (user_id, friend_id, reason, worth, amount, kind, source, day)
     values ($1, gen_random_uuid(), 'kind', $2, $2, 'meet_up', 'bubble', '2026-12-07')`,
    [who.id, amount],
  );

// Thursday 10 December 2026, 10 am in Paris; the week started on Monday the 7th.
let a: Signed;
let sam: string;
let priya: string;

beforeAll(async () => {
  accounts = await testAccounts(pool);
});

beforeEach(async () => {
  accounts.clock.now = new Date("2026-12-10T09:00:00Z");
  a = await signedUp("Europe/Paris");
  [sam, priya] = [await friend(a, "Sam"), await friend(a, "Priya")];
});

afterAll(async () => {
  await accounts.app.close();
  await pool.end();
});

describe("once per friend a day", () => {
  // "Text Sam and his meet-up drops from ★80 to ★70, and its pill says 'Met up with Sam ★ +70'." Break: the meet-up
  // paid in full, or the text's 10 counted toward Priya.
  it("pays a bigger thing for Sam the difference, and Priya hers in full", async () => {
    await keep(a, await today(a, "text", [sam]));
    const meetUp = await keep(a, await today(a, "meet_up", [sam, priya]));
    expect(starsOf(meetUp)).toEqual({ kind: 70 + 80, keptYourWord: 0, noneBecause: null, weekFull: false });
    expect(meetUp.json()).toMatchObject({ starTotal: 160 });
  });

  // "Noah's stars already earned today." Break: a smaller thing paid, the pill given no reason, or a resend saying
  // something else.
  it("pays nothing for a smaller thing, and says why, a resend too", async () => {
    await keep(a, await today(a, "meet_up", [sam]));
    const text = await today(a, "text", [sam]);
    const actionId = randomUUID();
    const kept = await keep(a, text, actionId);
    expect(starsOf(kept)).toEqual({ kind: 0, keptYourWord: 0, noneBecause: "friend_today", weekFull: false });
    expect(starsOf(await keep(a, text, actionId))).toEqual(starsOf(kept));
  });

  // "We caught up" "counts on the day it happened: ... stars within that day's per-friend limit". Break: a catch-up
  // judged against today instead of its own day.
  it("judges a catch-up by the day it happened", async () => {
    await caughtUp(a, sam, { countsAs: "call", day: "2026-12-08" });
    expect(starsOf(await caughtUp(a, sam, { countsAs: "text", day: "2026-12-08" }))).toMatchObject({ kind: 0, noneBecause: "friend_today" });
    expect(starsOf(await caughtUp(a, sam, { countsAs: "text", day: "2026-12-09" }))).toMatchObject({ kind: 10, noneBecause: null });
  });
});

describe("30 a day from promises to yourself", () => {
  // Break: the limit missing, or the same words paid twice.
  it("pays 30 at most, the same words once", async () => {
    const yours = (text: string) => today(a, "play", [], text);
    const kept = [];
    for (const text of ["Run", "run", "Read", "Swim", "Walk"]) kept.push(starsOf(await keep(a, await yours(text))));
    expect(kept).toEqual([
      { kind: 10, keptYourWord: 0, noneBecause: null, weekFull: false },
      { kind: 0, keptYourWord: 0, noneBecause: "yourself_today", weekFull: false },
      { kind: 10, keptYourWord: 0, noneBecause: null, weekFull: false },
      { kind: 10, keptYourWord: 0, noneBecause: null, weekFull: false },
      { kind: 0, keptYourWord: 0, noneBecause: "yourself_today", weekFull: false },
    ]);
  });
});

describe("800 a week", () => {
  // "Met up with Sam ★ +30 · week's stars full", then "Full week of stars". Break: the week's limit missing, weekFull
  // missing on the one that reaches it, or set again after.
  it("pays what's left on the one that reaches 800, then nothing, and starts again on Monday", async () => {
    await earlierThisWeek(a, 770);
    expect(starsOf(await keep(a, await today(a, "meet_up", [sam])))).toEqual({ kind: 30, keptYourWord: 0, noneBecause: null, weekFull: true });
    expect(starsOf(await keep(a, await today(a, "call", [priya])))).toEqual({ kind: 0, keptYourWord: 0, noneBecause: "week_full", weekFull: false });
    // Monday the 14th, 3 AM in Paris: a new week.
    accounts.clock.now = new Date("2026-12-14T02:00:00Z");
    const monday = await make(a, { text: "Call", countsAs: "call", day: "2026-12-14", friendIds: [priya] }).then(idOf);
    expect(starsOf(await keep(a, monday))).toMatchObject({ kind: 40, noneBecause: null });
  });
});

describe("done order", () => {
  // Undo works the week out again in done order. Break: rows stamped with the clock alone, so one keep's rows (one per
  // friend) share a millisecond and sort by random id, or a clock stepped back puts a keep before an earlier one.
  it("puts each friend's part of a keep after everything before it", async () => {
    await earlierThisWeek(a, 10);
    await pool.query("update star_events set created_at = now() + interval '1 hour' where user_id = $1", [a.id]);
    const lunch = await today(a, "meet_up", [sam, priya]);
    await keep(a, lunch);
    const order = await pool.query(
      `select count(distinct created_at)::int as places,
              bool_and(created_at > (select created_at from star_events where user_id = $1 and bubble_id is null)) as after
       from star_events where bubble_id = $2`,
      [a.id, lunch],
    );
    expect(order.rows[0]).toEqual({ places: 2, after: true });
  });
});

describe("a wiped bubble", () => {
  // Break: Delete now splitting Sam's kept part in two, so his day reads 80, not 120, and Dinner pays 40 again.
  it("still counts what it paid for Sam that day", async () => {
    const lunch = idOf(await make(a, { text: "Lunch", day: "2026-12-12", friendIds: [sam, priya] }));
    await call(a, "POST", `/v1/bubbles/${lunch}/done`, { actionId: randomUUID(), friendIds: [sam] });
    await call(a, "DELETE", `/v1/bubbles/${lunch}`);
    await call(a, "DELETE", `/v1/recently-deleted/bubbles/${lunch}`);
    const dinner = idOf(await make(a, { text: "Dinner", day: "2026-12-12", friendIds: [sam] }));
    expect(starsOf(await keep(a, dinner))).toEqual({ kind: 0, keptYourWord: 0, noneBecause: "friend_today", weekFull: false });
  });
});

describe("Undo", () => {
  const undo = (id: string, res: LightMyRequestResponse) =>
    call(a, "POST", `/v1/bubbles/${id}/undo`, { changeId: res.json<{ changeId: string }>().changeId });
  // What a bubble's row for a friend has now, in the ledger and in stars_earned (kept equal for a rollback).
  const paidFor = async (bubbleId: string, friendId: string) => {
    const row = await pool.query<{ ledger: number; earned: number }>(
      `select (select sum(amount)::int from star_events where bubble_id = $1 and friend_id = $2) as ledger,
              (select stars_earned from bubble_members where bubble_id = $1 and friend_id = $2) as earned`,
      [bubbleId, friendId],
    );
    return row.rows[0];
  };

  // "Undo the text and the meet-up's row goes back to 80." Break: Undo working out only the undone row, so the
  // meet-up keeps paying 70 for a day with nothing else for Sam.
  it("gives the meet-up its 80 back when the text before it is undone", async () => {
    const text = await today(a, "text", [sam]);
    const kept = await keep(a, text);
    const meetUp = await today(a, "meet_up", [sam]);
    await keep(a, meetUp);
    expect(await paidFor(meetUp, sam)).toEqual({ ledger: 70, earned: 70 });
    await undo(text, kept);
    expect(await paidFor(meetUp, sam)).toEqual({ ledger: 80, earned: 80 });
  });

  // "At 790 for the week, undo Sam's text and Priya's call that paid 0 pays its 10." Break: Undo working out only
  // Sam's day, not the week's later rows.
  it("pays a call the week's limit stopped, once the text before it is undone", async () => {
    await earlierThisWeek(a, 790);
    const text = await today(a, "text", [sam]);
    const kept = await keep(a, text);
    const priyaCall = await today(a, "call", [priya]);
    expect(starsOf(await keep(a, priyaCall))).toMatchObject({ kind: 0, noneBecause: "week_full" });
    await undo(text, kept);
    expect(await paidFor(priyaCall, priya)).toEqual({ ledger: 10, earned: 10 });
  });

  // A wiped bubble's part can't be paid again, so the 10 Undo frees go to the next one. Break: the wiped call worked
  // out again in Undo's sums and taking the 10, so Leo's call stays at 0 and the week at 790.
  it("passes over a wiped call and pays the next one", async () => {
    const leo = await friend(a, "Leo");
    await earlierThisWeek(a, 790);
    const text = await today(a, "text", [sam]);
    const kept = await keep(a, text);
    const priyaCall = await today(a, "call", [priya]);
    await keep(a, priyaCall);
    const leoCall = await today(a, "call", [leo]);
    await keep(a, leoCall);
    // What a wipe does to the ledger (Delete now, a friend deleted for good): the rows stay, without their bubble.
    await pool.query("update star_events set bubble_id = null where bubble_id = $1", [priyaCall]);
    await undo(text, kept);
    expect(await paidFor(leoCall, leo)).toEqual({ ledger: 10, earned: 10 });
  });

  // A friend deleted for good whose group bubble lives on: their part has no stars_earned left. Break: Undo paying
  // Priya's part the 10 it frees, in the ledger only, so a rollback (stars_earned) shows 790 and the ledger 800.
  it("passes over a deleted friend's part of a group call", async () => {
    const leo = await friend(a, "Leo");
    await earlierThisWeek(a, 790);
    // Earned for a friend since wiped: in the rollback's total too.
    await pool.query("update users set stars_from_wiped = 790 where id = $1", [a.id]);
    const text = await today(a, "text", [sam]);
    const kept = await keep(a, text);
    await keep(a, await today(a, "call", [priya, leo]));
    await call(a, "DELETE", `/v1/friends/${priya}`);
    await call(a, "DELETE", `/v1/recently-deleted/friends/${priya}`);
    await undo(text, kept);
    const totals = await pool.query(
      `select (select sum(amount)::int from star_events where user_id = $1) as ledger,
              (select stars_from_wiped + (select coalesce(sum(stars_earned), 0)::int from bubble_members where user_id = $1)
               from users where id = $1) as earned`,
      [a.id],
    );
    expect(totals.rows[0]).toEqual({ ledger: 800, earned: 800 });
  });
});
