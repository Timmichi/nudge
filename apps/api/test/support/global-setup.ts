import { execFileSync } from "node:child_process";
import { assertTestDatabase, LOCAL_TEST_DATABASE_URL } from "./database.js";

// Runs once before the integration tests: refuse anything but a _test database, then apply every migration.
export default function setup(): void {
  const url = assertTestDatabase(process.env.DATABASE_URL ?? LOCAL_TEST_DATABASE_URL);
  process.env.DATABASE_URL = url;
  execFileSync("pnpm", ["exec", "prisma", "migrate", "deploy"], { stdio: "inherit", env: process.env });
}
