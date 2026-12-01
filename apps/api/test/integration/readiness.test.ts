import { cpSync, mkdirSync, mkdtempSync, rmSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { fileURLToPath } from "node:url";
import pg from "pg";
import { afterAll, describe, expect, it } from "vitest";
import { databaseReadiness } from "../../src/modules/health/readiness.js";

const migrationsDir = fileURLToPath(new URL("../../prisma/migrations", import.meta.url));
const pool = new pg.Pool({ connectionString: process.env.DATABASE_URL, max: 2 });
const scratch = mkdtempSync(join(tmpdir(), "nudge-migrations-"));

afterAll(async () => {
  await pool.end();
  rmSync(scratch, { recursive: true, force: true });
});

describe("the database readiness check", () => {
  it("is ready when the database answers and every migration is applied", async () => {
    expect(await databaseReadiness(pool, migrationsDir)()).toEqual([]);
  });

  it("reports migrations_pending when this build ships a migration the database doesn't have", async () => {
    cpSync(migrationsDir, scratch, { recursive: true });
    mkdirSync(join(scratch, "9999_not_applied"));
    expect(await databaseReadiness(pool, scratch)()).toEqual(["migrations_pending"]);
  });

  it("reports migrations_pending on a database that has never been migrated", async () => {
    // A schema with no _prisma_migrations table looks like a database nothing has been applied to.
    await pool.query("create schema if not exists readiness_empty");
    const fresh = new pg.Pool({ connectionString: process.env.DATABASE_URL, max: 1, options: "-c search_path=readiness_empty" });
    try {
      expect(await databaseReadiness(fresh, migrationsDir)()).toEqual(["migrations_pending"]);
    } finally {
      await fresh.end();
    }
  });

  it("reports database_unreachable when nothing answers", async () => {
    const nowhere = new pg.Pool({ connectionString: "postgresql://nudge:x@127.0.0.1:1/nudge_test", connectionTimeoutMillis: 1000 });
    try {
      expect(await databaseReadiness(nowhere, migrationsDir)()).toEqual(["database_unreachable"]);
    } finally {
      await nowhere.end();
    }
  });
});
