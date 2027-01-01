import { createServer, type Server } from "node:http";
import type { AddressInfo } from "node:net";
import {
  createLocalJWKSet,
  createRemoteJWKSet,
  errors,
  exportJWK,
  generateKeyPair,
  SignJWT,
  type JWTPayload,
  type JWTVerifyGetKey,
} from "jose";
import { afterAll, beforeAll, describe, expect, it } from "vitest";
import type { FastifyInstance } from "fastify";
import { buildApp } from "../src/app.js";
import { memoryUsers } from "./support/memory-users.js";
import { unusedFriends } from "./support/unused-friends.js";
import { unusedBubbles } from "./support/unused-bubbles.js";
import { unusedNotes } from "./support/unused-notes.js";
import { unusedReminders } from "./support/unused-reminders.js";
import { unusedCheckIns } from "./support/unused-check-ins.js";
import { testSignInAllowed } from "../src/modules/auth/verify.js";

// Settings › Notifications on a new account (specs/012-reminders, spec 9 and 10): the review at 8 PM, the still-open
// one at 6 PM, and the check-in warning, all on.
const notifications = { reviewOn: true, reviewAt: "20:00", stillOpenOn: true, stillOpenAt: "18:00", checkInWarningOn: true };

// Tokens are signed with keys made here and served from a local key set: no network, no real Supabase.
const supabaseUrl = "https://test-project.supabase.co";
const issuer = `${supabaseUrl}/auth/v1`;
const userId = "8f3c2a1e-0000-4000-8000-000000000001";

let app: FastifyInstance;
let projectKey: CryptoKey;
let otherKey: CryptoKey;
let projectKeys: JWTVerifyGetKey;

beforeAll(async () => {
  const project = await generateKeyPair("ES256");
  const other = await generateKeyPair("ES256");
  projectKey = project.privateKey;
  otherKey = other.privateKey;
  const jwk = { ...(await exportJWK(project.publicKey)), kid: "project-key", alg: "ES256" };
  projectKeys = createLocalJWKSet({ keys: [jwk] });
  app = buildApp({ auth: { supabaseUrl, keys: projectKeys, allowTestUsers: false }, users: memoryUsers([{ id: userId, timeZone: "Europe/Paris" }]), friends: unusedFriends, bubbles: unusedBubbles, notes: unusedNotes, reminders: unusedReminders, checkIns: unusedCheckIns, now: () => new Date(), deletion: null, ready: () => Promise.resolve([]), commit: "unknown", stagingRoutes: false });
  await app.ready();
});

afterAll(async () => {
  await app.close();
});

function token(overrides: { payload?: JWTPayload; key?: CryptoKey; expiresAt?: number | string } = {}) {
  // A real user's token, as Supabase issues it for Sign in with Apple: is_anonymous is false, and app_metadata
  // names Apple (the shape plan.md says to pin: provider "apple").
  return new SignJWT({
    aud: "authenticated",
    iss: issuer,
    sub: userId,
    role: "authenticated",
    is_anonymous: false,
    app_metadata: { provider: "apple", providers: ["apple"] },
    ...overrides.payload,
  })
    .setProtectedHeader({ alg: "ES256", kid: "project-key" })
    .setIssuedAt()
    .setExpirationTime(overrides.expiresAt ?? "1h")
    .sign(overrides.key ?? projectKey);
}

function getMe(authorization?: string) {
  return app.inject({
    method: "GET",
    url: "/v1/me",
    headers: authorization === undefined ? {} : { authorization },
  });
}

describe("GET /v1/me", () => {
  it("answers the signed-in user's id for a valid token", async () => {
    const res = await getMe(`Bearer ${await token()}`);
    expect(res.statusCode).toBe(200);
    expect(res.json()).toEqual({ id: userId, timeZone: "Europe/Paris", hopes: [], agentConsent: false, searchConsent: false, notifications, hiddenKinds: ["pray_for_them"] });
  });

  it.each([
    ["no Authorization header", () => Promise.resolve(undefined)],
    ["a header that isn't Bearer", async () => `Basic ${await token()}`],
    ["a token that isn't a JWT", () => Promise.resolve("Bearer not-a-token")],
    ["an expired token", async () => `Bearer ${await token({ expiresAt: Math.floor(Date.now() / 1000) - 60 })}`],
    ["another project's token", async () => `Bearer ${await token({ payload: { iss: "https://other.supabase.co/auth/v1" } })}`],
    ["a token not meant for a signed-in user", async () => `Bearer ${await token({ payload: { aud: "anon" } })}`],
    ["a token signed by another key", async () => `Bearer ${await token({ key: otherKey })}`],
    ["a token with no user id", async () => `Bearer ${await token({ payload: { sub: "" } })}`],
  ])("answers 401 and nothing more for %s", async (_name, header) => {
    const res = await getMe(await header());
    expect(res.statusCode).toBe(401);
    expect(res.json()).toEqual({ error: "unauthorized" });
  });

  it("answers 401 for a token signed with a shared secret (HS256)", async () => {
    const secret = new TextEncoder().encode("a-shared-secret-the-api-never-accepts");
    const hs = await new SignJWT({ aud: "authenticated", iss: issuer, sub: userId })
      .setProtectedHeader({ alg: "HS256" })
      .setExpirationTime("1h")
      .sign(secret);
    const res = await getMe(`Bearer ${hs}`);
    expect(res.statusCode).toBe(401);
  });

  it("answers 500, not 401, when Supabase's keys can't be fetched", async () => {
    const outage = buildApp({
      auth: { supabaseUrl, keys: () => Promise.reject(new errors.JWKSTimeout()), allowTestUsers: false },
      users: memoryUsers([{ id: userId, timeZone: "Europe/Paris" }]), friends: unusedFriends, bubbles: unusedBubbles, notes: unusedNotes, reminders: unusedReminders, checkIns: unusedCheckIns, now: () => new Date(), deletion: null,
      ready: () => Promise.resolve([]),
      commit: "unknown",
      stagingRoutes: false,
    });
    const res = await outage.inject({ method: "GET", url: "/v1/me", headers: { authorization: `Bearer ${await token()}` } });
    expect(res.statusCode).toBe(500);
    await outage.close();
  });

  it("accepts the Bearer scheme in any letter case", async () => {
    const res = await getMe(`bearer ${await token()}`);
    expect(res.statusCode).toBe(200);
  });

  // Supabase's key service answering with an error, or with something that isn't a key set, is an outage:
  // a logged 500, never a 401 that would sign everyone out.
  it.each([
    ["answers 503", (res: import("node:http").ServerResponse) => { res.statusCode = 503; res.end("unavailable"); }],
    ["sends invalid JSON", (res: import("node:http").ServerResponse) => { res.setHeader("content-type", "application/json"); res.end("{not json"); }],
  ])("answers 500 when Supabase's key service %s", async (_name, respond) => {
    const server: Server = createServer((_req, res) => { respond(res); });
    await new Promise<void>((resolve) => server.listen(0, "127.0.0.1", resolve));
    const { port } = server.address() as AddressInfo;
    const remote = buildApp({
      auth: {
        supabaseUrl,
        keys: createRemoteJWKSet(new URL(`http://127.0.0.1:${String(port)}/jwks.json`)),
        allowTestUsers: false,
      },
      users: memoryUsers([{ id: userId, timeZone: "Europe/Paris" }]), friends: unusedFriends, bubbles: unusedBubbles, notes: unusedNotes, reminders: unusedReminders, checkIns: unusedCheckIns, now: () => new Date(), deletion: null,
      ready: () => Promise.resolve([]),
      commit: "unknown",
      stagingRoutes: false,
    });
    try {
      const res = await remote.inject({ method: "GET", url: "/v1/me", headers: { authorization: `Bearer ${await token()}` } });
      expect(res.statusCode).toBe(500);
    } finally {
      await remote.close();
      await new Promise<void>((resolve) => server.close(() => { resolve(); }));
    }
  });

  it("still answers /health without a token", async () => {
    const res = await app.inject({ method: "GET", url: "/health" });
    expect(res.statusCode).toBe(200);
  });
});

// Test users are Supabase anonymous sign-ins: the "Test sign-in" button in Xcode builds (spec section 9).
// The expected answers come from that decision: allowed only with ALLOW_TEST_SIGN_IN=true and APP_ENV=local.
// The app as each environment builds it: test users allowed only where testSignInAllowed says so.
const appWith = (env: Record<string, string | undefined>) =>
  buildApp({
    auth: { supabaseUrl, keys: projectKeys, allowTestUsers: testSignInAllowed(env) },
    users: memoryUsers([{ id: userId, timeZone: "Europe/Paris" }]), friends: unusedFriends, bubbles: unusedBubbles, notes: unusedNotes, reminders: unusedReminders, checkIns: unusedCheckIns, now: () => new Date(),
    deletion: null,
    ready: () => Promise.resolve([]),
    commit: "unknown",
    stagingRoutes: false,
  });

describe("test users", () => {

  it.each([
    { setting: "no setting", env: {}, status: 401 },
    { setting: "the flag on the Mac (APP_ENV=local)", env: { ALLOW_TEST_SIGN_IN: "true", APP_ENV: "local" }, status: 200 },
    { setting: "the flag with no APP_ENV", env: { ALLOW_TEST_SIGN_IN: "true" }, status: 401 },
    { setting: "the flag on staging", env: { ALLOW_TEST_SIGN_IN: "true", APP_ENV: "staging" }, status: 401 },
    { setting: "the flag on production", env: { ALLOW_TEST_SIGN_IN: "true", APP_ENV: "production" }, status: 401 },
    { setting: "a flag that isn't exactly true", env: { ALLOW_TEST_SIGN_IN: "1", APP_ENV: "local" }, status: 401 },
  ])("with $setting, a test user's token gets $status", async ({ env, status }) => {
    const testApp = appWith(env);
    try {
      const res = await testApp.inject({
        method: "GET",
        url: "/v1/me",
        headers: { authorization: `Bearer ${await token({ payload: { is_anonymous: true } })}` },
      });
      expect(res.statusCode).toBe(status);
    } finally {
      await testApp.close();
    }
  });

  // The shape a real staging test user's token has (checked 2026-12-02): is_anonymous true, amr method anonymous.
  // Any token that doesn't say is_anonymous: false counts as a test user, so these are all refused.
  it.each([
    { shape: "a real test user's claims", payload: { is_anonymous: true, amr: [{ method: "anonymous", timestamp: 1 }] } },
    { shape: "no is_anonymous claim", payload: { is_anonymous: undefined } },
    { shape: "is_anonymous as the text \"true\"", payload: { is_anonymous: "true" } },
    { shape: "an anonymous sign-in method", payload: { amr: [{ method: "anonymous", timestamp: 1 }] } },
  ])("refuses $shape when test users aren't allowed", async ({ payload }) => {
    const testApp = appWith({});
    try {
      const res = await testApp.inject({
        method: "GET",
        url: "/v1/me",
        headers: { authorization: `Bearer ${await token({ payload })}` },
      });
      expect(res.statusCode).toBe(401);
    } finally {
      await testApp.close();
    }
  });

  it("never affects a real user, whatever the setting", async () => {
    const realUser = `Bearer ${await token({ payload: { is_anonymous: false } })}`;
    for (const env of [{}, { ALLOW_TEST_SIGN_IN: "true", APP_ENV: "local" }, { APP_ENV: "production" }]) {
      const testApp = appWith(env);
      try {
        const res = await testApp.inject({ method: "GET", url: "/v1/me", headers: { authorization: realUser } });
        expect(res.statusCode).toBe(200);
      } finally {
        await testApp.close();
      }
    }
  });
});

// Sign in with Apple only (spec F1, task 3). Expected answers from plan.md "Which sign-ins the server accepts":
// Apple everywhere, test users on the Mac only, anything else 401.
describe("which sign-ins are accepted", () => {
  it.each([
    { way: "Apple", meta: { provider: "apple", providers: ["apple"] }, status: 200 },
    { way: "Apple, with no providers list", meta: { provider: "apple" }, status: 200 },
    { way: "email, later linked to Apple", meta: { provider: "email", providers: ["email", "apple"] }, status: 401 },
    { way: "Apple, with email also linked", meta: { provider: "apple", providers: ["apple", "email"] }, status: 401 },
    { way: "Apple, with Google also linked", meta: { provider: "apple", providers: ["apple", "google"] }, status: 401 },
    { way: "email", meta: { provider: "email", providers: ["email"] }, status: 401 },
    { way: "a phone number", meta: { provider: "phone", providers: ["phone"] }, status: 401 },
    { way: "Google", meta: { provider: "google", providers: ["google"] }, status: 401 },
    { way: "no app_metadata", meta: undefined, status: 401 },
    { way: "app_metadata that isn't an object", meta: "apple", status: 401 },
  ])("a real user who signed in with $way gets $status", async ({ meta, status }) => {
    const res = await getMe(`Bearer ${await token({ payload: { app_metadata: meta } })}`);
    expect(res.statusCode).toBe(status);
  });

  it("lets a test user in on the Mac even though they didn't use Apple", async () => {
    const mac = appWith({ ALLOW_TEST_SIGN_IN: "true", APP_ENV: "local" });
    try {
      const anonymous = await token({ payload: { is_anonymous: true, app_metadata: { provider: "anonymous" } } });
      const res = await mac.inject({ method: "GET", url: "/v1/me", headers: { authorization: `Bearer ${anonymous}` } });
      expect(res.statusCode).toBe(200);
    } finally {
      await mac.close();
    }
  });
});

describe("on the Mac, where test users are allowed", () => {
  it("still refuses a real user who signed in with email", async () => {
    const mac = appWith({ ALLOW_TEST_SIGN_IN: "true", APP_ENV: "local" });
    try {
      const email = await token({ payload: { app_metadata: { provider: "email", providers: ["email"] } } });
      const res = await mac.inject({ method: "GET", url: "/v1/me", headers: { authorization: `Bearer ${email}` } });
      expect(res.statusCode).toBe(401);
    } finally {
      await mac.close();
    }
  });
});

describe("DELETE /v1/me without the secret key", () => {
  it("answers 503 and deletes nothing, so no account is left half-deleted", async () => {
    const users = memoryUsers([{ id: userId, timeZone: "Europe/Paris" }]);
    const noKey = buildApp({
      auth: { supabaseUrl, keys: projectKeys, allowTestUsers: false },
      users,
      friends: unusedFriends, bubbles: unusedBubbles, notes: unusedNotes, reminders: unusedReminders, checkIns: unusedCheckIns, now: () => new Date(),
      deletion: null,
      ready: () => Promise.resolve([]),
      commit: "unknown",
      stagingRoutes: false,
    });
    try {
      const authorization = `Bearer ${await token()}`;
      const res = await noKey.inject({ method: "DELETE", url: "/v1/me", headers: { authorization } });
      expect(res.statusCode).toBe(503);
      expect((await noKey.inject({ method: "GET", url: "/v1/me", headers: { authorization } })).statusCode).toBe(200);
    } finally {
      await noKey.close();
    }
  });
});

// Break: a server missing the Sign in with Apple key deleting anyway would leave Nudge in the person's Apple ID.
describe("DELETE /v1/me without the Sign in with Apple key", () => {
  it("answers 503 for an Apple account and deletes nothing", async () => {
    const users = memoryUsers([{ id: userId, timeZone: "Europe/Paris" }]);
    const deleted: string[] = [];
    const noAppleKey = buildApp({
      auth: { supabaseUrl, keys: projectKeys, allowTestUsers: false },
      users,
      friends: unusedFriends, bubbles: unusedBubbles, notes: unusedNotes, reminders: unusedReminders, checkIns: unusedCheckIns, now: () => new Date(),
      deletion: {
        deleteSignIn: (id) => {
          deleted.push(id);
          return Promise.resolve({ deleted: true });
        },
        appleIdOf: () => Promise.resolve({ found: true, appleUserId: "001234.abcd" }),
        apple: null,
        report: () => undefined,
      },
      ready: () => Promise.resolve([]),
      commit: "unknown",
      stagingRoutes: false,
    });
    try {
      const authorization = `Bearer ${await token()}`;
      const payload = { appleAuthorizationCode: "c" };
      const res = await noAppleKey.inject({ method: "DELETE", url: "/v1/me", headers: { authorization }, payload });
      expect(res.statusCode).toBe(503);
      expect(deleted).toEqual([]);
      expect((await noAppleKey.inject({ method: "GET", url: "/v1/me", headers: { authorization } })).statusCode).toBe(200);
    } finally {
      await noAppleKey.close();
    }
  });
});
