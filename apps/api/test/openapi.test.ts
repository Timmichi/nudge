import { readFile } from "node:fs/promises";
import { describe, expect, it } from "vitest";

describe("openapi.json", () => {
  // nudge-rebuild-spec.md, CI gates: what the server sends is open, so an app build reads the fields it knows and
  // skips new ones (2026-12-13). CI's openapi:check keeps this file equal to what the server generates, so this
  // reads the committed file. The break: openResponses or openComponents in app.ts removed or no longer reaching a
  // route's responses or the shared Friend and Bubble schemas, which makes the regenerated Swift client strict again.
  it("never closes an object to fields it doesn't name", async () => {
    const contract = await readFile(new URL("../openapi.json", import.meta.url), "utf8");
    expect(contract).not.toContain('"additionalProperties": false');
  });
});
