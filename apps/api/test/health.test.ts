import { describe, expect, it } from "vitest";
import { buildApp } from "../src/app.js";
import type { ReadinessCheck } from "../src/modules/health/readiness.js";

const auth = { supabaseUrl: "https://example.supabase.co", allowTestUsers: false };

describe("GET /health", () => {
  it("answers ok while the process is up, whatever the database says", async () => {
    const app = buildApp({ auth, ready: () => Promise.resolve(["database_unreachable"]), stagedErrorRoute: false });
    const res = await app.inject({ method: "GET", url: "/health" });
    expect(res.statusCode).toBe(200);
    expect(res.json()).toEqual({ status: "ok" });
    await app.close();
  });
});

describe("GET /health/ready", () => {
  async function ready(check: ReadinessCheck) {
    const app = buildApp({ auth, ready: check, stagedErrorRoute: false });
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
