import { afterAll, describe, expect, it } from "vitest";
import { createDatabasePool } from "../../src/db.js";
import { assertTestDatabase } from "../support/database.js";

const pool = createDatabasePool(assertTestDatabase(process.env.DATABASE_URL));

afterAll(async () => {
  await pool.end();
});

describe("the database pool", () => {
  it("gives up on a query that hangs, instead of waiting forever", async () => {
    const started = Date.now();
    await expect(pool.query("select pg_sleep(30)")).rejects.toThrow();
    expect(Date.now() - started).toBeLessThan(6000);
  });

  it("still answers after a query timed out", async () => {
    const result = await pool.query<{ ok: number }>("select 1 as ok");
    expect(result.rows[0]?.ok).toBe(1);
  });
});
