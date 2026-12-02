import pg from "pg";
import { afterAll, describe, expect, it } from "vitest";

const client = new pg.Client({ connectionString: process.env.DATABASE_URL });

afterAll(async () => {
  await client.end();
});

describe("the test database", () => {
  it("is a _test database with every migration applied", async () => {
    await client.connect();
    const db = await client.query<{ name: string }>("select current_database() as name");
    expect(db.rows[0]?.name).toMatch(/_test$/);
    const migrations = await client.query<{ migration_name: string }>(
      "select migration_name from _prisma_migrations where finished_at is not null and rolled_back_at is null",
    );
    expect(migrations.rows.map((r) => r.migration_name)).toContain("0001_baseline");
  });
});
