import { randomUUID } from "node:crypto";
import pg from "pg";
import { afterAll, beforeAll, describe, expect, it } from "vitest";
import { testAccounts, type TestAccounts } from "../support/accounts.js";
import { promiseHelpers, type Signed } from "../support/promises.js";

// "Remind me instead" (specs/012-reminders, spec 8; plan.md "Routes": fromBubbleId on POST /v1/reminders): a
// just-in-time or birthday nudge answered with a reminder, Skipped in the same transaction. Mon Dec 14 2026, 10 AM in
// New York.
const pool = new pg.Pool({ connectionString: process.env.DATABASE_URL, max: 2 });
let accounts: TestAccounts;
const { call, signedUp, friend } = promiseHelpers(() => accounts);

beforeAll(async () => {
  accounts = await testAccounts(pool);
  accounts.clock.now = new Date("2026-12-14T15:00:00Z");
});
afterAll(async () => {
  await accounts.app.close();
  await pool.end();
});

// A nudge from Nudge for a friend on today's board, as the nightly job makes one.
async function nudge(who: Signed, friendId: string, type: "rhythm" | "just_in_time" | "birthday"): Promise<string> {
  const made = await pool.query<{ id: string }>(
    `insert into bubbles (kind, nudge_type, text, counts_as, day, due_on) values ('nudge', $1, 'Ask about the new job', 'text', '2026-12-14', $2)
     returning id`,
    [type, type === "rhythm" ? "2026-12-20" : null],
  );
  const id = made.rows[0]?.id ?? "";
  await pool.query("insert into bubble_members (bubble_id, user_id, friend_id, state) values ($1, $2, $3, 'open')", [id, who.id, friendId]);
  return id;
}
const stateOf = async (id: string) =>
  (await pool.query<{ state: string }>("select state from bubble_members where bubble_id = $1", [id])).rows.map((r) => r.state);
const remind = (who: Signed, body: Record<string, unknown>) =>
  call(who, "POST", "/v1/reminders", { actionId: randomUUID(), what: "Ask Sam about the new job", ...body });

describe("POST /v1/reminders with fromBubbleId", () => {
  // Spec 8: Remind me instead answers the nudge (Skip, at no cost) and makes the reminder, together; a resend makes
  // neither twice. Break: the nudge left open on Today, or a second reminder or skip on a resend.
  it("makes the reminder and Skips the nudge, once", async () => {
    const a = await signedUp("America/New_York");
    const sam = await friend(a, "Sam");
    const job = await nudge(a, sam, "just_in_time");
    const body = { actionId: randomUUID(), friendId: sam, fromBubbleId: job, what: "Ask Sam about the new job" };
    const first = await call(a, "POST", "/v1/reminders", body);
    const again = await call(a, "POST", "/v1/reminders", body);
    const made = await pool.query("select count(*)::int as n from reminders where user_id = $1", [a.id]);
    expect([first.statusCode, again.statusCode, await stateOf(job), made.rows]).toEqual([201, 200, ["skipped"], [{ n: 1 }]]);
  });

  // Only a just-in-time or birthday nudge can be Skipped (a rhythm nudge's no is Not today); one already answered
  // can't be again; someone else's is 404. Each makes nothing. Break: a reminder made while the nudge stays as it was.
  it("makes nothing when the nudge can't be Skipped", async () => {
    const a = await signedUp("America/New_York");
    const b = await signedUp("America/New_York");
    const sam = await friend(a, "Sam");
    const rhythm = await nudge(a, sam, "rhythm");
    const answered = await nudge(a, sam, "birthday");
    await call(a, "POST", `/v1/bubbles/${answered}/skip`, { actionId: randomUUID() });
    const notYours = await nudge(a, sam, "just_in_time");
    const answers = [
      await remind(a, { fromBubbleId: rhythm }),
      await remind(a, { fromBubbleId: answered }),
      await remind(b, { fromBubbleId: notYours }),
    ].map((r) => [r.statusCode, r.json<{ error: string }>().error]);
    const made = await pool.query("select count(*)::int as n from reminders where user_id in ($1, $2)", [a.id, b.id]);
    expect([answers, await stateOf(notYours), made.rows]).toEqual([
      [
        [409, "not_skippable"],
        [409, "not_open"],
        [404, "not_found"],
      ],
      ["open"],
      [{ n: 0 }],
    ]);
  });
});
