import { randomUUID } from "node:crypto";
import pg from "pg";
import { afterAll, describe, expect, it } from "vitest";

// The F11 tables and checks (specs/012-reminders, plan.md "Tables"), before any route uses them: the database refuses
// what the spec rules out even if the API forgot. Triggers and foreign-key indexes are checked for every table by
// schema-rules.test.ts.
const pool = new pg.Pool({ connectionString: process.env.DATABASE_URL, max: 2 });

afterAll(async () => {
  await pool.end();
});

async function you(): Promise<{ userId: string; noah: string }> {
  const userId = randomUUID();
  await pool.query("insert into users (id, time_zone) values ($1, 'America/New_York')", [userId]);
  const friend = await pool.query<{ id: string }>("insert into friends (user_id, name) values ($1, 'Noah') returning id", [userId]);
  return { userId, noah: friend.rows[0]?.id ?? "" };
}

const promise = async (): Promise<string> =>
  (
    await pool.query<{ id: string }>(
      "insert into bubbles (kind, text, counts_as, day, first_day) values ('promise', 'Dinner', 'meet_up', '2026-12-18', '2026-12-18') returning id",
    )
  ).rows[0]?.id ?? "";

interface Values {
  friendId?: string | null;
  what?: string;
  promiseId?: string | null;
  switchedOff?: boolean;
  actionId?: string;
}
const reminder = async (userId: string, v: Values = {}): Promise<string> =>
  (
    await pool.query<{ id: string }>(
      `insert into reminders (user_id, friend_id, what, promise_id, switched_off_at, action_id)
       values ($1, $2, $3, $4, case when $5 then now() end, $6) returning id`,
      [userId, v.friendId ?? null, v.what ?? "Pick up Sam's jersey", v.promiseId ?? null, v.switchedOff ?? false, v.actionId ?? randomUUID()],
    )
  ).rows[0]?.id ?? "";

const ping = (reminderId: string, day = "2026-12-18", time = "09:00") =>
  pool.query("insert into reminder_pings (reminder_id, day, time) values ($1, $2, $3)", [reminderId, day, time]);

describe("reminders", () => {
  // Q33: "at most one reminder per promise". Break: the unique index missing, so making a promise twice (a resend) or a
  // second save gives it two reminders, and it pings twice.
  it("refuse a second reminder for one promise", async () => {
    const { userId } = await you();
    const promiseId = await promise();
    await reminder(userId, { promiseId });
    await expect(reminder(userId, { promiseId })).rejects.toThrow(/reminders_promise_id_key/);
  });

  // Spec acceptance: "A reminder can't be made without WHAT"; F11a, one friend or Just me, and never someone else's.
  // Break: the what check or the composite key missing.
  it("need a WHAT of 1 to 140 characters, and a friend of your own or none", async () => {
    const { userId, noah } = await you();
    const other = await you();
    await reminder(userId, { friendId: noah, what: "a".repeat(140) });
    await reminder(userId);
    await expect(reminder(userId, { what: "" })).rejects.toThrow(/reminders_what/);
    await expect(reminder(userId, { what: "a".repeat(141) })).rejects.toThrow(/reminders_what/);
    await expect(reminder(userId, { friendId: other.noah })).rejects.toThrow(/reminders_friend_id_user_id_fkey/);
  });

  // "Retrying any call makes nothing twice: one reminder." Break: the actionId key missing, or global instead of per
  // person (one user's id blocking another's).
  it("take each actionId once per person", async () => {
    const a = await you();
    const b = await you();
    const actionId = randomUUID();
    await reminder(a.userId, { actionId });
    await expect(reminder(a.userId, { actionId })).rejects.toThrow(/reminders_user_id_action_id_key/);
    await reminder(b.userId, { actionId });
  });

  // Plan: switched_off_at is the promise card's Remind me row. Break: a reminder of your own switched off, which then
  // never pings and has no switch to turn it back on.
  it("are switched off only as a promise's reminder", async () => {
    const { userId } = await you();
    await reminder(userId, { promiseId: await promise(), switchedOff: true });
    await expect(reminder(userId, { switchedOff: true })).rejects.toThrow(/reminders_switched_off_at/);
  });

  // Plan: "wiped with the friend", "wiped with the promise". Break: a key that blocks the wipe, or leaves the reminder
  // pinging about a friend or promise that's gone.
  it("go when their friend or promise is wiped, with their pings", async () => {
    const { userId, noah } = await you();
    const forNoah = await reminder(userId, { friendId: noah });
    const promiseId = await promise();
    const forPromise = await reminder(userId, { promiseId });
    await ping(forNoah);
    await pool.query("delete from friends where id = $1", [noah]);
    await pool.query("delete from bubbles where id = $1", [promiseId]);
    const left = await pool.query("select id from reminders where id = any($1)", [[forNoah, forPromise]]);
    expect(left.rows).toEqual([]);
    const pings = await pool.query("select id from reminder_pings where reminder_id = $1", [forNoah]);
    expect(pings.rows).toEqual([]);
  });
});

describe("reminder_pings", () => {
  // "One set of pings, one notification per ping." Break: the unique key missing, so a resend adds the same ping twice.
  it("hold each day and time once per reminder", async () => {
    const { userId } = await you();
    const id = await reminder(userId);
    await ping(id);
    await expect(ping(id)).rejects.toThrow(/reminder_pings_reminder_id_day_time_key/);
    await ping(id, "2026-12-18", "18:00");
  });
});

describe("devices", () => {
  // Plan: upserted by token, sandbox or production. Break: a phone listed twice (two pings per ping), or an unknown
  // environment that the ping job can't send to.
  it("hold each phone once, in sandbox or production", async () => {
    const a = await you();
    const b = await you();
    const token = "ab".repeat(32);
    const device = (userId: string, t: string, environment = "sandbox") =>
      pool.query("insert into devices (user_id, token, environment) values ($1, $2, $3)", [userId, t, environment]);
    await device(a.userId, token);
    await expect(device(b.userId, token)).rejects.toThrow(/devices_token_key/);
    await expect(device(a.userId, "cd".repeat(32), "staging")).rejects.toThrow(/devices_environment/);
    await expect(device(a.userId, "not a token")).rejects.toThrow(/devices_token/);
  });
});

describe("users", () => {
  // Spec F11: "Defaults: the evening-before review at 8pm, the still-open one at 6pm, the check-in warning on."
  // Break: a default missing or wrong, so every existing user gets the wrong notification after this release.
  it("start with the notification defaults", async () => {
    const { userId } = await you();
    const row = await pool.query(
      `select review_on, review_at::text, still_open_on, still_open_at::text, check_in_warning_on, opened_at
       from users where id = $1`,
      [userId],
    );
    expect(row.rows).toEqual([
      {
        review_on: true,
        review_at: "20:00:00",
        still_open_on: true,
        still_open_at: "18:00:00",
        check_in_warning_on: true,
        opened_at: null,
      },
    ]);
  });
});
