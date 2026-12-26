import { randomUUID } from "node:crypto";
import pg from "pg";
import { afterAll, beforeAll, beforeEach, describe, expect, it } from "vitest";
import { testAccounts, type TestAccounts } from "../support/accounts.js";
import { dueBubble } from "../support/due-friend.js";
import { promiseHelpers, type Signed } from "../support/promises.js";

// GET /v1/friends/:id/history (specs/003-friends "Friend history"). Expected from the spec's words and its star table
// (specs/008-stars-streak): text 10, call 20, meet up 40, Kept your word 10 more. Leo's first catch-up is a call on Tue,
// Dec 1, and he's due Wed, Dec 30.
const pool = new pg.Pool({ connectionString: process.env.DATABASE_URL, max: 2 });
let accounts: TestAccounts;
const { call, friend, signedUp, make } = promiseHelpers(() => accounts);
let me: Signed;
let leo: string;

interface Item {
  id: string;
  kind: string;
  day: string;
  title?: string;
  countsAs?: string;
  stars?: number;
}
interface Page {
  items: Item[];
  next: string | null;
}

const at = (day: string, time = "11:00") => {
  accounts.clock.now = new Date(`${day}T${time}:00Z`);
};
const history = async (id = leo) => (await call(me, "GET", `/v1/friends/${id}/history`)).json<Page>();
// "did 2026-12-16 call 20", without Leo's first call.
const said = async (id = leo) =>
  (await history(id)).items
    .map((i) => [i.kind, i.day, i.title ?? i.countsAs, i.stars].filter((x) => x !== undefined).join(" "))
    .filter((line) => line !== "did 2026-12-01 call");
const log = async (countsAs: string, day: string, id = leo) =>
  (await call(me, "POST", `/v1/friends/${id}/caught-up`, { id: randomUUID(), countsAs, day })).json<{ bubble: { id: string }; changeId: string }>();
const promise = async (day: string, text: string, countsAs = "meet_up", friendIds = [leo]) =>
  (await make(me, { friendIds, day, text, countsAs })).json<{ id: string }>().id;
const answer = async (id: string, how: string, body: object = {}) => {
  const res = await call(me, "POST", `/v1/bubbles/${id}/${how}`, { actionId: randomUUID(), ...body });
  expect(res.statusCode).toBe(200);
  return res.json<{ changeId: string }>();
};

beforeAll(async () => {
  accounts = await testAccounts(pool);
});

beforeEach(async () => {
  at("2026-12-01");
  me = await signedUp("Europe/Paris");
  leo = await friend(me, "Leo");
  await dueBubble(pool, me.id, leo, "2026-12-01", "2026-12-30");
});

afterAll(async () => {
  accounts.clock.now = null;
  await accounts.app.close();
  await pool.end();
});

describe("what you did", () => {
  // Break: the text missing once the bigger thing took its stars, or shown with a 0.
  it("shows both things done in one day, 40 stars in all", async () => {
    at("2026-12-08");
    await log("meet_up", "2026-12-08");
    at("2026-12-08", "12:00");
    await log("text", "2026-12-08");
    expect(await said()).toEqual(["did 2026-12-08 text", "did 2026-12-08 meet_up 40"]);
  });

  // Break: "Kept your word" and its bonus on two rows, or without the 10.
  it("shows a kept promise with its stars and the bonus in one number", async () => {
    at("2026-12-10");
    const lunch = await promise("2026-12-12", "Lunch");
    at("2026-12-12");
    await answer(lunch, "done");
    expect((await history()).items[0]).toEqual({ id: lunch, kind: "kept", day: "2026-12-12", title: "lunch", countsAs: "meet_up", stars: 50 });
  });

  // Break: one friend's stars on the other's page, or the thing on only one of them.
  it("shows a thing done with two friends on each page, with that friend's own stars", async () => {
    const mia = await friend(me, "Mia");
    at("2026-12-10");
    await log("meet_up", "2026-12-10", mia);
    const movie = await promise("2026-12-10", "Movie", "meet_up", [leo, mia]);
    at("2026-12-10", "12:00");
    await answer(movie, "done");
    expect(await said()).toEqual(["kept 2026-12-10 movie 40"]);
    expect(await said(mia)).toEqual(["kept 2026-12-10 movie", "did 2026-12-10 meet_up 40"]);
  });

  // Break: an undone call still on the list.
  it("drops what was undone", async () => {
    at("2026-12-16");
    const made = await log("call", "2026-12-16");
    expect(await said()).toEqual(["did 2026-12-16 call 20"]);
    expect((await call(me, "POST", `/v1/bubbles/${made.bubble.id}/undo`, { changeId: made.changeId })).statusCode).toBe(200);
    expect(await said()).toEqual([]);
  });

  // Break: an earlier day logged later put on the day it was logged, above what came after it.
  it("puts an earlier day logged later on its own day", async () => {
    at("2026-12-16");
    await log("call", "2026-12-16");
    await log("text", "2026-12-13");
    expect(await said()).toEqual(["did 2026-12-16 call 20", "did 2026-12-13 text 10"]);
  });

  // Break: days cut at midnight. In Paris 2 AM on Thursday is still Wednesday, so Leo isn't late yet.
  it("follows your day, which ends at 3 AM", async () => {
    at("2026-12-31", "01:00");
    expect(await said()).toEqual([]);
    at("2026-12-31", "02:30");
    expect(await said()).toEqual(["late 2026-12-30"]);
  });
});

describe("late, missed and called off", () => {
  // Break: the late row gone once you caught up, or the catch-up missing.
  it("keeps a late catch-up on the list after you caught up", async () => {
    at("2026-12-31");
    expect(await said()).toEqual(["late 2026-12-30"]);
    await log("call", "2026-12-31");
    expect(await said()).toEqual(["did 2026-12-31 call 20", "late 2026-12-30"]);
    // Told late: a text on Wednesday, so nothing was missed.
    await log("text", "2026-12-30");
    expect(await said()).toEqual(["did 2026-12-31 call 20", "did 2026-12-30 text 10"]);
  });

  // Break: Wednesday gone from the list because lunch was promised for it too.
  it("keeps the due day when the promise made for it was kept late", async () => {
    at("2026-12-28");
    const lunch = await promise("2026-12-30", "Lunch");
    at("2027-01-01");
    await answer(lunch, "done");
    expect(await said()).toEqual(["kept_late 2027-01-01 lunch 40", "late 2026-12-30"]);
  });

  // Break: a let-go promise missing, or still "let go" after Undo.
  it("shows a promise you let go, until Undo", async () => {
    at("2026-12-02");
    const promised = await promise("2026-12-03", "Call", "call");
    at("2026-12-04");
    expect(await said()).toEqual(["missed 2026-12-03 call Leo"]);
    const { changeId } = await answer(promised, "let-go");
    expect(await said()).toEqual(["let_go 2026-12-03 call Leo"]);
    await call(me, "POST", `/v1/bubbles/${promised}/undo`, { changeId });
    expect(await said()).toEqual(["missed 2026-12-03 call Leo"]);
  });

  // Break: a promise called off or cancelled shown as broken, or a deleted one shown at all.
  it("shows what Leo cancelled and what you called off, and nothing deleted", async () => {
    at("2026-12-02");
    const dinner = await promise("2026-12-05", "Dinner");
    const walk = await promise("2026-12-06", "Walk");
    const typo = await promise("2026-12-07", "Lunhc");
    await answer(walk, "call-off");
    expect((await call(me, "DELETE", `/v1/bubbles/${typo}`)).statusCode).toBeLessThan(300);
    at("2026-12-05");
    expect((await call(me, "POST", `/v1/bubbles/${dinner}/friend-cancelled`, { friendId: leo })).statusCode).toBe(200);
    expect(await said()).toEqual(["called_off 2026-12-06 walk", "they_cancelled 2026-12-05 dinner"]);
  });
});

describe("asking for it", () => {
  // Break: another person's friend's history readable, or 403 telling you the friend exists.
  it("answers 404 for someone else's friend and for one in Recently deleted", async () => {
    const other = await signedUp("Europe/Paris");
    const res = await call(other, "GET", `/v1/friends/${leo}/history`);
    expect([res.statusCode, res.json()]).toEqual([404, { error: "not_found" }]);
    await call(me, "DELETE", `/v1/friends/${leo}`);
    expect((await call(me, "GET", `/v1/friends/${leo}/history`)).statusCode).toBe(404);
  });

  // Break: older things repeated, skipped or never reachable.
  it("gives 30 at a time, newest first", async () => {
    await pool.query(
      `with made as (insert into bubbles (kind, text, counts_as, day) select 'caught_up', 'Texted', 'text', date '2026-11-30' - i from generate_series(0, 33) i returning id, day)
       insert into bubble_members (bubble_id, user_id, friend_id, state, done_on) select id, $1, $2, 'done', day from made`,
      [me.id, leo],
    );
    const first = await history();
    const second = (await call(me, "GET", `/v1/friends/${leo}/history?after=${first.next ?? ""}`)).json<Page>();
    const days = [...first.items, ...second.items].map((i) => i.day);
    expect([first.items.length, second.items.length, second.next]).toEqual([30, 5, null]);
    expect(new Set(days).size).toBe(35);
    expect(days).toEqual([...days].sort().reverse());
    expect((await call(me, "GET", `/v1/friends/${leo}/history?after=yesterday`)).statusCode).toBe(400);
  });
});
