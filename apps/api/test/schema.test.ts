import { readFileSync } from "node:fs";
import { describe, expect, it } from "vitest";

// Every table has created_at and updated_at, set by the database (founder, 2026-12-06: "there should always be a
// created-at whenever something is created"; one rule for every table, history tables included).
// Break: a new model added without one of them.
const schema = readFileSync(new URL("../prisma/schema.prisma", import.meta.url), "utf8");
const models = [...schema.matchAll(/^model (\w+) \{\n([\s\S]*?)^\}/gm)].map((m) => ({ name: m[1], body: m[2] ?? "" }));

describe("the database schema", () => {
  it("has models to check", () => {
    expect(models.map((m) => m.name)).toContain("User");
  });

  it.each(models.map((m) => [m.name, m.body]))("gives %s created_at and updated_at", (_name, body) => {
    expect(body).toMatch(/^\s+createdAt\s+DateTime\s+@default\(now\(\)\) @map\("created_at"\)/m);
    expect(body).toMatch(/^\s+updatedAt\s+DateTime\s+@default\(now\(\)\) @updatedAt @map\("updated_at"\)/m);
  });
});
