import { readdirSync } from "node:fs";
import type pg from "pg";

// Returns what is missing for the API to serve traffic; an empty list means ready.
export type ReadinessCheck = () => Promise<string[]>;

// Ready when the database answers and every migration shipped with this build has finished.
// The deploy runs migrations first, then waits for this before sending traffic (spec section 12).
// Every failure is passed to onError, so the log says the real cause (a password, a permission, a timeout).
export function databaseReadiness(pool: pg.Pool, migrationsDir: string, onError: (error: unknown) => void): ReadinessCheck {
  // Read once at startup. A missing or unreadable folder doesn't crash the server: it stays "not ready",
  // and the cause is logged on each check.
  let shipped: string[] = [];
  let folderProblem: { status: string; error: unknown } | null = null;
  try {
    shipped = readdirSync(migrationsDir, { withFileTypes: true })
      .filter((entry) => entry.isDirectory())
      .map((entry) => entry.name);
  } catch (error) {
    const missing = error instanceof Error && "code" in error && error.code === "ENOENT";
    folderProblem = { status: missing ? "migrations_missing" : "migrations_unreadable", error };
  }

  return async () => {
    if (folderProblem !== null) {
      onError(folderProblem.error);
      return [folderProblem.status];
    }
    // A build with no migrations folder contents was packaged wrong: never call that ready.
    if (shipped.length === 0) return ["migrations_missing"];
    try {
      await pool.query("select 1");
    } catch (error) {
      onError(error);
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
      // The database answered but the migrations can't be read (a permission, a timeout): not an outage.
      onError(error);
      return ["migrations_unreadable"];
    }
    return shipped.every((name) => applied.has(name)) ? [] : ["migrations_pending"];
  };
}
