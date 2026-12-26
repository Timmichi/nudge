import pg from "pg";
import { afterAll, beforeAll, beforeEach, describe, expect, it } from "vitest";
import { testAccounts, type TestAccounts } from "../support/accounts.js";
import { dueBubble } from "../support/due-friend.js";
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

// Sam's rhythm nudge from Nudge, due today, as the nightly job makes it.
async function nudge(state = "open"): Promise<string> {
  const made = await pool.query<{ id: string }>(
    `insert into bubbles (kind, nudge_type, text, details, counts_as, day, due_on, rerolls_left, written_by)
     values ('nudge', 'rhythm', 'Send that playlist', 'The road trip one.', 'text', '2026-12-10', '2026-12-10', 3, 'nudge')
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
  interface Shown {
    id: string;
    kind: string;
    nudgeType: string | null;
  }
  const today = async () =>
    (await request(a, "GET", "/v1/today")).json<{ days: { bubbles: Shown[] }[] }>().days[0]?.bubbles.map((b) => [b.id, b.kind]);
  // Sam's 14-day rhythm, last caught up Nov 26: due today, Thursday the 10th.
  const dueToday = async (): Promise<string> => {
    await pool.query("update friends set created_at = '2026-11-01', last_caught_up_on = '2026-11-26' where id = $1", [sam]);
    return dueBubble(pool, a.id, sam, "2026-11-26", "2026-12-10");
  };

  // specs/008-stars-streak, "Being late": "Leo is due Wednesday and you promise a call on Friday: Leo is late on
  // Thursday, and 'Catch up with Leo' stays on Today until you do something." Break: a day after the due day refused;
  // the promise taking the due day's bubble with it; or Undo leaving two of them.
  it("takes a day after the due day, and 'Catch up with Sam' stays; Undo leaves the one you had", async () => {
    const id = await dueToday();
    const made = await promise(id, "2026-12-12");
    expect([made.statusCode, made.json()]).toMatchObject([200, { id, kind: "promise", day: "2026-12-12" }]);
    expect(await today()).toEqual([[expect.not.stringContaining(id), "nudge"]]);
    const undone = await request(a, "POST", `/v1/bubbles/${id}/undo`, { changeId: made.json<{ changeId: string }>().changeId });
    expect(undone.statusCode).toBe(200);
    expect(await today()).toEqual([[id, "nudge"]]);
    accounts.clock.now = la("2026-12-11T10:00:00");
    expect(await today()).toEqual([[id, "nudge"]]);
  });

  // The idea on "Catch up with Leo" is what you promise. Break: "Maybe ask how the offer went" still there after you
  // promised it for Saturday, or gone for good once that's undone.
  it("takes Nudge's idea with it, and Undo brings it back", async () => {
    const id = await dueToday();
    const made = await pool.query<{ id: string }>(
      `insert into bubbles (kind, nudge_type, text, counts_as, day, written_by)
       values ('nudge', 'just_in_time', 'Ask how the offer went', 'text', '2026-12-10', 'nudge') returning id`,
    );
    await pool.query("insert into bubble_members (bubble_id, user_id, friend_id) values ($1, $2, $3)", [made.rows[0]?.id, a.id, sam]);
    const suggestions = async () =>
      (await request(a, "GET", "/v1/today")).json<{ days: { bubbles: { suggestion?: string }[] }[] }>().days[0]?.bubbles.map((b) => b.suggestion);
    expect(await suggestions()).toEqual(["Ask how the offer went"]);
    const promised = await request(a, "POST", `/v1/bubbles/${id}/promise`, { day: "2026-12-12", text: "Ask how the offer went" });
    expect(await suggestions()).toEqual([expect.not.stringContaining("Ask how the offer went")]);
    await request(a, "POST", `/v1/bubbles/${id}/undo`, { changeId: promised.json<{ changeId: string }>().changeId });
    expect(await suggestions()).toEqual(["Ask how the offer went"]);
  });

  // "A promise dated from today to the due day stands in for the due bubble until its day". Break: both on Today.
  it("for the due day itself, only the promise is on Today", async () => {
    const id = await dueToday();
    expect((await promise(id, "2026-12-10")).statusCode).toBe(200);
    expect(await today()).toEqual([[id, "promise"]]);
  });
});
