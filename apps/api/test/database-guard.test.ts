import { describe, expect, it } from "vitest";
import { assertTestDatabase } from "./support/database.js";

describe("the _test database guard", () => {
  it("allows a database whose name ends in _test", () => {
    const url = "postgresql://u:p@localhost:5432/nudge_test";
    expect(assertTestDatabase(url)).toBe(url);
  });

  it.each([
    ["the production-like name nudge", "postgresql://u:p@localhost:5432/nudge"],
    ["Supabase's default name postgres", "postgresql://u:p@db.example.supabase.co:5432/postgres"],
    ["a name that only contains _test", "postgresql://u:p@localhost:5432/nudge_test_copy"],
    ["no database name", "postgresql://u:p@localhost:5432"],
  ])("refuses %s", (_name, url) => {
    expect(() => assertTestDatabase(url)).toThrow(/must end in _test/);
  });

  it.each(["database=nudge", "dbname=nudge", "options=-csearch_path%3Dpublic", "schema=integration"])(
    "refuses a _test URL whose query could switch databases (%s)",
    (query) => {
      expect(() => assertTestDatabase(`postgresql://u:p@localhost:5432/nudge_test?${query}`)).toThrow(/could point at another database/);
    },
  );

  it("refuses when DATABASE_URL is missing", () => {
    expect(() => assertTestDatabase(undefined)).toThrow(/not set/);
  });

  it("refuses a value that isn't a URL", () => {
    expect(() => assertTestDatabase("nudge_test")).toThrow(/not a valid postgres URL/);
  });
});
