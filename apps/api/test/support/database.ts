// Tests only ever touch a database whose name ends in _test (spec section 9; the Nov 5 incident).
// The local default is the docker-compose database; CI sets DATABASE_URL to its own throwaway one.
export const LOCAL_TEST_DATABASE_URL = "postgresql://nudge:nudge-local-only@127.0.0.1:54329/nudge_test";

export function assertTestDatabase(url: string | undefined): string {
  if (url === undefined || url === "") {
    throw new Error("DATABASE_URL is not set; tests refuse to guess which database to use.");
  }
  let parsed: URL;
  try {
    parsed = new URL(url);
  } catch {
    throw new Error("DATABASE_URL is not a valid postgres URL; tests refuse to run.");
  }
  // Postgres drivers let these query parameters connect somewhere other than the database in the path,
  // and Prisma's schema= would put the migrations where our checks don't look.
  for (const key of ["database", "dbname", "options", "schema"]) {
    if (parsed.searchParams.has(key)) {
      throw new Error(`Tests refuse a DATABASE_URL with "${key}=" in it: it could point at another database.`);
    }
  }
  const name = decodeURIComponent(parsed.pathname.replace(/^\//, ""));
  if (!name.endsWith("_test")) {
    throw new Error(`Tests refuse to run against "${name}": the database name must end in _test.`);
  }
  return url;
}
