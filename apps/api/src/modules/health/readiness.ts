import { readdirSync } from "node:fs";
import type pg from "pg";

// Returns what is missing for the API to serve traffic; an empty list means ready.
export type ReadinessCheck = () => Promise<string[]>;

// Ready when the database answers and every migration shipped with this build has finished.
// The deploy runs migrations first, then waits for this before sending traffic (spec section 12).
export function databaseReadiness(pool: pg.Pool, migrationsDir: string): ReadinessCheck {
  const shipped = readdirSync(migrationsDir, { withFileTypes: true })
    .filter((entry) => entry.isDirectory())
    .map((entry) => entry.name);

  return async () => {
    try {
      await pool.query("select 1");
    } catch {
      return ["database_unreachable"];
    }
    let applied: Set<string>;
    try {
      const result = await pool.query<{ migration_name: string }>(
        "select migration_name from _prisma_migrations where finished_at is not null and rolled_back_at is null",
      );
      applied = new Set(result.rows.map((row) => row.migration_name));
    } catch (error) {
      // 42P01: the migrations table doesn't exist yet, so nothing has been applied.
      if (error instanceof Error && "code" in error && error.code === "42P01") return ["migrations_pending"];
      return ["database_unreachable"];
    }
    return shipped.every((name) => applied.has(name)) ? [] : ["migrations_pending"];
  };
}
