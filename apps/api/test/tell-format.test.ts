import { describe, expect, it } from "vitest";
import { formatOf } from "../src/modules/ai/nudges.js";
import { Form } from "../src/modules/ai/tell.js";

// The chat's answer form has to stay small enough for Anthropic to compile into a grammar (tell.ts, Form). Too big,
// and every chat message fails with "Couldn't reach Nudge · Try again", as it did from #663 until this test came.
// Break: a change to Form that Anthropic would refuse, such as the cards appearing twice or one more
// field.
//
// Anthropic doesn't publish how it sizes the grammar, so this counts a stand-in, `size`: every field, with each shared
// shape counted once per place it's used, plus 1 more for each field that can be null. The look-ups the chat offers
// (lookups.ts) take up the same room, whether or not they're marked strict: probed on 2026-12-22 with all four beside
// it, a form of 59 was refused, 56 compiled, and 56 plus one string field was refused. So there's no spare room: a new
// field means taking one out, or probing again.
const BUDGET = 56;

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
