import { describe, expect, it } from "vitest";
import { tracesFor } from "../src/modules/agent/agent.js";
import type { TellTrace } from "../src/modules/ai/tell.js";

// The chat inspector's traces, kept in memory on the Mac and staging (agent.ts, tracesFor).
describe("tracesFor", () => {
  // An hour is plenty for the inspector, which reads a trace right after its message; an older one is gone, so a quiet
  // staging server never holds someone's words past the 14 days their ai_calls row keeps them, or long after their
  // account is deleted (from /code-review). Break: a trace kept until 50 newer ones push it out, however old.
  it("keeps a trace for an hour, then forgets it", () => {
    let clock = Date.parse("2026-12-20T12:00:00Z");
    const traces = tracesFor({ APP_ENV: "staging" }, () => clock);
    const trace = { result: "ok" } as TellTrace;
    traces?.keep("user", "action", trace);
    clock += 59 * 60_000;
    expect(traces?.find("user", "action")).toBe(trace);
    clock += 2 * 60_000;
    expect(traces?.find("user", "action")).toBeNull();
  });
});
