import { randomUUID } from "node:crypto";
import pg from "pg";
import { afterAll, beforeAll, beforeEach, describe, expect, it } from "vitest";
import { createNudgeMaker } from "../../src/modules/nudges/night.js";
import { testAccounts, type TestAccounts } from "../support/accounts.js";

// Taking a break from a friend, end to end (specs/003-friends, "Taking a break from a friend"): never overdue while
// it lasts, folded at the bottom of the list, kept in the history, and the rhythm counts again from the day it ends.
// Sunday 6 December 2026, 10 am in Paris, unless a test moves the clock.
const pool = new pg.Pool({ connectionString: process.env.DATABASE_URL, max: 2 });
let accounts: TestAccounts;

beforeAll(async () => {
  accounts = await testAccounts(pool);
});

beforeEach(() => {
  accounts.clock.now = new Date("2026-12-06T09:00:00Z");
});

afterAll(async () => {
  accounts.clock.now = null;
  await accounts.app.close();
  await pool.end();
});

type Friend = { id: string; onBreak: { since: string; until: string | null } | null; status: string };

// Weekly with Sam, last caught up in October: badly overdue before any break.
async function signedUpWithSam(): Promise<{ id: string; authorization: string; sam: Friend }> {
  const account = await accounts.account();
  const headers = { authorization: account.authorization };
  await accounts.app.inject({ method: "PUT", url: "/v1/me", headers, payload: { timeZone: "Europe/Paris" } });
  const res = await accounts.app.inject({
    method: "POST",
    url: "/v1/friends",
    headers,
    payload: { firstName: "Sam", rhythmDays: 7 },
  });
  const sam = res.json<Friend>();
  // Added before that (the clock starts at the later of the two); the database's own clock isn't the test's.
  await pool.query("update friends set last_caught_up_on = '2026-10-01', created_at = '2026-09-01T12:00:00Z' where id = $1", [
    sam.id,
  ]);
  return { id: account.id, authorization: account.authorization, sam };
}
// PUT /break with { until } (left out: "Until I'm ready") takes a break; null here means DELETE /break, ending it.
const takeBreak = (authorization: string, id: string, onBreak: { until: string | null } | null) =>
  onBreak === null
    ? accounts.app.inject({ method: "DELETE", url: `/v1/friends/${id}/break`, headers: { authorization } })
    : accounts.app.inject({
        method: "PUT",
        url: `/v1/friends/${id}/break`,
        headers: { authorization },
        payload: onBreak.until === null ? {} : { until: onBreak.until },
      });
const get = async (authorization: string, id: string) =>
  (await accounts.app.inject({ method: "GET", url: `/v1/friends/${id}`, headers: { authorization } })).json<Friend>();
const history = async (friendId: string) =>
  (
    await pool.query<{ kind: string; to_value: string | null }>(
      "select kind, to_value from friend_changes where friend_id = $1 order by at, created_at",
      [friendId],
    )
  ).rows;

describe("taking a break", () => {
  it("stops the friend being overdue, puts them last on the list, and keeps it in the history", async () => {
    const a = await signedUpWithSam();
    const res = await takeBreak(a.authorization, a.sam.id, { until: "2027-01-05" });
    expect(res.statusCode).toBe(200);
    expect(res.json()).toMatchObject({
      onBreak: { since: "2026-12-06", until: "2027-01-05" },
      status: "Taking a break until Jan 5",
    });
    expect(await history(a.sam.id)).toEqual([{ kind: "break_started", to_value: "2027-01-05" }]);

    const list = await accounts.app.inject({ method: "GET", url: "/v1/friends", headers: { authorization: a.authorization } });
    const groups = list.json<{ groups: { group: string; friends: { id: string }[] }[] }>().groups;
    expect(groups.map((g) => [g.group, g.friends.map((f) => f.id)])).toEqual([
      ["needs_you", []],
      ["this_week", []],
      ["everyone_else", []],
      ["taking_a_break", [a.sam.id]],
    ]);
  });

  // Break: counting from the last catch-up after a break, so Sam is back already 9 weeks overdue.
  it("ends by hand today, and the rhythm counts again from today", async () => {
    const a = await signedUpWithSam();
    await takeBreak(a.authorization, a.sam.id, { until: null });
    expect(await get(a.authorization, a.sam.id)).toMatchObject({ onBreak: { until: null }, status: "Taking a break" });

    const ended = await takeBreak(a.authorization, a.sam.id, null);
    expect(ended.json()).toMatchObject({ onBreak: null, status: "Rhythm due Dec 13" });
    expect(await history(a.sam.id)).toEqual([
      { kind: "break_started", to_value: null },
      { kind: "break_ended", to_value: "2026-12-06" },
    ]);
  });

  it("ends by itself on the day it was until", async () => {
    const a = await signedUpWithSam();
    await takeBreak(a.authorization, a.sam.id, { until: "2026-12-10" });
    // Saturday the 12th: back since Thursday the 10th, so weekly is due Thursday the 17th.
    accounts.clock.now = new Date("2026-12-12T09:00:00Z");
    expect(await get(a.authorization, a.sam.id)).toMatchObject({ onBreak: null, status: "Rhythm due Thu" });
  });

  it("keeps its start when the end changes, and logs the move", async () => {
    const a = await signedUpWithSam();
    await takeBreak(a.authorization, a.sam.id, { until: "2026-12-20" });
    accounts.clock.now = new Date("2026-12-08T09:00:00Z");
    const longer = await takeBreak(a.authorization, a.sam.id, { until: "2027-01-10" });
    expect(longer.json()).toMatchObject({ onBreak: { since: "2026-12-06", until: "2027-01-10" } });
    expect(await history(a.sam.id)).toEqual([
      { kind: "break_started", to_value: "2026-12-20" },
      { kind: "break_moved", to_value: "2027-01-10" },
    ]);
  });

  it.each([
    ["today", "2026-12-06"],
    ["a day gone", "2026-12-01"],
  ])("refuses a break until %s, and changes nothing", async (_case, until) => {
    const a = await signedUpWithSam();
    const res = await takeBreak(a.authorization, a.sam.id, { until });
    expect(res.statusCode).toBe(400);
    expect(res.json()).toEqual({ error: "bad_break" });
    expect(await get(a.authorization, a.sam.id)).toMatchObject({ onBreak: null });
    expect(await history(a.sam.id)).toEqual([]);
  });

  // Break: ending a break on a local date before its start, which the database refuses, so the break can't end.
  it("ends a break started today after the account moves to where it's still yesterday", async () => {
    // 00:30 on Sunday 6 December in Paris: the break starts on the 6th.
    accounts.clock.now = new Date("2026-12-05T23:30:00Z");
    const a = await signedUpWithSam();
    await takeBreak(a.authorization, a.sam.id, { until: null });
    // In New York it's still Saturday the 5th.
    const headers = { authorization: a.authorization };
    await accounts.app.inject({ method: "PUT", url: "/v1/me", headers, payload: { timeZone: "America/New_York" } });
    const ended = await takeBreak(a.authorization, a.sam.id, null);
    expect(ended.statusCode).toBe(200);
    expect(ended.json()).toMatchObject({ onBreak: null });
    expect((await history(a.sam.id)).at(-1)).toEqual({ kind: "break_ended", to_value: "2026-12-05" });
  });

  // Break: moving the end to a day before the stored start, which the database refuses (a 500, break unchanged).
  it("moves the end of a break after the account moves two days back", async () => {
    // Monday 7 December in Kiritimati (UTC+14): the break starts on the 7th.
    accounts.clock.now = new Date("2026-12-06T11:00:00Z");
    const a = await signedUpWithSam();
    await pool.query("update users set time_zone = 'Pacific/Kiritimati' where id = (select user_id from friends where id = $1)", [a.sam.id]);
    await takeBreak(a.authorization, a.sam.id, { until: null });
    // At UTC-12 it's still Saturday the 5th; back on Sunday the 6th.
    await pool.query("update users set time_zone = 'Etc/GMT+12' where id = (select user_id from friends where id = $1)", [a.sam.id]);
    const moved = await takeBreak(a.authorization, a.sam.id, { until: "2026-12-06" });
    expect(moved.statusCode).toBe(200);
    expect(moved.json()).toMatchObject({ onBreak: { since: "2026-12-05", until: "2026-12-06" } });
  });

  it("does nothing when ending a break that isn't on", async () => {
    const a = await signedUpWithSam();
    expect((await takeBreak(a.authorization, a.sam.id, null)).statusCode).toBe(200);
    expect(await history(a.sam.id)).toEqual([]);
  });
});

// "A rhythm nudge left open when the break started" (specs/003-friends): Sam is weekly and last caught up Tue Dec 1, so
// he's due Tue Dec 8 and his nudge shows from Sun Dec 6 (a weekly rhythm shows 2 days early). You reworded it.
describe("a rhythm nudge open when the break started", () => {
  const WORDS = "Ask about the new job";
  let a: Awaited<ReturnType<typeof signedUpWithSam>>;
  let nudge: string;

  const goTo = (day: string) => {
    accounts.clock.now = new Date(`${day}T09:00:00Z`);
  };
  // The nightly job for each day from `first` to `last`, in December, with no app open.
  const nights = async (first: number, last: number) => {
    for (let d = first; d <= last; d++) {
      const day = `2026-12-${String(d).padStart(2, "0")}`;
      await createNudgeMaker(pool, null).prepare({ id: a.id, timeZone: "Europe/Paris", daysAhead: 0 }, day, new Date(`${day}T01:30:00Z`));
    }
  };
  // Every rhythm nudge Sam ever had: one, or a second was made beside it.
  const nudges = async () =>
    (
      await pool.query<{ id: string; day: string; due_on: string; text: string; state: string }>(
        `select b.id, b.day::text as day, b.due_on::text as due_on, b.text, p.state from bubbles b
         join bubble_members p on p.bubble_id = b.id where p.friend_id = $1 and b.nudge_type = 'rhythm' order by b.created_at`,
        [a.sam.id],
      )
    ).rows;
  const send = async (method: "GET" | "POST" | "PATCH" | "DELETE", url: string, payload?: object) => {
    const res = await accounts.app.inject({ method, url, headers: { authorization: a.authorization }, ...(payload && { payload }) });
    expect(res.statusCode, res.body).toBeLessThan(300);
    return res;
  };
  const back = (day: string, due_on: string) => [{ id: nudge, day, due_on, text: WORDS, state: "open" }];
  // The bubbles on each day of Today's strip, today first.
  const strip = async () =>
    (await accounts.app.inject({ method: "GET", url: "/v1/today", headers: { authorization: a.authorization } }))
      .json<{ days: { bubbles: { id: string }[] }[] }>()
      .days.map((d) => d.bubbles.map((b) => b.id));
  const onToday = async (day: string) => {
    goTo(day);
    return (await strip())[0];
  };

  beforeEach(async () => {
    a = await signedUpWithSam();
    await pool.query("update friends set last_caught_up_on = '2026-12-01' where id = $1", [a.sam.id]);
    // Joined that Sunday, so the check-in starts there (the account row is made at the real time).
    await pool.query("update users set created_at = '2026-12-06T08:00:00Z' where id = $1", [a.id]);
    await nights(6, 6);
    nudge = (await nudges())[0]?.id ?? "";
    // Made before Sunday started, so Sunday waits for its answer.
    await pool.query("update bubbles set text = $2, written_by = 'you', created_at = '2026-12-06T01:30:00Z' where id = $1", [nudge, WORDS]);
    expect(await onToday("2026-12-06")).toEqual([nudge]);
  });

  // Break: the open nudge keeping its old day, so it's on no board after the break and the job never makes another.
  it.each([{ until: "2026-12-20" }, { until: null }])("comes back when you end a break until $until by hand", async (onBreak) => {
    await takeBreak(a.authorization, a.sam.id, onBreak);
    // Past its old due day, Tue Dec 8. Back on Wed Dec 9: due Wed Dec 16, on Today from Mon Dec 14.
    await nights(7, 9);
    expect(await onToday("2026-12-09")).toEqual([]);
    await takeBreak(a.authorization, a.sam.id, null);
    expect(await nudges()).toEqual(back("2026-12-14", "2026-12-16"));
    expect(await onToday("2026-12-09")).toEqual([]);
    await nights(10, 14);
    expect(await onToday("2026-12-13")).toEqual([]);
    expect(await onToday("2026-12-14")).toEqual([nudge]);
    expect(await nudges()).toEqual(back("2026-12-14", "2026-12-16"));
  });

  // Break: the old due day kept when the break ends before it.
  it("counts from the day the break ends, also before the nudge was due", async () => {
    await takeBreak(a.authorization, a.sam.id, { until: null });
    goTo("2026-12-07");
    await takeBreak(a.authorization, a.sam.id, null);
    expect(await nudges()).toEqual(back("2026-12-12", "2026-12-14"));
  });

  // Break: only a break ended by hand giving the nudge its new dates.
  it("comes back after a break that runs to its day, with the app never opened", async () => {
    await takeBreak(a.authorization, a.sam.id, { until: "2026-12-09" });
    await nights(7, 14);
    expect(await nudges()).toEqual(back("2026-12-14", "2026-12-16"));
    expect(await onToday("2026-12-09")).toEqual([]);
    expect(await onToday("2026-12-14")).toEqual([nudge]);
  });

  // Break: an overdue nudge back on Today, days overdue, the moment the break ends.
  it("isn't overdue after the break when it was before", async () => {
    await pool.query("update bubbles set day = '2026-12-09' where id = $1", [nudge]);
    expect(await onToday("2026-12-10")).toEqual([nudge]);
    await takeBreak(a.authorization, a.sam.id, { until: "2026-12-14" });
    await nights(11, 14);
    expect(await onToday("2026-12-14")).toEqual([]);
    expect(await nudges()).toEqual(back("2026-12-19", "2026-12-21"));
  });

  // Sunday's nudge waits in Sunday's check-in when the break starts on Monday, until that closes Monday evening.
  // Break: it going to Today with its old due day, during the break or after it.
  it.each(["2026-12-08", "2026-12-14"])("comes back after waiting in the check-in, when you next open Nudge on %s", async (opened) => {
    goTo("2026-12-07");
    await takeBreak(a.authorization, a.sam.id, { until: "2026-12-14" });
    await nights(7, Number(opened.slice(-2)));
    expect(await onToday(opened)).toEqual([]);
    await nights(Number(opened.slice(-2)) + 1, 14);
    expect(await onToday("2026-12-14")).toEqual([]);
    expect(await nudges()).toEqual(back("2026-12-19", "2026-12-21"));
  });

  // Break: a break begun and ended on Monday taking Sunday's question away before you could say Yes.
  it("is still asked about in the check-in for a day before the break", async () => {
    goTo("2026-12-07");
    await takeBreak(a.authorization, a.sam.id, { until: null });
    await takeBreak(a.authorization, a.sam.id, null);
    const headers = { authorization: a.authorization };
    const waiting = await accounts.app.inject({ method: "GET", url: "/v1/check-in", headers });
    expect(waiting.json()).toMatchObject({ days: [{ day: "2026-12-06", rows: [{ bubbleId: nudge }] }] });
  });

  // Sunday's nudge waits in the check-in on Monday, when a break starts and ends. Break: "Move to today" keeping the old
  // due day, so Sam is overdue on Tuesday and the job takes the nudge off Today again; or the answer no longer changeable.
  it.each(["a tap", "Submit"])("moved to today in the check-in, it's on Today with the new due day (%s)", async (how) => {
    goTo("2026-12-07");
    await takeBreak(a.authorization, a.sam.id, { until: null });
    await takeBreak(a.authorization, a.sam.id, null);
    const row = { bubbleId: nudge, friendId: a.sam.id };
    const tap = (answer: string) => send("POST", "/v1/check-in/answers", { day: "2026-12-06", ...row, answer, actionId: randomUUID() });
    if (how === "a tap") await tap("move_to_today");
    else await send("POST", "/v1/check-in", { actionId: randomUUID(), answers: [{ ...row, answer: "move_to_today" }] });
    expect(await nudges()).toEqual(back("2026-12-07", "2026-12-14"));
    expect(await onToday("2026-12-07")).toEqual([nudge]);
    await nights(7, 7);
    expect(await nudges()).toEqual(back("2026-12-07", "2026-12-14"));
    if (how === "Submit") return;
    await tap("yes");
    expect(await nudges()).toMatchObject([{ day: "2026-12-06", state: "done" }]);
  });

  // Every 30 days, weekly from Mon Dec 7: due Dec 14, on Today from Dec 12. Break: Monday's check-in closing with
  // Sunday's nudge unanswered and putting it on Today on Tuesday, four days early.
  it("waits for the new window when you choose a shorter rhythm while it's in the check-in", async () => {
    await pool.query("update friends set rhythm_days = 30 where id = $1", [a.sam.id]);
    goTo("2026-12-07");
    await takeBreak(a.authorization, a.sam.id, { until: null });
    await takeBreak(a.authorization, a.sam.id, null);
    await send("PATCH", `/v1/friends/${a.sam.id}`, { rhythm: { days: 7 } });
    await send("GET", "/v1/check-in");
    expect(await onToday("2026-12-08")).toEqual([]);
    expect(await nudges()).toEqual(back("2026-12-12", "2026-12-14"));
  });

  // Restored on Tue Dec 15, inside the new window. Break: Sam overdue on Today until the next night; or a nudge that
  // came back at 10 am keeping Tuesday from clearing.
  it("comes back when the break ran out while they were in Recently deleted", async () => {
    await takeBreak(a.authorization, a.sam.id, { until: "2026-12-09" });
    goTo("2026-12-08");
    await send("DELETE", `/v1/friends/${a.sam.id}`);
    await pool.query("update bubbles set created_at = '2026-12-06T01:30:00Z' where id = $1", [nudge]);
    goTo("2026-12-15");
    await send("POST", `/v1/friends/${a.sam.id}/restore`);
    expect(await nudges()).toEqual(back("2026-12-15", "2026-12-16"));
    goTo("2026-12-16");
    expect((await send("GET", "/v1/check-in")).json()).toMatchObject({ days: [{ day: "2026-12-15", rows: [{ bubbleId: nudge, required: false }] }] });
  });

  // Break: a nudge once sent to tomorrow with Not today showing on its new day's board a week early.
  it("isn't on a later day's board when Not today was tapped before the break", async () => {
    const headers = { authorization: a.authorization };
    const payload = { actionId: randomUUID() };
    const sent = await accounts.app.inject({ method: "POST", url: `/v1/bubbles/${nudge}/not-today`, headers, payload });
    expect(sent.statusCode).toBe(200);
    await takeBreak(a.authorization, a.sam.id, { until: null });
    goTo("2026-12-09");
    await takeBreak(a.authorization, a.sam.id, null);
    expect((await strip()).flat()).toEqual([]);
  });
});
