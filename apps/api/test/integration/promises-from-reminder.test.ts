import { randomUUID } from "node:crypto";
import pg from "pg";
import { afterAll, beforeAll, beforeEach, describe, expect, it } from "vitest";
import { testAccounts, type TestAccounts } from "../support/accounts.js";
import { promiseHelpers, type Signed } from "../support/promises.js";

// "Make this a promise instead?" (specs/012-reminders): POST /v1/bubbles with fromReminderId, on the real database.
// Mon Dec 14 2026, 10 AM in New York.
const pool = new pg.Pool({ connectionString: process.env.DATABASE_URL, max: 4 });
const start = new Date("2026-12-14T15:00:00Z");
let accounts: TestAccounts;
const { call, signedUp, friend, make } = promiseHelpers(() => accounts);

beforeAll(async () => {
  accounts = await testAccounts(pool);
});
beforeEach(() => {
  accounts.clock.now = start;
});
afterAll(async () => {
  await accounts.app.close();
  await pool.end();
});

interface Reminder {
  id: string;
  what: string;
  details: string;
  friendId: string | null;
  happensOn: string | null;
  day: string | null;
  pings: { day: string; time: string; sent: boolean }[];
}
interface Deleted {
  promises: { id: string }[];
  reminders: { id: string }[];
}

async function remind(who: Signed, body: Record<string, unknown> = {}): Promise<Reminder> {
  const made = await call(who, "POST", "/v1/reminders", {
    what: "Call Mom",
    details: "Ask about Sunday",
    happensOn: "2026-12-15",
    pings: [{ day: "2026-12-15", time: "09:00" }],
    actionId: randomUUID(),
    ...body,
  });
  expect(made.statusCode).toBe(201);
  return made.json<Reminder>();
}
const reminder = async (id: string) =>
  (await pool.query<Record<string, unknown>>("select what, details, friend_id, happens_on, day, done_at, deleted_at is not null as deleted from reminders where id = $1", [id]))
    .rows[0];
const deleted = async (who: Signed) => (await call(who, "GET", "/v1/recently-deleted")).json<Deleted>();
const promises = async (who: Signed) =>
  (await pool.query("select b.id from bubbles b join bubble_members m on m.bubble_id = b.id where m.user_id = $1 and b.deleted_at is null", [who.id]))
    .rowCount;

// A person with a friend, a reminder about them, and the promise made from it (for today, unless told).
async function swapped(day = "2026-12-14") {
  const a = await signedUp("America/New_York");
  const mom = await friend(a, "Mom");
  const from = await remind(a, { friendId: mom });
  const body = { id: randomUUID(), text: "Call Mom", countsAs: "call", friendIds: [mom], day, fromReminderId: from.id };
  const made = await make(a, body);
  expect(made.statusCode).toBe(201);
  return { a, mom, from, body, id: body.id };
}

describe("POST /v1/bubbles with fromReminderId", () => {
  // Tim, 2026-12-22: yes makes the promise and removes the reminder, as one action. Break: both left, or neither.
  it("makes the promise and moves the reminder to Recently deleted", async () => {
    const { a, from } = await swapped();
    expect([await promises(a), (await deleted(a)).reminders.map((r) => r.id)]).toEqual([1, [from.id]]);
  });

  // The connection drops after the server saved, and the app sends it again: the reminder is deleted by then, and the
  // answer is still the promise already made. Break: 404 for a promise that was saved, or a second one.
  it("answers a resend with the promise already made", async () => {
    const { a, body, id } = await swapped();
    const again = await make(a, body);
    expect([again.statusCode, again.json<{ id: string }>().id, await promises(a)]).toEqual([200, id, 1]);
  });

  // Break: a promise made though its reminder can't be replaced (both on your list), or someone else's reminder deleted.
  it("makes nothing when the reminder isn't yours, is deleted, or is a promise's own", async () => {
    const a = await signedUp("America/New_York");
    const sam = await friend(a, "Sam");
    const b = await signedUp("America/New_York");
    const theirs = await remind(b);
    const gone = await remind(a);
    await call(a, "DELETE", `/v1/reminders/${gone.id}`);
    const gym = (await make(a, { text: "Gym", friendIds: [sam], day: "2026-12-16", time: "19:00" })).json<{ id: string }>();
    const own = (await pool.query<{ id: string }>("select id from reminders where promise_id = $1", [gym.id])).rows[0]?.id;
    for (const fromReminderId of [theirs.id, gone.id, own, randomUUID()]) {
      const refused = await make(a, { friendIds: [sam], day: "2026-12-15", fromReminderId });
      expect([refused.statusCode, refused.json()]).toEqual([404, { error: "not_found" }]);
    }
    expect([await promises(a), (await reminder(theirs.id))?.deleted]).toEqual([1, false]);
  });

  // A write that fails halfway leaves things as they were. The failure is forced after the promise's own rows are in,
  // by a trigger on the reminder's update. Break: the promise saved without its reminder removed.
  it("leaves the reminder and no promise when saving fails halfway", async () => {
    const a = await signedUp("America/New_York");
    const sam = await friend(a, "Sam");
    const from = await remind(a);
    await pool.query(`create function fail_swap() returns trigger language plpgsql as $$ begin raise exception 'dropped'; end $$`);
    await pool.query(`create trigger fail_swap before update on reminders for each row when (old.id = '${from.id}') execute function fail_swap()`);
    try {
      const failed = await make(a, { friendIds: [sam], day: "2026-12-15", fromReminderId: from.id });
      expect(failed.statusCode).toBe(500);
    } finally {
      await pool.query("drop trigger fail_swap on reminders");
      await pool.query("drop function fail_swap()");
    }
    expect([await promises(a), (await reminder(from.id))?.deleted]).toEqual([0, false]);
  });

  // Two requests at once: the same promise sent twice makes one, and two promises can't both take the same reminder.
  // Break: a 500 from the second, or two promises.
  it("makes one promise when two arrive at once", async () => {
    const a = await signedUp("America/New_York");
    const sam = await friend(a, "Sam");
    const same = await remind(a);
    const body = { id: randomUUID(), friendIds: [sam], day: "2026-12-15", fromReminderId: same.id };
    const twice = await Promise.all([make(a, body), make(a, body)]);
    expect(twice.map((r) => r.statusCode).sort()).toEqual([200, 201]);
    const other = await remind(a);
    const two = await Promise.all([0, 1].map(() => make(a, { friendIds: [sam], day: "2026-12-15", fromReminderId: other.id })));
    expect([two.map((r) => r.statusCode).sort(), await promises(a)]).toEqual([[201, 404], 2]);
  });
});
