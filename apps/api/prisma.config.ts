import { defineConfig, env } from "prisma/config";

// DATABASE_URL comes from the environment: Railway sets it on deploy, and tests use a database ending in _test.
// No .env file is read. A missing DATABASE_URL stops with an error naming it.
export default defineConfig({
  schema: "prisma/schema.prisma",
  migrations: { path: "prisma/migrations" },
  datasource: { url: env("DATABASE_URL") },
});
