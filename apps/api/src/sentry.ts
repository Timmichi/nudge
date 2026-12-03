import * as Sentry from "@sentry/node";
import type { ErrorEvent, EventHint, NodeOptions } from "@sentry/node";

// Error reporting (spec section 8, plan "Sentry and uptime"). Server errors (5xx) and crashes go to the
// `nudge-api` Sentry project with the image's release (RELEASE, the commit SHA) and environment (APP_ENV).
// Sentry's Fastify integration (on by default) captures route errors by itself; 4xx answers aren't sent.

export type SentryStatus = { on: true; environment: string; release: string } | { on: false; reason: string };

export interface SentryOptions {
  // Tests pass a transport that records events instead of sending them.
  transport?: NodeOptions["transport"];
}

// Sentry must start before the Fastify app is created, so its integration hooks into the new instance.
// With no SENTRY_DSN (on the Mac, in tests) it stays off, which is fine: the server must never fail to start
// because of error reporting.
export function initSentry(env: Record<string, string | undefined>, options: SentryOptions = {}): SentryStatus {
  const dsn = env.SENTRY_DSN;
  if (dsn === undefined || dsn === "") return { on: false, reason: "SENTRY_DSN is not set" };
  const environment = env.APP_ENV ?? "unknown";
  const release = env.RELEASE ?? "unknown";
  Sentry.init({
    dsn,
    environment,
    release,
    // Errors only, no performance tracing (no tracesSampleRate). Sentry 11 collects request headers,
    // bodies, query strings, local variable values and database query data by default; all of it is off,
    // so a token or a user's data can't ride along with an error. Stack traces and the route still arrive.
    dataCollection: {
      userInfo: false,
      cookies: false,
      httpHeaders: false,
      httpBodies: [],
      urlQueryParams: false,
      databaseQueryData: false,
      queues: false,
      stackFrameVariables: false,
      genAI: { inputs: false, outputs: false },
      mcp: { inputs: false, outputs: false },
    },
    // A second guard, in case a future integration attaches request data anyway.
    beforeSend: scrubEvent,
    ...(options.transport === undefined ? {} : { transport: options.transport }),
  });
  return { on: true, environment, release };
}

// Header names whose values are credentials. Matches the log redaction rule (app.ts logRedaction), plus
// cookies and anything named like a token or key.
const SECRET_HEADER = /^(authorization|cookie|set-cookie|proxy-authorization)$|token|secret|api[-_]?key/i;

// Runs on every event before it leaves the server: drops credentials from the request it describes, and
// tags the staged error from POST /debug/error so it's easy to find (and to ignore) in Sentry.
export function scrubEvent(event: ErrorEvent, hint: EventHint): ErrorEvent {
  const request = event.request;
  if (request !== undefined) {
    if (request.headers !== undefined) {
      request.headers = Object.fromEntries(
        Object.entries(request.headers).filter(([name]) => !SECRET_HEADER.test(name)),
      );
    }
    delete request.cookies;
    delete request.data;
  }
  if (hint.originalException instanceof StagedError) {
    event.tags = { ...event.tags, staged: "true" };
  }
  return event;
}

// Thrown only by staging's POST /debug/error, to prove errors reach Sentry (task 25).
export class StagedError extends Error {
  constructor() {
    super("Staged error from POST /debug/error: this proves the API reports errors to Sentry.");
    this.name = "StagedError";
  }
}

// Sends any events still queued (up to 2 seconds) before the process exits.
export async function flushSentry(): Promise<void> {
  await Sentry.close(2000);
}
