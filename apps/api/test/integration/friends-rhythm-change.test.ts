import { randomUUID } from "node:crypto";
import pg from "pg";
import { afterAll, beforeAll, beforeEach, describe, expect, it } from "vitest";
import { testAccounts, type TestAccounts } from "../support/accounts.js";
import { promiseHelpers, type Signed } from "../support/promises.js";

// Changing a friend's rhythm from the rhythm sheet (specs/006-nudges 5a, like a phone plan): more often applies now,
// due on the sooner of the old due day and today + the new rhythm; less often waits for the next catch-up, the rhythm
// now running carrying on; None applies now and ends the open rhythm nudge. A friend reads with the due day, the
// waiting rhythm, and (reading one friend) what each choice would do (7c). Expected answers from the spec's example,
// Mon Dec 14: monthly due Dec 24 → weekly, due Dec 21; weekly due tomorrow → monthly, still due tomorrow.
const pool = new pg.Pool({ connectionString: process.env.DATABASE_URL, max: 2 });
let accounts: TestAccounts;
const { call, signedUp, friend } = promiseHelpers(() => accounts);

// Los Angeles (UTC-8). Monday 14 December 2026, 10 am there.
const la = (local: string) => new Date(new Date(`${local}Z`).getTime() + 8 * 3600_000);
let a: Signed;
let sam: string;

interface Read {
  rhythmDays: number | null;
  rhythmDueOn: string | null;
  nextRhythm: number | null;
  status: string;
}
type Choice = { rhythm: number | null; dueOn: string | null; waitsForCatchUp: boolean };
const read = async (): Promise<Read> => (await call(a, "GET", `/v1/friends/${sam}`)).json<Read>();
// The app sends rhythm: {} for No rhythm.
const choices = async (): Promise<Choice[]> =>
  (await call(a, "GET", `/v1/friends/${sam}/rhythm-choices`)).json<{ choices: Choice[] }>().choices;
const change = (days: number | null) => call(a, "PATCH", `/v1/friends/${sam}`, { rhythm: days === null ? {} : { days } });
// Sam with this rhythm, added on this day (his rhythm counts from there).
const samWith = (rhythmDays: number, addedOn: string) =>
  pool.query("update friends set rhythm_days = $2, created_at = $3 where id = $1", [sam, rhythmDays, la(`${addedOn}T12:00:00`)]);
// Sam's open rhythm nudge, shown from `day`, due `dueOn`.
async function rhythmNudge(day: string, dueOn: string): Promise<string> {
  const made = await pool.query<{ id: string }>(
    `insert into bubbles (kind, nudge_type, text, counts_as, day, due_on, rerolls_left, written_by)
     values ('nudge', 'rhythm', 'Send that playlist', 'text', $1, $2, 3, 'nudge') returning id`,
    [day, dueOn],
  );
  const id = made.rows[0]?.id ?? "";
  await pool.query("insert into bubble_members (bubble_id, user_id, friend_id, nudge_key) values ($1, $2, $3, $4)", [
    id,
    a.id,
    sam,
    `rhythm:${sam}`,
  ]);
  return id;
}
const nudgeRow = async (id: string) =>
  (
    await pool.query<{ state: string; due_on: string; day: string }>(
      "select p.state, b.due_on::text as due_on, b.day::text as day from bubbles b join bubble_members p on p.bubble_id = b.id where b.id = $1",
      [id],
    )
  ).rows[0];

beforeAll(async () => {
  accounts = await testAccounts(pool);
});

beforeEach(async () => {
  accounts.clock.now = la("2026-12-14T10:00:00");
  a = await signedUp("America/Los_Angeles");
  sam = await friend(a, "Sam");
});

afterAll(async () => {
  await accounts.app.close();
  await pool.end();
});

describe("changing the rhythm", () => {
  // Break: the history comparing with the running rhythm only, so a waiting monthly saved twice logs twice and going
  // back to weekly logs nothing.
  it("keeps the rhythm you chose in the history: a waiting one counts", async () => {
    await samWith(7, "2026-12-08");
    await change(30);
    await change(30);
    await change(7);
    const history = await pool.query<{ from_value: string | null; to_value: string | null }>(
      "select from_value, to_value from friend_changes where friend_id = $1 and kind = 'rhythm' order by at",
      [sam],
    );
    expect(history.rows).toEqual([
      { from_value: "7", to_value: "30" },
      { from_value: "30", to_value: "7" },
    ]);
  });

  // Break: more often counted from the last catch-up (due Dec 1), or the old due day kept (Dec 24).
  it("more often applies now: monthly due Dec 24 → weekly is due Mon Dec 21", async () => {
    await samWith(30, "2026-11-24");
    expect(await read()).toMatchObject({ rhythmDays: 30, rhythmDueOn: "2026-12-24", nextRhythm: null });
    expect((await change(7)).json()).toMatchObject({ rhythmDays: 7, rhythmDueOn: "2026-12-21", nextRhythm: null });
    expect(await read()).toMatchObject({ rhythmDueOn: "2026-12-21", status: "Rhythm due Dec 21" });
  });

  // Break: less often applied at once (due Jan 7), or never applied after the catch-up.
  it("less often waits: weekly due tomorrow → monthly is still due tomorrow, monthly from the next catch-up", async () => {
    await samWith(7, "2026-12-08");
    const changed = (await change(30)).json<Read>();
    expect(changed).toMatchObject({ rhythmDays: 7, rhythmDueOn: "2026-12-15", nextRhythm: 30, status: "Rhythm due Tue" });
    await call(a, "POST", `/v1/friends/${sam}/caught-up`, { id: randomUUID(), countsAs: "call" });
    expect(await read()).toMatchObject({ rhythmDays: 30, rhythmDueOn: "2027-01-13", nextRhythm: null });
  });

  // Break: a change that helps with what's already due (daily from today would be due tomorrow).
  it("never helps with what's due: overdue since Fri Dec 11, daily stays 3 days overdue", async () => {
    await samWith(7, "2026-12-04");
    expect((await change(1)).json()).toMatchObject({ rhythmDueOn: "2026-12-11", status: "Rhythm 3 days overdue" });
  });

  // Break: None leaving the rhythm nudge on Today, or a sooner due day not reaching it.
  it("None ends the open rhythm nudge; more often re-dates it and leaves it on Today", async () => {
    await samWith(30, "2026-11-17");
    const nudge = await rhythmNudge("2026-12-10", "2026-12-17");
    await change(2);
    expect(await nudgeRow(nudge)).toEqual({ state: "open", due_on: "2026-12-16", day: "2026-12-10" });
    await change(null);
    expect(await nudgeRow(nudge)).toMatchObject({ state: "not_needed" });
    expect(await read()).toMatchObject({ rhythmDays: null, rhythmDueOn: null, nextRhythm: null });
  });
});

describe("what each choice would do", () => {
  // Break: a choice missing, or wrong for a waiting choice, the rhythm running, or None.
  it("weekly due tomorrow: every choice as Save would make it", async () => {
    await samWith(7, "2026-12-08");
    const all = await choices();
    expect(all).toHaveLength(366);
    const of = (rhythm: number | null) => all.find((c) => c.rhythm === rhythm);
    expect(of(30)).toEqual({ rhythm: 30, dueOn: "2026-12-15", waitsForCatchUp: true });
    expect(of(7)).toEqual({ rhythm: 7, dueOn: "2026-12-15", waitsForCatchUp: false });
    expect(of(1)).toEqual({ rhythm: 1, dueOn: "2026-12-15", waitsForCatchUp: false });
    expect(of(null)).toEqual({ rhythm: null, dueOn: null, waitsForCatchUp: false });
  });

  // Break: another account reading Sam's choices.
  it("is 404 for another account", async () => {
    const b = await signedUp("America/Los_Angeles");
    expect((await call(b, "GET", `/v1/friends/${sam}/rhythm-choices`)).statusCode).toBe(404);
  });

  // Break: a more-often choice not using today + the rhythm when that's sooner.
  it("a sooner choice is due today + its rhythm: monthly due Dec 24 → every 3 days is due Thu Dec 17", async () => {
    await samWith(30, "2026-11-24");
    expect((await choices()).find((c) => c.rhythm === 3)).toEqual({ rhythm: 3, dueOn: "2026-12-17", waitsForCatchUp: false });
  });
});
