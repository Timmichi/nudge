import pg from "pg";
import { afterAll, beforeAll, beforeEach, describe, expect, it } from "vitest";
import { testAccounts, type TestAccounts } from "../support/accounts.js";
import { promiseHelpers, type Signed } from "../support/promises.js";

// PATCH /v1/bubbles/:id on a nudge (specs/006-nudges, flow 4 and "The API": `text`, `details`, `countsAs`; 200 the
// bubble, `writtenBy: "you"`). Expected from the spec: the words change and it stays a nudge, now yours; its day is
// Nudge's. The database and the routes are real.
const pool = new pg.Pool({ connectionString: process.env.DATABASE_URL, max: 2 });

let accounts: TestAccounts;
const { call: request, signedUp, friend } = promiseHelpers(() => accounts);

// Los Angeles (UTC-8). Thursday 10 December 2026, 10 am there.
const la = (local: string) => new Date(new Date(`${local}Z`).getTime() + 8 * 3600_000);
let a: Signed;
let sam: string;

// Sam's rhythm nudge from Nudge, shown today, due Saturday, as the nightly job makes it.
async function nudge(state = "open"): Promise<string> {
  const made = await pool.query<{ id: string }>(
    `insert into bubbles (kind, nudge_type, text, details, counts_as, day, due_on, rerolls_left, written_by)
     values ('nudge', 'rhythm', 'Send that playlist', 'The road trip one.', 'text', '2026-12-10', '2026-12-12', 3, 'nudge')
     returning id`,
  );
  const id = made.rows[0]?.id ?? "";
  await pool.query("insert into bubble_members (bubble_id, user_id, friend_id, state) values ($1, $2, $3, $4)", [id, a.id, sam, state]);
  return id;
}
const saved = async (id: string) =>
  (
    await pool.query<{ kind: string; text: string; day: string; written_by: string }>(
      "select kind, text, day::text as day, written_by from bubbles where id = $1",
      [id],
    )
  ).rows[0];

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

describe("PATCH /v1/bubbles/:id on a nudge", () => {
  // Break: a nudge refused (409 not_open, the app's "already answered"), turned into a promise, or left as Nudge's words.
  it("changes its words and kind, and it stays a nudge in your words", async () => {
    const id = await nudge();
    const changed = await request(a, "PATCH", `/v1/bubbles/${id}`, { text: "Call about the trip", countsAs: "call" });
    expect([changed.statusCode, changed.json()]).toMatchObject([
      200,
      { bubble: { id, kind: "nudge", text: "Call about the trip", details: "The road trip one.", countsAs: "call" } },
    ]);
    expect(await saved(id)).toMatchObject({ kind: "nudge", day: "2026-12-10", written_by: "you" });
  });

  // written_by is whose words the title is (spec "Data"). Break: a kind-only edit making Nudge's title "yours", so
  // the done answer asks "Still want to do this?" about words you never wrote; or an empty Save refused.
  it("keeps Nudge's title Nudge's when only the kind changes, and an empty change is a no-op", async () => {
    const id = await nudge();
    expect((await request(a, "PATCH", `/v1/bubbles/${id}`, { countsAs: "call" })).statusCode).toBe(200);
    expect(await saved(id)).toMatchObject({ text: "Send that playlist", written_by: "nudge" });
    expect((await request(a, "PATCH", `/v1/bubbles/${id}`, {})).statusCode).toBe(200);
  });

  // The day is the rhythm's (and Promise is how you pick another). Break: a day, time or friend changed on a nudge.
  it("refuses anything but its words and kind", async () => {
    const id = await nudge();
    const moved = await request(a, "PATCH", `/v1/bubbles/${id}`, { day: "2026-12-11", actionId: "11111111-1111-4111-8111-111111111111" });
    expect([moved.statusCode, moved.json()]).toEqual([400, { error: "bad_request" }]);
    expect(await saved(id)).toMatchObject({ day: "2026-12-10", text: "Send that playlist", written_by: "nudge" });
  });

  // Break: an answered nudge changed after the fact.
  it("answers not_open once it's answered", async () => {
    const id = await nudge("skipped");
    const late = await request(a, "PATCH", `/v1/bubbles/${id}`, { text: "Too late" });
    expect([late.statusCode, late.json()]).toEqual([409, { error: "not_open" }]);
  });
});

describe("POST /v1/bubbles/:id/promise on a rhythm nudge", () => {
  const promise = (id: string, day: string) => request(a, "POST", `/v1/bubbles/${id}/promise`, { day });
  // Sam's 14-day rhythm, last caught up Nov 28: due Saturday the 12th, as the nudge says.
  const dueSaturday = () =>
    pool.query("update friends set created_at = '2026-11-01', last_caught_up_on = '2026-11-28' where id = $1", [sam]);

  // Spec: "Promise from a rhythm nudge: a day up to the due day". Due Saturday 12th. Break: a promise past the due
  // day accepted, so the rhythm runs out while the promise hides its nudge; or the due day itself refused.
  it("takes a day up to the due day, and refuses one after", async () => {
    await dueSaturday();
    const late = await promise(await nudge(), "2026-12-13");
    expect([late.statusCode, late.json()]).toEqual([400, { error: "past_due_day" }]);
    expect((await promise(await nudge(), "2026-12-12")).statusCode).toBe(200);
  });

  // Spec: "overdue, today to 7 days ahead". Today the 15th, due the 12th. Break: an overdue rhythm refusing every
  // day, or taking any day at all.
  it("overdue, takes a day up to 7 days ahead", async () => {
    await dueSaturday();
    accounts.clock.now = la("2026-12-15T10:00:00");
    expect((await promise(await nudge(), "2026-12-22")).statusCode).toBe(200);
    const late = await promise(await nudge(), "2026-12-23");
    expect([late.statusCode, late.json()]).toEqual([400, { error: "past_due_day" }]);
  });

  // The rhythm as it runs now, not the due day the nudge was made with. Sam added today (Dec 10) runs to Dec 24,
  // though the nudge says the 12th, as after a break ends. Break: a valid day refused with an old due day.
  it("goes by the rhythm as it runs now", async () => {
    expect((await promise(await nudge(), "2026-12-20")).statusCode).toBe(200);
  });
});
