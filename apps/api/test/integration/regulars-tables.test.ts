import { randomUUID } from "node:crypto";
import pg from "pg";
import { afterAll, describe, expect, it } from "vitest";

// The tables behind repeats (specs/016-repeats, plan.md "Tables"), before any route uses them: the database refuses
// what the spec rules out even if the API forgot. Dec 22 2026 is a Tuesday.
const pool = new pg.Pool({ connectionString: process.env.DATABASE_URL, max: 2 });

afterAll(async () => {
  await pool.end();
});

async function userWithFriend(name: string): Promise<{ userId: string; friendId: string }> {
  const userId = randomUUID();
  await pool.query("insert into users (id, time_zone) values ($1, 'Europe/Paris')", [userId]);
  const friend = await pool.query<{ id: string }>("insert into friends (user_id, name) values ($1, $2) returning id", [
    userId,
    name,
  ]);
  return { userId, friendId: friend.rows[0]?.id ?? "" };
}

// Gym every Tuesday, with the columns in `changed` set to something else.
async function rule(userId: string, changed: Record<string, unknown> = {}): Promise<string> {
  const row = {
    user_id: userId,
    makes: "promise",
    every: "week",
    weekdays: [2],
    starts_on: "2026-12-22",
    text: "Gym",
    counts_as: "meet_up",
    action_id: randomUUID(),
    ...changed,
  };
  const columns = Object.keys(row).map((column) => `"${column}"`);
  const values = columns.map((_column, index) => `$${String(index + 1)}`);
  const made = await pool.query<{ id: string }>(
    `insert into regulars (${columns.join(", ")}) values (${values.join(", ")}) returning id`,
    Object.values(row),
  );
  return made.rows[0]?.id ?? "";
}

const REMINDER = { makes: "reminder", counts_as: null };

// One date's promise, and one date's reminder, as the rule makes them.
const promiseFor = (regularId: string, day: string | null) =>
  pool.query<{ id: string }>(
    `insert into bubbles (kind, text, counts_as, day, first_day, promised_counts_as, regular_id, regular_day)
     values ('promise', 'Gym', 'meet_up', '2026-12-22', '2026-12-22', 'meet_up', $1, $2) returning id`,
    [regularId, day],
  );
const reminderFor = (userId: string, regularId: string, day: string) =>
  pool.query(
    `insert into reminders (user_id, what, day, action_id, regular_id, regular_day)
     values ($1, 'Take vitamins', $3, $4, $2, $3)`,
    [userId, regularId, day, randomUUID()],
  );

describe("the repeat tables", () => {
  // Break: a check that refuses one of the choices in the Repeats tray.
  it.each([
    ["every day", { every: "day", weekdays: null }],
    ["weekdays", { weekdays: [1, 2, 3, 4, 5] }],
    ["every 2 weeks", { interval: 2 }],
    ["every month on the 31st", { every: "month", weekdays: null, month_day: 31 }],
    ["an end on the first date", { ends_on: "2026-12-22" }],
    ["a reminder", REMINDER],
  ])("keep %s", async (_case, changed) => {
    const { userId } = await userWithFriend("June");
    await expect(rule(userId, changed)).resolves.not.toBe("");
  });

  // Break: a repeat that names no date, or a rule its kind can't have, let in.
  it.each([
    ["a week with no days", { weekdays: [] }, /regulars_repeat/],
    ["a week whose days are missing", { weekdays: null }, /regulars_repeat/],
    ["a day of the week that isn't one", { weekdays: [7] }, /regulars_repeat/],
    ["every 3 weeks", { interval: 3 }, /regulars_repeat/],
    ["every 2 days", { every: "day", weekdays: null, interval: 2 }, /regulars_repeat/],
    ["a month with no date", { every: "month", weekdays: null }, /regulars_repeat/],
    ["the 32nd", { every: "month", weekdays: null, month_day: 32 }, /regulars_repeat/],
    ["an end before the first date", { ends_on: "2026-12-21" }, /regulars_ends_on/],
    ["a promise that counts as nothing", { counts_as: null }, /regulars_makes/],
    ["a reminder that counts as something", { makes: "reminder" }, /regulars_makes/],
    ["a place on a Text promise", { counts_as: "text", place: "The gym" }, /regulars_place/],
    ["a part of the day and a time", { part_of_day: "evening", time: "19:00" }, /regulars_part_of_day/],
    ["a reminder's part of the day", { ...REMINDER, part_of_day: "evening" }, /regulars_part_of_day/],
    ["pings that aren't a list", { pings: "{}" }, /regulars_pings/],
  ])("refuse %s", async (_case, changed, constraint) => {
    const { userId } = await userWithFriend("June");
    await expect(rule(userId, changed)).rejects.toThrow(constraint);
  });

  // Break: the job running twice, or a resend, making a second one for the same date.
  it("hold one promise and one reminder for each date of a rule", async () => {
    const { userId } = await userWithFriend("June");
    const gym = await rule(userId);
    await promiseFor(gym, "2026-12-22");
    await expect(promiseFor(gym, "2026-12-29")).resolves.toBeDefined();
    await expect(promiseFor(gym, "2026-12-22")).rejects.toThrow(/bubbles_regular_id_regular_day_key/);
    const vitamins = await rule(userId, REMINDER);
    await reminderFor(userId, vitamins, "2026-12-22");
    await expect(reminderFor(userId, vitamins, "2026-12-29")).resolves.toBeDefined();
    await expect(reminderFor(userId, vitamins, "2026-12-22")).rejects.toThrow(/reminders_regular_id_regular_day_key/);
  });

  // Break: a rule's promise saved without its date, which the one-per-date index can't see.
  it("refuse a rule's promise with no date of the rule", async () => {
    const { userId } = await userWithFriend("June");
    await expect(promiseFor(await rule(userId), null)).rejects.toThrow(/bubbles_regular_day/);
  });

  // Break: a rule that goes taking the promises you already kept with it.
  it("keep a rule's promise and its date when the rule goes", async () => {
    const { userId } = await userWithFriend("June");
    const gym = await rule(userId);
    const id = (await promiseFor(gym, "2026-12-22")).rows[0]?.id;
    await pool.query("delete from regulars where id = $1", [gym]);
    const left = await pool.query("select regular_id, regular_day::text from bubbles where id = $1", [id]);
    expect(left.rows).toEqual([{ regular_id: null, regular_day: "2026-12-22" }]);
  });

  // Break: someone else's friend let onto your rule, or a deleted friend left on it.
  it("hold only your own friends, each once, and let go of one who is deleted", async () => {
    const you = await userWithFriend("June");
    const other = await userWithFriend("Noah");
    const gym = await rule(you.userId);
    const add = (friendId: string, userId = you.userId) =>
      pool.query("insert into regular_friends (regular_id, user_id, friend_id) values ($1, $2, $3)", [
        gym,
        userId,
        friendId,
      ]);
    await expect(add(other.friendId)).rejects.toThrow(/regular_friends_friend_id_user_id_fkey/);
    // Their own friend, added in their own name to a rule that's yours.
    await expect(add(other.friendId, other.userId)).rejects.toThrow(/regular_friends_regular_id_user_id_fkey/);
    await add(you.friendId);
    await expect(add(you.friendId)).rejects.toThrow(/regular_friends_regular_id_friend_id_key/);
    await pool.query("delete from friends where id = $1", [you.friendId]);
    const friends = await pool.query("select 1 from regular_friends where regular_id = $1", [gym]);
    expect(friends.rowCount).toBe(0);
    const kept = await pool.query("select 1 from regulars where id = $1", [gym]);
    expect(kept.rowCount).toBe(1);
  });
});
