import pg from "pg";

// One pool for the API. Every limit is explicit, so a stuck database fails fast instead of hanging requests:
// waiting for a connection (5 s), a statement inside Postgres (3 s), and a query from our side (4 s).
export function createDatabasePool(connectionString: string): pg.Pool {
  return new pg.Pool({
    connectionString,
    max: 5,
    connectionTimeoutMillis: 5000,
    statement_timeout: 3000,
    query_timeout: 4000,
  });
}

// Runs `work` in one transaction: everything it writes is saved together or not at all.
export async function inTransaction<T>(pool: pg.Pool, work: (db: pg.PoolClient) => Promise<T>): Promise<T> {
  const client = await pool.connect();
  try {
    await client.query("begin");
    const result = await work(client);
    await client.query("commit");
    return result;
  } catch (error) {
    await client.query("rollback");
    throw error;
  } finally {
    client.release();
  }
}

// Runs `work` in a transaction that can only read, each statement for at most a second (the chat's look-ups).
export async function readOnly<T>(pool: pg.Pool, work: (db: pg.PoolClient) => Promise<T>): Promise<T> {
  return inTransaction(pool, async (db) => {
    await db.query("set transaction read only");
    await db.query("set local statement_timeout = 1000");
    return work(db);
  });
}
