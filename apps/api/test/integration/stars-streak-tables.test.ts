import { randomUUID } from "node:crypto";
import { readFile } from "node:fs/promises";
import pg from "pg";
import { afterAll, describe, expect, it } from "vitest";

// The F7 tables and checks (specs/008-stars-streak, "The tables"), before any route reads them: the database refuses
// what the spec rules out even if the API forgot.
const pool = new pg.Pool({ connectionString: process.env.DATABASE_URL, max: 2 });

afterAll(async () => {
  await pool.end();
});

async function you(): Promise<{ userId: string; sam: string }> {
  const userId = randomUUID();
  await pool.query("insert into users (id, time_zone) values ($1, 'Europe/Paris')", [userId]);
  const friend = await pool.query<{ id: string }>("insert into friends (user_id, name) values ($1, 'Sam') returning id", [userId]);
  return { userId, sam: friend.rows[0]?.id ?? "" };
}

const bubble = async (): Promise<string> =>
  (await pool.query<{ id: string }>("insert into bubbles (kind, text, counts_as, day) values ('caught_up', 'Coffee', 'text', '2026-12-10') returning id"))
    .rows[0]?.id ?? "";

// A bubble's star row: Sam's Text by default, 10 for 10 on Dec 10.
const starRow = (userId: string, bubbleId: string | null, values: Record<string, unknown> = {}) => {
  const row = { friend_id: null, reason: "kind", worth: 10, amount: 10, kind: "text", source: "bubble", day: "2026-12-10", ...values };
  return pool.query(
    `insert into star_events (user_id, bubble_id, friend_id, reason, worth, amount, kind, source, day)
     values ($1, $2, $3, $4, $5, $6, $7, $8, $9)`,
    [userId, bubbleId, row.friend_id, row.reason, row.worth, row.amount, row.kind, row.source, row.day],
  );
};

describe("star_events", () => {
  // Break: the unique key without the friend (Sam's and Priya's rows on one bubble clash), without NULLS NOT DISTINCT
  // (a promise to yourself paid twice), or not partial (two wiped bubbles' rows clash and the wipe fails).
  it("holds one row per bubble, friend and reason, and any number once the bubble is wiped", async () => {
    const { userId, sam } = await you();
    const [coffee, run] = [await bubble(), await bubble()];
    await starRow(userId, coffee, { friend_id: sam });
    await starRow(userId, coffee, { friend_id: sam, reason: "kept_your_word" });
    await expect(starRow(userId, coffee, { friend_id: sam })).rejects.toThrow(/star_events_user_id_bubble_id_friend_id_reason_key/);
    await starRow(userId, run);
    await expect(starRow(userId, run)).rejects.toThrow(/star_events_user_id_bubble_id_friend_id_reason_key/);

    // Wiping both keeps every row and its stars, with the bubble emptied.
    await pool.query("delete from bubbles where id = any($1::uuid[])", [[coffee, run]]);
    const kept = await pool.query<{ bubble_id: string | null; total: number }>(
      "select bubble_id, sum(amount)::int as total from star_events where user_id = $1 group by bubble_id",
      [userId],
    );
    expect(kept.rows).toEqual([{ bubble_id: null, total: 30 }]);
  });

  // Break: a friend foreign key that cascades, so wiping a friend takes their stars out of the ledger.
  it("keeps a wiped friend's rows as theirs", async () => {
    const { userId, sam } = await you();
    await starRow(userId, await bubble(), { friend_id: sam });
    await pool.query("delete from friends where id = $1", [sam]);
    const kept = await pool.query("select friend_id from star_events where user_id = $1", [userId]);
    expect(kept.rows).toEqual([{ friend_id: sam }]);
  });

  // Break: a check missing or too loose (a negative or over-worth amount, an unknown reason, kind or source, a bubble
  // row with no day, a wiped row counted on a day or for a friend, or a first friend's 100 counted in a week or paid
  // by a bubble).
  it.each([
    ["a negative amount", { amount: -10 }, /star_events_amount/],
    ["an amount over its worth", { amount: 20 }, /star_events_amount/],
    ["an unknown reason", { reason: "streak" }, /star_events_reason/],
    ["an unknown kind", { kind: "hug" }, /star_events_kind/],
    ["an unknown source", { source: "quest" }, /star_events_source/],
    ["a bubble's row with no day", { day: null }, /star_events_source/],
    ["a wiped row on a day", { source: "wiped", kind: null }, /star_events_source/],
    ["a first friend's row on a day", { reason: "first_friend", source: "first_friend", kind: null }, /star_events_source/],
    ["a bubble's row for a first friend", { reason: "first_friend" }, /star_events_source/],
  ])("refuses %s", async (_case, values, constraint) => {
    const { userId } = await you();
    await expect(starRow(userId, null, values)).rejects.toThrow(constraint);
  });

  // Break: the wiped row's unique index missing, so moving stars_from_wiped twice counts them twice.
  it("holds one wiped row per person", async () => {
    const { userId } = await you();
    const wiped = { source: "wiped", kind: null, day: null, worth: 40, amount: 40 };
    await starRow(userId, null, wiped);
    await expect(starRow(userId, null, wiped)).rejects.toThrow(/star_events_wiped_key/);
  });

  // Break: the first friend's unique index missing, so adding friends again pays another 100.
  it("holds one first friend row per person", async () => {
    const { userId } = await you();
    const first = { reason: "first_friend", source: "first_friend", kind: null, day: null, worth: 100, amount: 100 };
    await starRow(userId, null, first);
    await expect(starRow(userId, null, first)).rejects.toThrow(/star_events_first_friend_key/);
  });
});

describe("the check-in and settled days", () => {
  // Break: the settled_by or result check missing, or a day settled without saying how (the PMF report reads it).
  it("refuse an unknown settled_by or result, and a settled day without either", async () => {
    const { userId } = await you();
    await expect(
      pool.query("insert into check_in_days (user_id, day, settled_at, settled_by) values ($1, '2026-12-10', now(), 'skipped')", [userId]),
    ).rejects.toThrow(/check_in_days_settled/);
    await expect(pool.query("insert into check_in_days (user_id, day, settled_at) values ($1, '2026-12-10', now())", [userId])).rejects.toThrow(
      /check_in_days_settled/,
    );
    await expect(pool.query("insert into settled_days (user_id, day, result) values ($1, '2026-12-10', 'paused')", [userId])).rejects.toThrow(
      /settled_days_result/,
    );
  });

  // Break: a day shown with no closing time, or closing before it was shown.
  it("refuse a check-in day shown without a closing time, or closing before it", async () => {
    const { userId } = await you();
    await expect(pool.query("insert into check_in_days (user_id, day, first_shown_at) values ($1, '2026-12-10', now())", [userId])).rejects.toThrow(
      /check_in_days_shown/,
    );
    await expect(
      pool.query("insert into check_in_days (user_id, day, first_shown_at, closes_at) values ($1, '2026-12-10', now(), now() - interval '1 hour')", [
        userId,
      ]),
    ).rejects.toThrow(/check_in_days_shown/);
  });

  // Break: the unique key missing, so a day settles twice and the streak counts it twice.
  it("hold one settled day per person and day, with what was left only on a missed one", async () => {
    const { userId } = await you();
    const left = JSON.stringify([{ title: "Bring Noah some soup", how: "unanswered" }]);
    await pool.query("insert into settled_days (user_id, day, result, left_open) values ($1, '2026-12-08', 'missed', $2)", [userId, left]);
    await expect(pool.query("insert into settled_days (user_id, day, result) values ($1, '2026-12-08', 'quiet')", [userId])).rejects.toThrow(
      /settled_days_user_id_day_key/,
    );
    await expect(
      pool.query("insert into settled_days (user_id, day, result, left_open) values ($1, '2026-12-09', 'showed_up', $2)", [userId, left]),
    ).rejects.toThrow(/settled_days_left_open/);
  });
});

describe("pip_changes", () => {
  // Break: the reason check left as new_friend only, or dropped so any word goes in.
  it("takes the settling code's reasons and a bubble, and refuses an unknown reason", async () => {
    const { userId, sam } = await you();
    const coffee = await bubble();
    for (const reason of ["broken_promise", "rhythm_ran_out", "overdue", "earned", "made_up"]) {
      await pool.query("insert into pip_changes (user_id, friend_id, from_pips, to_pips, reason, bubble_id) values ($1, $2, 3, 2, $3, $4)", [
        userId,
        sam,
        reason,
        coffee,
      ]);
    }
    await expect(
      pool.query("insert into pip_changes (user_id, friend_id, from_pips, to_pips, reason) values ($1, $2, 3, 2, 'forgot')", [userId, sam]),
    ).rejects.toThrow(/pip_changes_reason/);
  });
});

describe("users", () => {
  // Break: the shape check on streak_lost or the Monday check on full_week_shown_on missing.
  it("refuses a streak_lost without its day, and a full week shown on a day that isn't a Monday", async () => {
    const { userId } = await you();
    await expect(pool.query(`update users set streak_lost = '{"from": 12, "best": 30}' where id = $1`, [userId])).rejects.toThrow(/users_streak_lost/);
    await pool.query(`update users set streak_lost = '{"on": "2026-12-09", "from": 12, "best": 30}' where id = $1`, [userId]);
    // Dec 14 2026 is a Monday; Dec 15 isn't.
    await pool.query("update users set full_week_shown_on = '2026-12-14' where id = $1", [userId]);
    await expect(pool.query("update users set full_week_shown_on = '2026-12-15' where id = $1", [userId])).rejects.toThrow(/users_full_week_shown_on/);
  });
});

// Break: the backfill leaving a row out (one that earned 0, the stars of wiped rows), counting an undone row (empty
// stars_earned), counting a row on the wrong day, or splitting a migrated row so its total changes.
// Expected from the spec ("Moving to the ledger"): one kind row per stars_earned, worth and amount both what it
// earned; one wiped row per person with stars_from_wiped; every total unchanged.
describe("the stars migration", () => {
  it("fills star_events from what every row earned, each total unchanged", async () => {
    const migration = await readFile(new URL("../../prisma/migrations/0013_stars_streak/migration.sql", import.meta.url), "utf8");
    const client = await pool.connect();
    try {
      // The tables as they were before the migration (only what it reads or changes), in a schema of their own, all
      // undone by the rollback. set_updated_at is the real one, from public.
      await client.query("begin");
      await client.query("create schema stars_migration");
      await client.query("set local search_path to stars_migration, public");
      await client.query("create table users (id uuid primary key, time_zone text not null, stars_from_wiped int not null default 0)");
      await client.query("create table bubbles (id uuid primary key, counts_as text not null)");
      await client.query(`create table bubble_members (
        bubble_id uuid not null references bubbles(id), user_id uuid not null references users(id), friend_id uuid,
        done_on date, stars_earned int, updated_at timestamptz(3) not null default now()
      )`);
      await client.query(`create table pip_changes (
        id uuid primary key default gen_random_uuid(), reason text not null,
        constraint pip_changes_reason check (reason in ('new_friend'))
      )`);
      const [you, someone, sam, text, run, undone] = Array.from({ length: 6 }, () => randomUUID());
      await client.query("insert into users values ($1, 'Europe/Paris', 40), ($2, 'Pacific/Honolulu', 0)", [you, someone]);
      await client.query("insert into bubbles values ($1, 'text'), ($2, 'play'), ($3, 'call')", [text, run, undone]);
      // Sam's Text promise kept with its bonus (10 + 5); a run for yourself whose words were already paid that day
      // (0); a call that was undone (no stars).
      await client.query(
        `insert into bubble_members (bubble_id, user_id, friend_id, done_on, stars_earned) values
           ($1, $4, $5, '2026-12-10', 15), ($2, $4, null, '2026-12-11', 0), ($3, $4, $5, null, null)`,
        [text, run, undone, you, sam],
      );
      // CREATE INDEX CONCURRENTLY can't run inside a transaction, and this test needs one to undo itself.
      await client.query(migration.replaceAll("CONCURRENTLY ", ""));

      const rows = await client.query(
        `select user_id, friend_id, bubble_id, reason, worth, amount, kind, source, day::text from star_events
         order by source, amount desc`,
      );
      expect(rows.rows).toEqual([
        { user_id: you, friend_id: sam, bubble_id: text, reason: "kind", worth: 15, amount: 15, kind: "text", source: "bubble", day: "2026-12-10" },
        { user_id: you, friend_id: null, bubble_id: run, reason: "kind", worth: 0, amount: 0, kind: "play", source: "bubble", day: "2026-12-11" },
        { user_id: you, friend_id: null, bubble_id: null, reason: "kind", worth: 40, amount: 40, kind: null, source: "wiped", day: null },
      ]);
      // The total today's code works out (stars_from_wiped plus every stars_earned) is the ledger's.
      const totals = await client.query(
        `select u.id,
                (u.stars_from_wiped + coalesce((select sum(p.stars_earned) from bubble_members p where p.user_id = u.id), 0))::int as was,
                coalesce((select sum(e.amount) from star_events e where e.user_id = u.id), 0)::int as now
         from users u order by u.stars_from_wiped desc`,
      );
      expect(totals.rows).toEqual([
        { id: you, was: 55, now: 55 },
        { id: someone, was: 0, now: 0 },
      ]);
    } finally {
      await client.query("rollback");
      client.release();
    }
  });
  // A friend or bubble deleted for good while the release before still serves, at the moment of the copy. Break: the
  // copy reading the bubble before the delete commits, then its foreign key refusing it and stopping the deploy halfway.
  it("keeps the stars of a bubble deleted at the same moment, as a wipe does", async () => {
    const migration = await readFile(new URL("../../prisma/migrations/0013_stars_streak/migration.sql", import.meta.url), "utf8");
    // The copy and what follows it, up to the foreign keys checked.
    const backfill = /INSERT INTO "star_events"[\s\S]*?VALIDATE CONSTRAINT "star_events_bubble_id_fkey";/.exec(migration)?.[0] ?? "";
    const [deleting, copying] = [new pg.Client(process.env.DATABASE_URL), new pg.Client(process.env.DATABASE_URL)];
    await Promise.all([deleting.connect(), copying.connect()]);
    const [you, lunch] = [randomUUID(), randomUUID()];
    try {
      // Committed tables in a schema of their own, as the copy and the delete are two connections; dropped after.
      for (const c of [deleting, copying]) await c.query("set search_path to stars_race");
      await pool.query(`create schema stars_race;
        create table stars_race.users (id uuid primary key, time_zone text not null, stars_from_wiped int not null default 0);
        create table stars_race.bubbles (id uuid primary key, counts_as text not null);
        create table stars_race.bubble_members (bubble_id uuid not null references stars_race.bubbles(id) on delete cascade,
          user_id uuid not null references stars_race.users(id), friend_id uuid, done_on date, stars_earned int,
          updated_at timestamptz(3) not null default now());
        create table stars_race.star_events (user_id uuid not null, friend_id uuid, bubble_id uuid, reason text,
          worth int, amount int, kind text, source text, day date, created_at timestamptz(3))`);
      await pool.query("insert into stars_race.users values ($1, 'Europe/Paris', 0)", [you]);
      await pool.query("insert into stars_race.bubbles values ($1, 'meet_up')", [lunch]);
      await pool.query("insert into stars_race.bubble_members (bubble_id, user_id, done_on, stars_earned) values ($1, $2, '2026-12-10', 80)", [lunch, you]);

      await deleting.query("begin");
      await deleting.query("delete from bubbles where id = $1", [lunch]);
      const pid = (await copying.query<{ pid: number }>("select pg_backend_pid() as pid")).rows[0]?.pid;
      const copied = copying.query(backfill).then(
        () => "copied",
        (e: unknown) => (e instanceof Error ? e.message : String(e)),
      );
      // The copy has read the bubble and is waiting on the delete.
      for (let i = 0; i < 200; i++) {
        const waiting = await pool.query("select 1 from pg_stat_activity where pid = $1 and wait_event_type = 'Lock'", [pid]);
        if (waiting.rowCount === 1) break;
        await new Promise((resolve) => setTimeout(resolve, 10));
      }
      await deleting.query("commit");
      expect(await copied).toBe("copied");
      expect((await pool.query("select bubble_id, amount from stars_race.star_events")).rows).toEqual([{ bubble_id: null, amount: 80 }]);
    } finally {
      await deleting.query("rollback").catch(() => undefined);
      await Promise.all([deleting.end(), copying.end()]);
      await pool.query("drop schema if exists stars_race cascade");
    }
  });
});
