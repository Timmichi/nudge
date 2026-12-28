import pg from "pg";
import { beforeAll } from "vitest";
import { assertTestDatabase } from "./database.js";

// Runs before each integration test file: ends the repeats that earlier files left running. The hourly job goes through
// everyone with a running repeat, and all the files of a run share one database, so its tests got slower with every
// test added elsewhere, until they passed the 5-second limit.
beforeAll(async () => {
  const db = new pg.Client({ connectionString: assertTestDatabase(process.env.DATABASE_URL) });
  await db.connect();
  try {
    await db.query("update regulars set ended_at = now() where ended_at is null");
  } finally {
    await db.end();
  }
});
