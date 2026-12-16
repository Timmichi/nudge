import { execFile } from "node:child_process";
import { fileURLToPath } from "node:url";
import * as Sentry from "@sentry/node";
import type { Event } from "@sentry/node";
import { afterAll, beforeAll, beforeEach, describe, expect, it } from "vitest";
import { buildApp } from "../src/app.js";
import { memoryUsers } from "./support/memory-users.js";
import { unusedFriends } from "./support/unused-friends.js";
import { unusedBubbles } from "./support/unused-bubbles.js";
import { unusedNotes } from "./support/unused-notes.js";
import { unusedReminders } from "./support/unused-reminders.js";
import { unusedCheckIns } from "./support/unused-check-ins.js";
import { stagingRoutesAllowed } from "../src/modules/debug/routes.js";
import { initSentry, scrubEvent, StagedError } from "../src/sentry.js";

// Sentry with a transport that records events instead of sending them: no network, no real project.
// The expected answers come from the spec (section 8, plan "Sentry and uptime"): the release is the image's
// RELEASE, the environment is APP_ENV, staging's POST /debug/error is tagged as staged, production has no
// such route, and no credential leaves the server.
const events: Event[] = [];

function eventsIn(body: string | Uint8Array): Event[] {
  const text = typeof body === "string" ? body : new TextDecoder().decode(body);
  // An envelope is lines of JSON: its header, then a header and a payload per item.
  return text
    .split("\n")
    .filter((line) => line.trim() !== "")
    .map((line) => JSON.parse(line) as Event & { type?: string })
    .filter((item) => item.exception !== undefined);
}

beforeAll(() => {
  const status = initSentry(
    { SENTRY_DSN: "https://public@o1.ingest.sentry.io/1", APP_ENV: "staging", RELEASE: "abc123" },
    {
      transport: (options) =>
        Sentry.createTransport(options, (request) => {
          events.push(...eventsIn(request.body));
          return Promise.resolve({ statusCode: 200 });
        }),
    },
  );
  expect(status).toEqual({ on: true, environment: "staging", release: "abc123" });
});

afterAll(async () => {
  await Sentry.close();
});

beforeEach(() => {
  events.length = 0;
});

function appWith(stagingRoutes: boolean) {
  return buildApp({
    auth: { supabaseUrl: "https://example.supabase.co", keys: () => Promise.reject(new Error("unused")), allowTestUsers: false },
    users: memoryUsers(), friends: unusedFriends, bubbles: unusedBubbles, notes: unusedNotes, reminders: unusedReminders, checkIns: unusedCheckIns, now: () => new Date(), deletion: null,
    ready: () => Promise.resolve([]),
    commit: "unknown",
    stagingRoutes,
  });
}

describe("Sentry in the API", () => {
  it("reports staging's staged error with the release and environment, and no credentials", async () => {
    const app = appWith(true);
    try {
      const res = await app.inject({
        method: "POST",
        url: "/debug/error",
        headers: { authorization: "Bearer secret-token-123", cookie: "session=secret-cookie", apikey: "secret-key" },
      });
      expect(res.statusCode).toBe(500);
      await Sentry.flush(2000);
      expect(events).toHaveLength(1);
      const [event] = events;
      expect(event?.release).toBe("abc123");
      expect(event?.environment).toBe("staging");
      expect(event?.tags?.staged).toBe("true");
      expect(event?.exception?.values?.[0]?.type).toBe("StagedError");
      expect(JSON.stringify(event)).not.toMatch(/secret-token-123|secret-cookie|secret-key/);
    } finally {
      await app.close();
    }
  });

  it("doesn't report a client's broken request (Fastify throws a 400: a 4xx is not our error)", async () => {
    const app = appWith(true);
    try {
      const res = await app.inject({
        method: "POST",
        url: "/debug/error",
        headers: { "content-type": "application/json" },
        payload: "{not json",
      });
      expect(res.statusCode).toBe(400);
      await Sentry.flush(2000);
      expect(events).toHaveLength(0);
    } finally {
      await app.close();
    }
  });

  // A 429 isn't reported (the 4xx test above), so a flood of calls can't use up the Sentry quota.
  it("answers a second staged error within a minute with 429", async () => {
    const app = appWith(true);
    try {
      expect((await app.inject({ method: "POST", url: "/debug/error" })).statusCode).toBe(500);
      expect((await app.inject({ method: "POST", url: "/debug/error" })).statusCode).toBe(429);
    } finally {
      await app.close();
    }
  });

  it("has no POST /debug/error on production", async () => {
    const app = appWith(false);
    try {
      const res = await app.inject({ method: "POST", url: "/debug/error" });
      expect(res.statusCode).toBe(404);
      await Sentry.flush(2000);
      expect(events).toHaveLength(0);
    } finally {
      await app.close();
    }
  });
});

describe("stagingRoutesAllowed", () => {
  it.each([
    { APP_ENV: "staging", allowed: true },
    { APP_ENV: "production", allowed: false },
    { APP_ENV: "local", allowed: true },
    { APP_ENV: undefined, allowed: false },
    { APP_ENV: "Staging", allowed: false },
  ])("APP_ENV=$APP_ENV → $allowed", ({ APP_ENV, allowed }) => {
    expect(stagingRoutesAllowed({ APP_ENV })).toBe(allowed);
  });
});

describe("initSentry", () => {
  it("stays off without SENTRY_DSN, so the server still starts", () => {
    expect(initSentry({ APP_ENV: "staging" })).toEqual({ on: false, reason: "SENTRY_DSN is not set" });
    expect(initSentry({ SENTRY_DSN: "" })).toEqual({ on: false, reason: "SENTRY_DSN is not set" });
  });

  // Replaces the recording client above, so it runs after the tests that use it.
  it("says it's off when SENTRY_DSN is malformed, instead of claiming it's on", () => {
    expect(initSentry({ SENTRY_DSN: '"https://public@o1.ingest.sentry.io/1"' })).toEqual({
      on: false,
      reason: "SENTRY_DSN is not a valid Sentry DSN",
    });
  });

  it("still ends the process on an unhandled promise rejection, so Railway restarts it", async () => {
    const script = fileURLToPath(new URL("support/unhandled-rejection.ts", import.meta.url));
    type Exit = { code: number | null; signal: NodeJS.Signals | null; stdout: string; stderr: string };
    const exit = await new Promise<Exit>((resolve) => {
      execFile(process.execPath, ["--import", "tsx", script], { timeout: 15_000 }, (error, stdout, stderr) => {
        const code = error === null ? 0 : (error.code as number | null);
        resolve({ code, signal: error?.signal ?? null, stdout, stderr });
      });
    });
    // It started with Sentry on and reached the rejection (a launch failure would also exit non-zero)...
    expect(exit.stdout).toContain("sentry on: true");
    expect(exit.stderr).toContain("a promise nobody handles");
    // ...then ended by itself with a failure code, not killed by the timeout or left running.
    expect(exit.signal).toBeNull();
    expect(exit.code).not.toBe(0);
  }, 20_000);
});

describe("scrubEvent", () => {
  it("drops credential headers, cookies, the body and the query string from an event's request", () => {
    const event = scrubEvent(
      {
        type: undefined,
        request: {
          headers: {
            Authorization: "Bearer t",
            "x-authorization": "Bearer t",
            "x-supabase-auth": "t",
            cookie: "c",
            apikey: "k",
            "x-api-key": "k",
            "x-refresh-token": "r",
            "user-agent": "Nudge/1",
          },
          cookies: { session: "c" },
          data: { password: "p" },
          url: "https://api.example/v1/x?access_token=q",
          query_string: "access_token=q",
        },
      },
      {},
    );
    expect(event.request?.headers).toEqual({ "user-agent": "Nudge/1" });
    expect(event.request?.cookies).toBeUndefined();
    expect(event.request?.data).toBeUndefined();
    expect(event.request?.url).toBe("https://api.example/v1/x");
    expect(event.request?.query_string).toBeUndefined();
  });

  it("tags only the staged error", () => {
    expect(scrubEvent({ type: undefined }, { originalException: new StagedError() }).tags).toEqual({ staged: "true" });
    expect(scrubEvent({ type: undefined }, { originalException: new Error("real") }).tags).toBeUndefined();
  });
});
