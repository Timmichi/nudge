import { randomUUID } from "node:crypto";
import pg from "pg";
import { afterAll, expect, it } from "vitest";
import { readOnly } from "../../src/db.js";

// The chat's look-ups run in readOnly (specs/010-nudge-agent, "The loop"): it can't change anything, and a slow
// statement stops after a second. The real database.
const pool = new pg.Pool({ connectionString: process.env.DATABASE_URL, max: 1 });
afterAll(() => pool.end());

// Break: a look-up that can write.
it("refuses to write", async () => {
  await expect(readOnly(pool, (db) => db.query("insert into users (id, time_zone) values ($1, 'America/New_York')", [randomUUID()]))).rejects.toThrow("read-only");
});

// Break: a stuck look-up holding the answer, or the limit left on the connection for whoever uses it next.
it("stops a statement after a second, and only its own", async () => {
  await expect(readOnly(pool, (db) => db.query("select pg_sleep(1.5)"))).rejects.toThrow("statement timeout");
  await pool.query("select pg_sleep(1.2)");
});
