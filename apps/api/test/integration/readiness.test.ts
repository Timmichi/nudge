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
const ignore = (): void => undefined;

afterAll(async () => {
  await pool.end();
  rmSync(scratch, { recursive: true, force: true });
});

describe("the database readiness check", () => {
  it("is ready when the database answers and every migration is applied", async () => {
    expect(await databaseReadiness(pool, migrationsDir, ignore)()).toEqual([]);
  });

  it("reports migrations_pending when this build ships a migration the database doesn't have", async () => {
    cpSync(migrationsDir, scratch, { recursive: true });
    mkdirSync(join(scratch, "9999_not_applied"));
    expect(await databaseReadiness(pool, scratch, ignore)()).toEqual(["migrations_pending"]);
  });

  it("reports migrations_pending on a database that has never been migrated", async () => {
    // A schema with no _prisma_migrations table looks like a database nothing has been applied to.
    await pool.query("create schema if not exists readiness_empty");
    const fresh = new pg.Pool({ connectionString: process.env.DATABASE_URL, max: 1, options: "-c search_path=readiness_empty" });
    try {
      expect(await databaseReadiness(fresh, migrationsDir, ignore)()).toEqual(["migrations_pending"]);
    } finally {
      await fresh.end();
    }
  });

  it("reports migrations_unreadable, and passes on the cause, when the migrations can't be read", async () => {
    await pool.query("drop role if exists readiness_no_access");
    await pool.query("create role readiness_no_access login password 'local-test-only'");
    const target = new URL(process.env.DATABASE_URL ?? "");
    target.username = "readiness_no_access";
    target.password = "local-test-only";
    const limited = new pg.Pool({ connectionString: target.toString(), max: 1 });
    const seen: unknown[] = [];
    try {
      expect(await databaseReadiness(limited, migrationsDir, (error) => seen.push(error))()).toEqual(["migrations_unreadable"]);
      expect(String(seen[0])).toMatch(/permission denied/);
    } finally {
      await limited.end();
      await pool.query("drop role readiness_no_access");
    }
  });

  it("reports migrations_missing when the build ships no migrations", async () => {
    const empty = mkdtempSync(join(tmpdir(), "nudge-no-migrations-"));
    try {
      expect(await databaseReadiness(pool, empty, ignore)()).toEqual(["migrations_missing"]);
    } finally {
      rmSync(empty, { recursive: true, force: true });
    }
  });

  it("reports migrations_missing, without crashing, when the build has no migrations folder", async () => {
    const seen: unknown[] = [];
    const check = databaseReadiness(pool, join(scratch, "does-not-exist"), (error) => seen.push(error));
    expect(await check()).toEqual(["migrations_missing"]);
    expect(String(seen[0])).toMatch(/ENOENT/);
  });

  it("reports database_unreachable when nothing answers", async () => {
    const nowhere = new pg.Pool({ connectionString: "postgresql://nudge:x@127.0.0.1:1/nudge_test", connectionTimeoutMillis: 1000 });
    try {
      expect(await databaseReadiness(nowhere, migrationsDir, ignore)()).toEqual(["database_unreachable"]);
    } finally {
      await nowhere.end();
    }
  });
});
