import { fileURLToPath } from "node:url";
import pg from "pg";
import { buildApp, logRedaction } from "./app.js";
import { databaseReadiness } from "./modules/health/readiness.js";

function required(name: string, example: string): string {
  const value = process.env[name];
  if (value === undefined || value === "") throw new Error(`${name} is not set. ${example}`);
  return value;
}

const supabaseUrl = required("SUPABASE_URL", "It is the Supabase project's URL, e.g. https://abcd.supabase.co.");
const databaseUrl = required("DATABASE_URL", "It is the Postgres connection string Railway provides.");
const port = Number(process.env.PORT ?? 3000);

const pool = new pg.Pool({ connectionString: databaseUrl, max: 5, connectionTimeoutMillis: 5000 });
// The migrations folder ships next to the code: apps/api/prisma/migrations from src/ or dist/.
const migrationsDir = fileURLToPath(new URL("../prisma/migrations", import.meta.url));

const ready = databaseReadiness(pool, migrationsDir, (error) => {
  app.log.warn({ err: error }, "readiness check failed");
});
const app = buildApp({ auth: { supabaseUrl }, ready }, { logger: { redact: logRedaction } });
// An idle connection the database drops (restart, failover) must not crash the server: log it, and
// /health/ready reports database_unreachable until the database answers again.
pool.on("error", (error) => {
  app.log.warn({ err: error }, "database connection dropped");
});
app.addHook("onClose", async () => {
  await pool.end();
});

await app.listen({ port, host: "0.0.0.0" });
