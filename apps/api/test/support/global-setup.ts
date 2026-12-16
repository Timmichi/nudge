import { execFileSync } from "node:child_process";
import { randomBytes } from "node:crypto";
import pg from "pg";
import { assertTestDatabase, LOCAL_TEST_DATABASE_URL } from "./database.js";

// Runs once before the integration tests: refuse anything but a _test database, ask the database its real name to be
// sure, then make a fresh database beside it for this run and apply every migration there. A fresh one, because rows
// left by earlier runs pile up (the nightly job's tests walk every account, so a local database with weeks of runs in
// it timed tests out). It's dropped when the run ends; one left by a run that died is dropped by a later run.
export default async function setup(): Promise<() => Promise<void>> {
  const url = assertTestDatabase(process.env.DATABASE_URL ?? LOCAL_TEST_DATABASE_URL);
  const admin = new pg.Client({ connectionString: url });
  await admin.connect();
  let run: string;
  try {
    const result = await admin.query<{ name: string }>("select current_database() as name");
    const actual = result.rows[0]?.name ?? "";
    if (!actual.endsWith("_test")) {
      throw new Error(`Tests refuse to run: connected to "${actual}", which doesn't end in _test.`);
    }
    const prefix = `${actual.slice(0, -"_test".length)}_run_`;
    await dropLeftovers(admin, prefix);
    run = `${prefix}${randomBytes(4).toString("hex")}_test`;
    await admin.query(`create database ${admin.escapeIdentifier(run)}`);
  } finally {
    await admin.end();
  }
  const runUrl = new URL(url);
  runUrl.pathname = `/${run}`;
  process.env.DATABASE_URL = assertTestDatabase(runUrl.toString());
  // Held for the whole run, so another run sharing this Postgres sees it in use and leaves it alone.
  const held = new pg.Client({ connectionString: process.env.DATABASE_URL });
  await held.connect();
  execFileSync("pnpm", ["exec", "prisma", "migrate", "deploy"], { stdio: "inherit", env: process.env });

  return async () => {
    await held.end();
    const after = new pg.Client({ connectionString: url });
    await after.connect();
    try {
      await after.query(`drop database if exists ${after.escapeIdentifier(run)} with (force)`);
    } finally {
      await after.end();
    }
  };
}

// Run databases nobody is connected to: their run has ended without dropping them (a crash, Ctrl-C). One still in use
// (every live run holds a connection to its own) is left alone, and so is one someone connects to in between.
async function dropLeftovers(admin: pg.Client, prefix: string): Promise<void> {
  const left = await admin.query<{ name: string }>(
    `select d.datname as name from pg_database d
     where starts_with(d.datname, $1) and d.datname ~ '_[0-9a-f]{8}_test$'
       and not exists (select 1 from pg_stat_activity a where a.datname = d.datname)`,
    [prefix],
  );
  for (const { name } of left.rows) {
    try {
      await admin.query(`drop database if exists ${admin.escapeIdentifier(name)}`);
    } catch (error) {
      // 55006: someone connected since the check above; it's in use, so it stays.
      if ((error as { code?: string }).code !== "55006") throw error;
    }
  }
}
