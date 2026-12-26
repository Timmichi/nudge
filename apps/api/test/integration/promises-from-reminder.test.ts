import { randomUUID } from "node:crypto";
import pg from "pg";
import { afterAll, beforeAll, beforeEach, describe, expect, it } from "vitest";
import { testAccounts, type TestAccounts } from "../support/accounts.js";
import { promiseHelpers, type Signed } from "../support/promises.js";

// "Make this a promise instead?" and its Undo (specs/012-reminders): POST /v1/bubbles with fromReminderId, and POST
// /v1/bubbles/:id/take-back, on the real database. Mon Dec 14 2026, 10 AM in New York.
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

const later = (seconds: number): void => {
  accounts.clock.now = new Date(start.getTime() + seconds * 1000);
};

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
const pingsOf = async (id: string) =>
  (await pool.query<Record<string, unknown>>("select id, day, time, sent_at from reminder_pings where reminder_id = $1 order by day, time", [id])).rows;
const deleted = async (who: Signed) => (await call(who, "GET", "/v1/recently-deleted")).json<Deleted>();
const takeBack = (who: Signed, id: string) => call(who, "POST", `/v1/bubbles/${id}/take-back`);
const promises = async (who: Signed) =>
  (await pool.query("select b.id from bubbles b join bubble_members m on m.bubble_id = b.id where m.user_id = $1 and b.deleted_at is null", [who.id]))
    .rowCount;

// A person with a friend, a reminder about them, and the promise made from it (for today, unless told).
async function swapped(day = "2026-12-14", time?: string) {
  const a = await signedUp("America/New_York");
  const mom = await friend(a, "Mom");
  const from = await remind(a, { friendId: mom });
  const body = { id: randomUUID(), text: "Call Mom", countsAs: "call", friendIds: [mom], day, ...(time ? { time } : {}), fromReminderId: from.id };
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

  // A promise needs a friend (Tim, 2026-12-22), a swap too. A second try with one works, and Undo still brings the
  // reminder back. Break: the reminder deleted by a promise that was refused, or lost to the try before.
  it("refuses a swap with no friend and leaves the reminder as it was", async () => {
    const a = await signedUp("America/New_York");
    const sam = await friend(a, "Sam");
    const from = await remind(a);
    const before = { row: await reminder(from.id), pings: await pingsOf(from.id) };
    const body = { id: randomUUID(), friendIds: [] as string[], day: "2026-12-15", fromReminderId: from.id };
    const refused = await make(a, body);
    expect([refused.statusCode, refused.json(), await promises(a)]).toEqual([400, { error: "no_friend" }, 0]);
    expect({ row: await reminder(from.id), pings: await pingsOf(from.id) }).toEqual(before);
    expect((await make(a, { ...body, friendIds: [sam] })).statusCode).toBe(201);
    expect((await reminder(from.id))?.deleted).toBe(true);
    expect((await takeBack(a, body.id)).statusCode).toBe(200);
    expect({ row: await reminder(from.id), pings: await pingsOf(from.id) }).toEqual(before);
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

describe("POST /v1/bubbles/:id/take-back", () => {
  // Undo on "Promised for today": the promise goes to Recently deleted, on its day too, and the reminder is back with
  // its day, details, friend and pings, the same rows, so one already sent isn't sent again. Break: an on_its_day
  // refusal, or a reminder made anew.
  it("brings the reminder back just as it was, with a ping already sent still sent", async () => {
    const a = await signedUp("America/New_York");
    const mom = await friend(a, "Mom");
    const from = await remind(a, { friendId: mom, pings: [{ day: "2026-12-14", time: "11:00" }, { day: "2026-12-15", time: "09:00" }] });
    await pool.query("update reminder_pings set sent_at = $2 where reminder_id = $1 and day = '2026-12-14'", [from.id, start]);
    const before = { row: await reminder(from.id), pings: await pingsOf(from.id) };
    const id = randomUUID();
    await make(a, { id, text: "Call Mom", countsAs: "call", friendIds: [mom], day: "2026-12-14", fromReminderId: from.id });
    later(9);
    const back = await takeBack(a, id);
    expect([back.statusCode, back.json<{ reminder: Reminder }>().reminder]).toEqual([
      200,
      expect.objectContaining({ id: from.id, details: "Ask about Sunday", friendId: mom, happensOn: "2026-12-15" }),
    ]);
    expect({ row: await reminder(from.id), pings: await pingsOf(from.id) }).toEqual(before);
    const bin = await deleted(a);
    expect([bin.promises.map((p) => p.id), bin.reminders]).toEqual([[id], []]);
  });

  // The answer to the first tap is lost and the app sends it again, even a minute later. A late resend of the promise
  // doesn't bring it back. Break: too_late for one that worked, or the promise and the reminder both there.
  it("gives the same answer to a resend, and a late make stays taken back", async () => {
    const { a, body, id } = await swapped();
    const first = await takeBack(a, id);
    later(60);
    const again = await takeBack(a, id);
    expect([again.statusCode, again.json()]).toEqual([200, first.json()]);
    expect([(await make(a, body)).statusCode, await promises(a)]).toEqual([404, 0]);
  });

  it("answers two at once alike", async () => {
    const { a, from, id } = await swapped();
    const both = await Promise.all([takeBack(a, id), takeBack(a, id)]);
    expect(both.map((r) => [r.statusCode, r.json<{ reminder: Reminder }>().reminder.id])).toEqual([[200, from.id], [200, from.id]]);
  });

  // "Also promise": the reminder was never removed, so there's none to bring back. Break: 404, or another deleted
  // reminder restored.
  it("takes back a promise that replaced no reminder, and touches no deleted one", async () => {
    const a = await signedUp("America/New_York");
    const sam = await friend(a, "Sam");
    const gone = await remind(a);
    await call(a, "DELETE", `/v1/reminders/${gone.id}`);
    const id = randomUUID();
    await make(a, { id, friendIds: [sam], day: "2026-12-14" });
    const back = await takeBack(a, id);
    expect([back.json(), await promises(a), (await reminder(gone.id))?.deleted]).toEqual([{ reminder: null }, 0, true]);
  });

  // The server's clock counts the 10 seconds. Break: a promise from this morning removed on its day.
  it("is too late after 10 seconds, and changes nothing", async () => {
    const { a, from, id } = await swapped();
    later(11);
    const late = await takeBack(a, id);
    expect([late.statusCode, late.json(), await promises(a), (await reminder(from.id))?.deleted]).toEqual([
      409,
      { error: "too_late" },
      1,
      true,
    ]);
  });

  // Done, moved, edited (even back to how it was) or its reminder changed: that stands. Break: a kept promise deleted
  // with its stars, or an edit lost.
  it.each<[string, (a: Signed, id: string) => Promise<{ statusCode: number }>]>([
    ["done", (a, id) => call(a, "POST", `/v1/bubbles/${id}/done`, { actionId: randomUUID() })],
    ["moved", (a, id) => call(a, "PATCH", `/v1/bubbles/${id}`, { day: "2026-12-17", actionId: randomUUID() })],
    [
      "edited and changed back",
      async (a, id) => {
        await call(a, "PATCH", `/v1/bubbles/${id}`, { details: "New" });
        return call(a, "PATCH", `/v1/bubbles/${id}`, { details: "" });
      },
    ],
    [
      "given a reminder",
      async (a, id) => {
        const own = (await pool.query<{ id: string }>("select id from reminders where promise_id = $1", [id])).rows[0]?.id ?? "";
        return call(a, "PATCH", `/v1/reminders/${own}`, { on: true, pings: [{ day: "2026-12-15", time: "18:00" }] });
      },
    ],
    [
      "given another ping time that day",
      async (a, id) => {
        const own = (await pool.query<{ id: string }>("select id from reminders where promise_id = $1", [id])).rows[0]?.id ?? "";
        return call(a, "PATCH", `/v1/reminders/${own}`, { pings: [{ day: "2026-12-16", time: "17:00" }] });
      },
    ],
  ])("is too late once it was %s", async (_what, change) => {
    // Only a promise for a later day can move; done works on any day.
    const { a, from, id } = await swapped("2026-12-16", "19:00");
    expect((await change(a, id)).statusCode).toBe(200);
    const late = await takeBack(a, id);
    expect([late.statusCode, await promises(a), (await reminder(from.id))?.deleted]).toEqual([409, 1, true]);
  });

  // The reminder deleted for good meanwhile can't come back. Break: the promise taken too, leaving neither.
  it("keeps the promise when its reminder is gone for good", async () => {
    const { a, from, id } = await swapped();
    expect((await call(a, "DELETE", `/v1/recently-deleted/reminders/${from.id}`)).statusCode).toBe(204);
    expect([(await takeBack(a, id)).statusCode, await promises(a)]).toEqual([409, 1]);
  });

  it("answers 404 for someone else's, an unknown id and one deleted another way", async () => {
    const { a, from, id } = await swapped();
    const sam = await friend(a, "Sam");
    const b = await signedUp("America/New_York");
    const gym = randomUUID();
    await make(a, { id: gym, friendIds: [sam], day: "2026-12-16" });
    await call(a, "DELETE", `/v1/bubbles/${gym}`);
    const answers = await Promise.all([takeBack(b, id), takeBack(a, randomUUID()), takeBack(a, "abc"), takeBack(a, gym)]);
    expect([answers.map((r) => r.statusCode), await promises(a), (await reminder(from.id))?.deleted]).toEqual([[404, 404, 404, 404], 1, true]);
  });
});

describe("what reads a promise's changes", () => {
  // Every promise now keeps a row in bubble_changes. Today, a friend's page, the streak and the stars read as they did
  // before the promise was made. Break: counted as called off, broken, or deleted on its day.
  it("a promise taken back leaves no trace on Today, the friend or the streak", async () => {
    const a = await signedUp("America/New_York");
    const mom = await friend(a, "Mom");
    const read = async () => ({
      today: (await call(a, "GET", "/v1/today")).json<object>(),
      friends: (await call(a, "GET", "/v1/friends")).json<object>(),
      comingUp: (await call(a, "GET", "/v1/coming-up")).json<object>(),
    });
    const before = await read();
    const id = randomUUID();
    await make(a, { id, friendIds: [mom], day: "2026-12-14" });
    expect(await read()).not.toEqual(before);
    expect((await takeBack(a, id)).statusCode).toBe(200);
    expect(await read()).toEqual(before);
    // The next morning the day has settled, with no question in the check-in and nothing broken.
    accounts.clock.now = new Date("2026-12-15T15:00:00Z");
    await call(a, "GET", "/v1/today");
    const left = await pool.query(
      `select (select count(*)::int from star_events where user_id = $1 and reason <> 'first_friend') as stars,
              (select count(*)::int from bubble_members where user_id = $1 and state <> 'open') as answered`,
      [a.id],
    );
    expect(left.rows).toEqual([{ stars: 0, answered: 0 }]);
  });

  // Promising a promise again (an app that sends no actionId) answers the change its Undo needs; a promise made as one
  // has none. Break: a changeId for the new row, and an Undo that can only fail.
  it("has no Undo id for a promise made as one", async () => {
    const a = await signedUp("America/New_York");
    const sam = await friend(a, "Sam");
    const id = randomUUID();
    await make(a, { id, friendIds: [sam], day: "2026-12-16" });
    const again = await call(a, "POST", `/v1/bubbles/${id}/promise`, { day: "2026-12-16" });
    expect([again.statusCode, Object.keys(again.json<object>()).includes("changeId")]).toEqual([200, false]);
  });
});
