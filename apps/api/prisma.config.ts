import { defineConfig } from "prisma/config";

// DATABASE_URL comes from the environment: Railway sets it on deploy, and tests use a database ending in _test.
// No .env file is read.
export default defineConfig({
  schema: "prisma/schema.prisma",
  migrations: { path: "prisma/migrations" },
  datasource: { url: process.env.DATABASE_URL ?? "" },
});
