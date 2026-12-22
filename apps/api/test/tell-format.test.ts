import { describe, expect, it } from "vitest";
import { formatOf } from "../src/modules/ai/nudges.js";
import { Form } from "../src/modules/ai/tell.js";

// The chat's answer form has to stay small enough for Anthropic to compile into a grammar (tell.ts, Form). Too big,
// and every chat message fails with "Couldn't reach Nudge · Try again", as it did from #663 until this test came.
// Break: a change to Form that Anthropic would refuse, such as the cards appearing twice or 3 more string-or-null
// fields.
//
// Anthropic doesn't publish how it sizes the grammar, so this counts a stand-in, `size`: every field, with each shared
// shape counted once per place it's used, plus 1 more for each field that can be null. Probing staging's key on
// 2026-12-21 with this form as the base (size 59): up to 64 compiled (5 more string fields, or 2 more string-or-null
// fields), and 65 was refused either way. Every refused form probed counted 64 or more. The budget keeps 2 under the
// largest that compiled, since the count is only a stand-in.
const BUDGET = 62;

type Schema = { [key: string]: unknown };
const isSchema = (value: unknown): value is Schema => typeof value === "object" && value !== null;

// A field can be null when its type list has "null" or one of its choices is null.
const nullable = (field: Schema): boolean =>
  (Array.isArray(field.type) && field.type.includes("null")) ||
  (Array.isArray(field.anyOf) && field.anyOf.some((choice) => isSchema(choice) && choice.type === "null"));

function size(schema: Schema): number {
  const defs = isSchema(schema.$defs) ? schema.$defs : {};
  const count = (node: unknown): number => {
    if (Array.isArray(node)) return node.reduce((sum: number, item) => sum + count(item), 0);
    if (!isSchema(node)) return 0;
    if (typeof node.$ref === "string") {
      const def = defs[node.$ref.split("/").at(-1) ?? ""];
      if (def === undefined) throw new Error(`No $defs entry for ${node.$ref}`);
      return count(def);
    }
    const fields = isSchema(node.properties) ? Object.values(node.properties).filter(isSchema) : [];
    const own = fields.length + fields.filter(nullable).length;
    return own + Object.entries(node).reduce((sum, [key, value]) => (key === "$defs" ? sum : sum + count(value)), 0);
  };
  return count(schema);
}

describe("the chat's answer form", () => {
  it("stays within the grammar budget Anthropic compiles", () => {
    expect(size(formatOf(Form).schema)).toBeLessThanOrEqual(BUDGET);
  });
});
