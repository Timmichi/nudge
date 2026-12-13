import pg from "pg";
import { afterAll, describe, expect, it } from "vitest";
import { NUDGES_JOB, startJobs, WIPE_JOB } from "../../src/modules/jobs/boss.js";
import { assertTestDatabase } from "../support/database.js";

const client = new pg.Client({ connectionString: process.env.DATABASE_URL });

afterAll(async () => {
  await client.end();
});

describe("the job queue", () => {
  it("starts against the same Postgres, keeps its own schema, and stops", async () => {
    const errors: Error[] = [];
    const jobs = await startJobs(
      assertTestDatabase(process.env.DATABASE_URL),
      (error) => errors.push(error),
      () => Promise.resolve(),
      () => Promise.resolve(),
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

    await jobs.stop();
    expect(jobs.running()).toBe(false);
    expect(errors).toEqual([]);
  });
});
