import { describe, expect, it } from "vitest";
import { buildApp } from "../src/app.js";
import { memoryUsers } from "./support/memory-users.js";
import { unusedFriends } from "./support/unused-friends.js";
import { unusedBubbles } from "./support/unused-bubbles.js";
import { unusedNotes } from "./support/unused-notes.js";
import { unusedReminders } from "./support/unused-reminders.js";
import { unusedCheckIns } from "./support/unused-check-ins.js";
import type { ReadinessCheck } from "../src/modules/health/readiness.js";
import { buildCommit } from "../src/release.js";

const auth = { supabaseUrl: "https://example.supabase.co", allowTestUsers: false };
const commit = "0123456789abcdef0123456789abcdef01234567";

describe("GET /health", () => {
  // plan.md "API": it answers while the process is up, with the commit the server was built from, so a deploy can
  // prove which commit an environment runs.
  it("answers ok with the server's commit, whatever the database says", async () => {
    const app = buildApp({ auth, users: memoryUsers(), friends: unusedFriends, bubbles: unusedBubbles, notes: unusedNotes, reminders: unusedReminders, checkIns: unusedCheckIns, now: () => new Date(), deletion: null, ready: () => Promise.resolve(["database_unreachable"]), commit, stagingRoutes: false });
    const res = await app.inject({ method: "GET", url: "/health" });
    expect(res.statusCode).toBe(200);
    expect(res.json()).toEqual({ status: "ok", commit });
    await app.close();
  });
});

describe("buildCommit", () => {
  // plan.md "API": the commit is RELEASE, which the Dockerfile sets from GIT_SHA; a local run says "unknown".
  // The break: `||` turned into `??` would report an empty commit when RELEASE is set but empty.
  it.each([
    [{ RELEASE: commit }, commit],
    [{}, "unknown"],
    [{ RELEASE: "" }, "unknown"],
  ])("RELEASE %j reports %s", (env, expected) => {
    expect(buildCommit(env)).toBe(expected);
  });
});

describe("GET /health/ready", () => {
  async function ready(check: ReadinessCheck) {
    const app = buildApp({ auth, users: memoryUsers(), friends: unusedFriends, bubbles: unusedBubbles, notes: unusedNotes, reminders: unusedReminders, checkIns: unusedCheckIns, now: () => new Date(), deletion: null, ready: check, commit, stagingRoutes: false });
    const res = await app.inject({ method: "GET", url: "/health/ready" });
    await app.close();
    return res;
  }

  it("answers 200 when nothing is missing", async () => {
    const res = await ready(() => Promise.resolve([]));
    expect(res.statusCode).toBe(200);
    expect(res.json()).toEqual({ status: "ready" });
  });

  it("answers 503 with what is missing", async () => {
    const res = await ready(() => Promise.resolve(["migrations_pending"]));
    expect(res.statusCode).toBe(503);
    expect(res.json()).toEqual({ status: "not_ready", missing: ["migrations_pending"] });
  });
});
