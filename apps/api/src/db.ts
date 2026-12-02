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
