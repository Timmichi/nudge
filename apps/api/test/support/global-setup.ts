import { execFileSync } from "node:child_process";
import pg from "pg";
import { assertTestDatabase, LOCAL_TEST_DATABASE_URL } from "./database.js";

// Runs once before the integration tests: refuse anything but a _test database, ask the database its
// real name to be sure, then apply every migration.
export default async function setup(): Promise<void> {
  const url = assertTestDatabase(process.env.DATABASE_URL ?? LOCAL_TEST_DATABASE_URL);
  process.env.DATABASE_URL = url;
  const client = new pg.Client({ connectionString: url });
  await client.connect();
  try {
    const result = await client.query<{ name: string }>("select current_database() as name");
    const actual = result.rows[0]?.name ?? "";
    if (!actual.endsWith("_test")) {
      throw new Error(`Tests refuse to run: connected to "${actual}", which doesn't end in _test.`);
    }
  } finally {
    await client.end();
  }
  execFileSync("pnpm", ["exec", "prisma", "migrate", "deploy"], { stdio: "inherit", env: process.env });
}
