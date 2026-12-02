import pg from "pg";
import { afterAll, describe, expect, it } from "vitest";
import { startJobs } from "../../src/modules/jobs/boss.js";
import { assertTestDatabase } from "../support/database.js";

const client = new pg.Client({ connectionString: process.env.DATABASE_URL });

afterAll(async () => {
  await client.end();
});

describe("the job queue", () => {
  it("starts against the same Postgres, keeps its own schema, and stops", async () => {
    const errors: Error[] = [];
    const jobs = await startJobs(assertTestDatabase(process.env.DATABASE_URL), (error) => errors.push(error));
    expect(jobs.running()).toBe(true);

    await client.connect();
    const schema = await client.query("select 1 from information_schema.schemata where schema_name = 'pgboss'");
    expect(schema.rowCount).toBe(1);

    await jobs.stop();
    expect(jobs.running()).toBe(false);
    expect(errors).toEqual([]);
  });
});
