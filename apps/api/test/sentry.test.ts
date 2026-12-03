import * as Sentry from "@sentry/node";
import type { Event } from "@sentry/node";
import { afterAll, beforeAll, beforeEach, describe, expect, it } from "vitest";
import { buildApp } from "../src/app.js";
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

function appWith(stagedErrorRoute: boolean) {
  return buildApp({
    auth: { supabaseUrl: "https://example.supabase.co", keys: () => Promise.reject(new Error("unused")), allowTestUsers: false },
    ready: () => Promise.resolve([]),
    stagedErrorRoute,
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

describe("initSentry", () => {
  it("stays off without SENTRY_DSN, so the server still starts", () => {
    expect(initSentry({ APP_ENV: "staging" })).toEqual({ on: false, reason: "SENTRY_DSN is not set" });
    expect(initSentry({ SENTRY_DSN: "" })).toEqual({ on: false, reason: "SENTRY_DSN is not set" });
  });
});

describe("scrubEvent", () => {
  it("drops credential headers, cookies and the body from an event's request", () => {
    const event = scrubEvent(
      {
        type: undefined,
        request: {
          headers: {
            Authorization: "Bearer t",
            cookie: "c",
            apikey: "k",
            "x-api-key": "k",
            "x-refresh-token": "r",
            "user-agent": "Nudge/1",
          },
          cookies: { session: "c" },
          data: { password: "p" },
        },
      },
      {},
    );
    expect(event.request?.headers).toEqual({ "user-agent": "Nudge/1" });
    expect(event.request?.cookies).toBeUndefined();
    expect(event.request?.data).toBeUndefined();
  });

  it("tags only the staged error", () => {
    expect(scrubEvent({ type: undefined }, { originalException: new StagedError() }).tags).toEqual({ staged: "true" });
    expect(scrubEvent({ type: undefined }, { originalException: new Error("real") }).tags).toBeUndefined();
  });
});
