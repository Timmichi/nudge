import { randomUUID } from "node:crypto";
import pg from "pg";
import { afterAll, beforeAll, describe, expect, it } from "vitest";
import { testAccounts, type TestAccounts } from "../support/accounts.js";

// run-nudges, Next day and Start over (specs/006-nudges "The rules" and "The API"), end to end against the real
// database with the clock faked. The real day is Sat Dec 12 2026 in New York. Noah is weekly and added Sun Dec 6: due
// Sun Dec 13, so his rhythm nudge shows from Fri Dec 11 (a weekly rhythm shows 2 days early).
const pool = new pg.Pool({ connectionString: process.env.DATABASE_URL, max: 2 });
let staging: TestAccounts;
let production: TestAccounts;
const SAT_3PM = new Date("2026-12-12T20:00:00Z");

beforeAll(async () => {
  staging = await testAccounts(pool, { stagingRoutes: true });
  production = await testAccounts(pool);
  staging.clock.now = SAT_3PM;
});
afterAll(async () => {
  await staging.app.close();
  await production.app.close();
  await pool.end();
});

async function you(accounts: TestAccounts): Promise<{ id: string; authorization: string }> {
  const a = await accounts.account();
  await accounts.app.inject({
    method: "PUT",
    url: "/v1/me",
    headers: { authorization: a.authorization },
    payload: { timeZone: "America/New_York" },
  });
  return a;
}

// A weekly friend added at noon on `addedOn` in New York.
async function weeklyFriend(userId: string, name: string, addedOn = "2026-12-06"): Promise<string> {
  const friend = await pool.query<{ id: string }>(
    `insert into friends (user_id, name, first_name, rhythm_days, created_at)
     values ($1, $2, $2, 7, $3::date + time '17:00' at time zone 'UTC') returning id`,
    [userId, name, addedOn],
  );
  return friend.rows[0]?.id ?? "";
}

const post = (accounts: TestAccounts, authorization: string, path: string) =>
  accounts.app.inject({ method: "POST", url: `/v1/debug/${path}`, headers: { authorization } });
const daysAhead = async (userId: string): Promise<number | undefined> =>
  (await pool.query<{ n: number }>("select days_ahead as n from users where id = $1", [userId])).rows[0]?.n;

describe("the staging-only nudge routes", () => {
  // Break: registering them whatever APP_ENV says, or trusting something the app sends to open them.
  it("are 404 in production", async () => {
    const a = await you(production);
    for (const path of ["run-nudges", "next-day", "start-over"]) {
      const answer = await production.app.inject({
        method: "POST",
        url: `/v1/debug/${path}`,
        headers: { authorization: a.authorization, "x-app-env": "staging" },
      });
      expect(answer.statusCode).toBe(404);
    }
    expect(await daysAhead(a.id)).toBe(0);
  });

  // Break: run-nudges preparing tomorrow (nothing to see now), or Next day not running that night's job.
  it("run today's job, and Next day steps a day and runs that night's", async () => {
    const a = await you(staging);
    const noah = await weeklyFriend(a.id, "Noah", "2026-12-08"); // due Tue Dec 15, shows from Sun Dec 13
    expect((await post(staging, a.authorization, "run-nudges")).json()).toEqual({ made: [] });

    const next = await post(staging, a.authorization, "next-day");
    expect(next.statusCode).toBe(200);
    expect(next.json()).toEqual({ today: "2026-12-13" });
    const today = await staging.app.inject({ method: "GET", url: "/v1/today", headers: { authorization: a.authorization } });
    expect(today.json<{ days: { date: string }[] }>().days[0]?.date).toBe("2026-12-13");
    const made = await pool.query<{ friend_id: string; day: string; due_on: string }>(
      `select p.friend_id, b.day::text as day, b.due_on::text as due_on
       from bubble_members p join bubbles b on b.id = p.bubble_id where p.user_id = $1`,
      [a.id],
    );
    expect(made.rows).toEqual([{ friend_id: noah, day: "2026-12-13", due_on: "2026-12-15" }]);
    // Running it again makes nothing twice.
    expect((await post(staging, a.authorization, "run-nudges")).json()).toEqual({ made: [] });
  });

  // Break: +7 jumping to the seventh day and running only its night (Noah's nudge from Mon Dec 14 and Sam's from Thu
  // Dec 17 never made, or made with the wrong day), or taking more than 7 days.
  it("+7 days is seven Next days in a row", async () => {
    // Noah added Tue Dec 8: due Tue Dec 15, shows from Sun Dec 13. Sam added Sat Dec 12: due Sat Dec 19, shows from
    // Thu Dec 17.
    const made = async (userId: string) =>
      (
        await pool.query<{ name: string; day: string; due_on: string; kind: string }>(
          `select f.name, b.day::text as day, b.due_on::text as due_on, b.kind
           from bubble_members p join bubbles b on b.id = p.bubble_id join friends f on f.id = p.friend_id
           where p.user_id = $1 order by f.name, b.day`,
          [userId],
        )
      ).rows;
    const stepped = await you(staging);
    const jumped = await you(staging);
    for (const a of [stepped, jumped]) {
      await weeklyFriend(a.id, "Noah", "2026-12-08");
      await weeklyFriend(a.id, "Sam", "2026-12-12");
    }

    let last = "";
    for (let night = 0; night < 7; night++) {
      last = (await post(staging, stepped.authorization, "next-day")).json<{ today: string }>().today;
    }
    const plusSeven = await post(staging, jumped.authorization, "next-day?days=7");

    expect(plusSeven.statusCode).toBe(200);
    expect(plusSeven.json()).toEqual({ today: "2026-12-19" });
    expect(last).toBe("2026-12-19");
    expect(await daysAhead(jumped.id)).toBe(7);
    expect(await made(jumped.id)).toEqual(await made(stepped.id));
    expect((await made(jumped.id)).map(({ name, day }) => [name, day])).toEqual([
      ["Noah", "2026-12-13"],
      ["Sam", "2026-12-17"],
    ]);

    const tooFar = await post(staging, jumped.authorization, "next-day?days=8");
    expect(tooFar.statusCode).toBe(400);
    expect(await daysAhead(jumped.id)).toBe(7);
  });

  // Break: Next day or Start over without the check, so pretend days reach someone else's bubble, or Start over
  // deletes your part of it.
  it("refuse Next day and Start over while you share a bubble with another account", async () => {
    const a = await you(staging);
    const b = await you(staging);
    const bubble = await pool.query<{ id: string }>(
      "insert into bubbles (kind, text, counts_as, day) values ('promise', 'Dinner', 'meet_up', '2026-12-12') returning id",
    );
    await pool.query("insert into bubble_members (bubble_id, user_id, friend_id) values ($1, $2, $3), ($1, $4, $5)", [
      bubble.rows[0]?.id,
      a.id,
      await weeklyFriend(a.id, "Noah"),
      b.id,
      await weeklyFriend(b.id, "Sam"),
    ]);
    const answer = await post(staging, a.authorization, "next-day");
    expect(answer.statusCode).toBe(409);
    expect(answer.json()).toEqual({ error: "shares_bubbles" });
    expect(await daysAhead(a.id)).toBe(0);
    const over = await post(staging, a.authorization, "start-over");
    expect(over.statusCode).toBe(409);
    expect(over.json()).toEqual({ error: "shares_bubbles" });
    const members = await pool.query("select 1 from bubble_members where bubble_id = $1", [bubble.rows[0]?.id]);
    expect(members.rowCount).toBe(2);
  });

  // Break: Start over leaving anything dated on a pretend day (the catch-up, its change, the break started then,
  // nudges_made_for), or clearing what should stay (a real break, the friends).
  it("start over: nothing of yours is dated after the real today but a kept break", async () => {
    const a = await you(staging);
    const noah = await weeklyFriend(a.id, "Noah");
    const sam = await weeklyFriend(a.id, "Sam");
    const priya = await weeklyFriend(a.id, "Priya");
    // Sam's break started on the real Thu Dec 10, back on Sun Dec 20: it stays.
    await pool.query("update friends set break_started_on = '2026-12-10', break_until = '2026-12-20' where id = $1", [sam]);
    const headers = { authorization: a.authorization };

    // Two pretend days on, Mon Dec 14: a catch-up with Noah and a break from Priya.
    await post(staging, a.authorization, "next-day");
    await post(staging, a.authorization, "next-day");
    const caughtUp = await staging.app.inject({
      method: "POST",
      url: `/v1/friends/${noah}/caught-up`,
      headers,
      payload: { id: randomUUID(), countsAs: "call" },
    });
    expect(caughtUp.statusCode).toBe(201);
    const onBreak = await staging.app.inject({
      method: "PUT",
      url: `/v1/friends/${priya}/break`,
      headers,
      payload: { until: "2026-12-28" },
    });
    expect(onBreak.statusCode).toBe(200);

    const over = await post(staging, a.authorization, "start-over");
    expect(over.statusCode).toBe(200);
    expect(over.json()).toEqual({ today: "2026-12-12" });

    const dates = await pool.query<{ what: string; date: string }>(
      `select 'day' as what, b.day::text as date from bubble_members p join bubbles b on b.id = p.bubble_id
         where p.user_id = $1 and b.day is not null
       union all select 'due_on', b.due_on::text from bubble_members p join bubbles b on b.id = p.bubble_id
         where p.user_id = $1 and b.due_on is not null
       union all select 'first_day', b.first_day::text from bubble_members p join bubbles b on b.id = p.bubble_id
         where p.user_id = $1 and b.first_day is not null
       union all select 'done_on', done_on::text from bubble_members where user_id = $1 and done_on is not null
       union all select 'promised_on', promised_on::text from bubble_members where user_id = $1 and promised_on is not null
       union all select 'last_caught_up_on', last_caught_up_on::text from friends
         where user_id = $1 and last_caught_up_on is not null
       union all select 'rhythm_due_on', rhythm_due_on::text from friends where user_id = $1 and rhythm_due_on is not null
       union all select 'break_started_on', break_started_on::text from friends
         where user_id = $1 and break_started_on is not null
       union all select 'break_until', break_until::text from friends where user_id = $1 and break_until is not null
       union all select 'nudges_made_for', nudges_made_for::text from users where id = $1 and nudges_made_for is not null`,
      [a.id],
    );
    expect(dates.rows.filter((d) => d.date > "2026-12-12")).toEqual([{ what: "break_until", date: "2026-12-20" }]);
    // Today's job ran, and made nothing: every clock starts again today, so Noah and Priya (her break went with its
    // pretend day) are due in a week, and Sam is on a break.
    expect(dates.rows.filter((d) => d.what === "nudges_made_for")).toEqual([{ what: "nudges_made_for", date: "2026-12-12" }]);
    const nudges = await pool.query("select 1 from bubble_members where user_id = $1", [a.id]);
    expect(nudges.rowCount).toBe(0);
    const changes = await pool.query("select 1 from bubble_changes where user_id = $1", [a.id]);
    expect(changes.rowCount).toBe(0);
    expect(await daysAhead(a.id)).toBe(0);
    const friends = await pool.query("select 1 from friends where user_id = $1", [a.id]);
    expect(friends.rowCount).toBe(3);
  });

  // Start over gives every friend a fresh clock on the real day, as if you added them then, so a weekly friend is due
  // in 7 days however long ago you really added them (Tim, 2026-12-15). Break: counting from the stored added day,
  // which the samples move 400 days back (a weekly friend read "394 days overdue" on staging), or from the real one,
  // which leaves a friend more overdue after every Start over.
  it("start over: every friend's clock starts again on the real day, in the order you added them", async () => {
    const a = await you(staging);
    const headers = { authorization: a.authorization };
    // Priya added 400 days back, as the samples leave a friend; Noah on Sun Dec 6. Both weekly.
    const priya = await weeklyFriend(a.id, "Priya", "2025-11-07");
    const noah = await weeklyFriend(a.id, "Noah");
    await post(staging, a.authorization, "next-day");
    expect((await post(staging, a.authorization, "start-over")).statusCode).toBe(200);

    const read = async (id: string) =>
      (await staging.app.inject({ method: "GET", url: `/v1/friends/${id}`, headers })).json<{
        rhythmDays: number;
        rhythmDueOn: string;
        status: string;
      }>();
    // Started over on Sat Dec 12: both due Sat Dec 19.
    expect([(await read(priya)).rhythmDueOn, (await read(noah)).rhythmDueOn]).toEqual(["2026-12-19", "2026-12-19"]);
    // Seven Next days make Noah due today; an eighth, overdue.
    for (let i = 0; i < 7; i++) await post(staging, a.authorization, "next-day");
    expect((await read(noah)).status).toBe("Rhythm due today");
    await post(staging, a.authorization, "next-day");
    expect((await read(noah)).status).toBe("Rhythm 1 day overdue");

    // They keep the order you added them in: the samples' first friend, who gets the monthly rhythm, is still Priya.
    expect((await staging.app.inject({ method: "POST", url: "/v1/debug/sample-today", headers })).statusCode).toBe(201);
    expect([(await read(priya)).rhythmDays, (await read(noah)).rhythmDays]).toEqual([30, 7]);
  });

  // Repeats are made 7 days ahead by an hourly job, which pretend days can outrun. Break: 9 days on, "Take vitamins, every
  // day" has nothing today, or a day without one is left behind after Start over.
  it("next day makes that day's repeating reminders too", async () => {
    const a = await you(staging);
    const headers = { authorization: a.authorization };
    const payload = { actionId: randomUUID(), makes: "reminder", friendIds: [], text: "Take vitamins", repeat: { every: "day", startsOn: "2026-12-12" } };
    expect((await staging.app.inject({ method: "POST", url: "/v1/regulars", headers, payload })).statusCode).toBe(201);
    for (const path of ["next-day?days=7", "next-day?days=2"]) expect((await post(staging, a.authorization, path)).statusCode).toBe(200);
    const today = await staging.app.inject({ method: "GET", url: "/v1/today", headers });
    expect(today.json<{ reminders: { day: string }[] }>().reminders.map(({ day }) => day)).toEqual(["2026-12-21"]);
    const made = await pool.query<{ day: string }>("select day::text as day from reminders where user_id = $1 order by day", [a.id]);
    expect(made.rows.map(({ day }) => day)).toEqual(Array.from({ length: 17 }, (_, i) => `2026-12-${String(12 + i)}`));
  });

  // Break: next week's promises pinging a week early at 9 AM on staging, as one saved more than 7 days ahead does.
  it("next day gives a repeating promise's new dates their usual ping", async () => {
    const a = await you(staging);
    const headers = { authorization: a.authorization };
    const june = await weeklyFriend(a.id, "June");
    const payload = {
      actionId: randomUUID(), makes: "promise", friendIds: [june], text: "Gym", countsAs: "meet_up", time: "18:00",
      repeat: { every: "week", weekdays: [2], startsOn: "2026-12-12" },
    };
    expect((await staging.app.inject({ method: "POST", url: "/v1/regulars", headers, payload })).statusCode).toBe(201);
    expect((await post(staging, a.authorization, "next-day?days=3")).statusCode).toBe(200);
    const pings = await pool.query<{ ping: string }>(
      `select p.day || ' ' || to_char(p.time, 'HH24:MI') as ping from reminder_pings p join reminders r on r.id = p.reminder_id
       where r.user_id = $1 order by 1`,
      [a.id],
    );
    expect(pings.rows.map(({ ping }) => ping)).toEqual(["2026-12-15 17:00", "2026-12-22 17:00"]);
  });

  // A friend you add after Start over comes after the friends you had, so the samples' first friend stays your
  // oldest. Break: starting their clocks later in the day than you pressed it (noon, say), which puts a friend added at
  // 7 AM ahead of them. Your time zone is picked so it's morning where you are (4 to 10 AM), whenever this runs.
  it("start over: a friend added afterwards comes after the friends you had", async () => {
    const now = new Date();
    const hourIn = (timeZone: string) =>
      Number(new Intl.DateTimeFormat("en-US", { timeZone, hour: "numeric", hourCycle: "h23" }).format(now));
    const zone = Intl.supportedValuesOf("timeZone").find((z) => hourIn(z) >= 4 && hourIn(z) <= 10) ?? "none";
    const a = await staging.account();
    const headers = { authorization: a.authorization };
    expect((await staging.app.inject({ method: "PUT", url: "/v1/me", headers, payload: { timeZone: zone } })).statusCode).toBe(200);
    staging.clock.now = now;
    try {
      const priya = await weeklyFriend(a.id, "Priya", "2025-11-07");
      expect((await post(staging, a.authorization, "start-over")).statusCode).toBe(200);
      const added = await staging.app.inject({ method: "POST", url: "/v1/friends", headers, payload: { firstName: "Alex", rhythmDays: 7 } });
      const alex = added.json<{ id: string }>().id;
      expect((await staging.app.inject({ method: "POST", url: "/v1/debug/sample-today", headers })).statusCode).toBe(201);
      const rhythm = async (id: string) =>
        (await staging.app.inject({ method: "GET", url: `/v1/friends/${id}`, headers })).json<{ rhythmDays: number }>().rhythmDays;
      // With two friends, the first gets the samples' monthly rhythm and the second the weekly one.
      expect([await rhythm(priya), await rhythm(alex)]).toEqual([30, 7]);
    } finally {
      staging.clock.now = SAT_3PM;
    }
  });
});
