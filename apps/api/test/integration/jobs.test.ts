import { randomUUID } from "node:crypto";
import pg from "pg";
import { afterAll, describe, expect, it } from "vitest";
import { NUDGES_JOB, PINGS_JOB, READ_LINES_JOB, SETTLE_JOB, startJobs, WIPE_JOB } from "../../src/modules/jobs/boss.js";
import { assertTestDatabase } from "../support/database.js";

const client = new pg.Client({ connectionString: process.env.DATABASE_URL });

afterAll(async () => {
  await client.end();
});

describe("the job queue", () => {
  it("starts against the same Postgres, keeps its own schema, and stops", async () => {
    const errors: Error[] = [];
    const read: string[] = [];
    // Someone with more lines than one run takes.
    const many = randomUUID();
    const jobs = await startJobs(
      assertTestDatabase(process.env.DATABASE_URL),
      (error) => errors.push(error),
      () => Promise.resolve(),
      () => Promise.resolve(),
      () => Promise.resolve(),
      () => Promise.resolve(),
      (userId) => {
        read.push(userId);
        return Promise.resolve(userId === many);
      },
    );
    expect(jobs.running()).toBe(true);

    await client.connect();
    const schema = await client.query("select 1 from information_schema.schemata where schema_name = 'pgboss'");
    expect(schema.rowCount).toBe(1);
    // The wipe of Recently deleted is scheduled, hourly (spec F4). Break: the schedule left out of startJobs.
    const wipe = await client.query("select cron from pgboss.schedule where name = $1", [WIPE_JOB]);
    expect(wipe.rows).toEqual([{ cron: "0 * * * *" }]);
    // The nightly nudges, hourly at :05 UTC (specs/006-nudges). Break: the schedule left out of startJobs.
    const nudges = await client.query("select cron from pgboss.schedule where name = $1", [NUDGES_JOB]);
    expect(nudges.rows).toEqual([{ cron: "5 * * * *" }]);
    // Settling, hourly at :15 UTC (F7: a day settles within the hour after 3 AM). Break: the schedule left out.
    const settle = await client.query("select cron from pgboss.schedule where name = $1", [SETTLE_JOB]);
    expect(settle.rows).toEqual([{ cron: "15 * * * *" }]);
    // Reminders' pings, each minute (specs/012-reminders plan.md), one run at a time. Break: hourly like the others (a
    // ping up to an hour late), or two runs alongside.
    const pings = await client.query(
      "select s.cron, q.policy, q.retry_limit from pgboss.schedule s join pgboss.queue q on q.name = s.name where s.name = $1",
      [PINGS_JOB],
    );
    expect(pings.rows).toEqual([{ cron: "* * * * *", policy: "singleton", retry_limit: 0 }]);
    // One run at a time and no retry by pg-boss, so a slow night is never run twice alongside. Break: the queue's
    // defaults (15 minutes, then a second run while the first is still asking Claude).
    const queue = await client.query(
      "select policy, retry_limit, expire_seconds from pgboss.queue where name = $1",
      [NUDGES_JOB],
    );
    expect(queue.rows).toEqual([{ policy: "singleton", retry_limit: 0, expire_seconds: 3300 }]);
    // Notes' reading call (specs/015-notes): a job per person a few seconds after a save, at most one a minute: a
    // second ask in the same minute waits for the next, and a third adds nothing. Break: each save reading at once (a
    // call per keystroke pause), or asks after the first dropped (lines saved then never read).
    const someone = randomUUID();
    await Promise.all([jobs.readSoon(someone), jobs.readSoon(someone), jobs.readSoon(someone)]);
    // Each in the person's group, read one at a time (from /code-review: a slow call and the next never overlap).
    const waiting = await client.query<{ later: boolean; group_id: string }>(
      `select start_after > now() + interval '1 second' as later, group_id from pgboss.job
       where name = $1 and singleton_key = $2 order by start_after`,
      [READ_LINES_JOB, someone],
    );
    expect(waiting.rows).toEqual([
      { later: false, group_id: someone },
      { later: true, group_id: someone },
    ]);
    for (let tries = 0; tries < 50 && read.length === 0; tries += 1) await new Promise((resolve) => setTimeout(resolve, 200));
    expect(read).toEqual([someone]);
    // A run with lines left asks for the next (specs/015-notes, "When"). Break: the rest waiting for another save.
    await jobs.readSoon(many);
    const next = async () =>
      (await client.query("select 1 from pgboss.job where name = $1 and singleton_key = $2 and state = 'created'", [READ_LINES_JOB, many])).rowCount;
    for (let tries = 0; tries < 50 && !(read.includes(many) && (await next()) === 1); tries += 1) await new Promise((resolve) => setTimeout(resolve, 200));
    expect([read, await next()]).toEqual([[someone, many], 1]);

    await jobs.stop();
    expect(jobs.running()).toBe(false);
    expect(errors).toEqual([]);
  });
});
