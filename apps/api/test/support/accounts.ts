import { randomUUID } from "node:crypto";
import { createLocalJWKSet, exportJWK, generateKeyPair, SignJWT } from "jose";
import type { FastifyInstance } from "fastify";
import type pg from "pg";
import { buildApp } from "../../src/app.js";
import type { AppleSignIn } from "../../src/modules/me/apple.js";
import type { AppleIdOf, DeleteSignIn } from "../../src/modules/me/supabase-admin.js";
import { createUserStore } from "../../src/modules/me/users.js";
import { createFriendStore } from "../../src/modules/friends/friends.js";
import { makeDates } from "../../src/modules/regulars/dates.js";
import { createBubbleStore } from "../../src/modules/today/bubbles.js";
import { createNoteBin } from "../../src/modules/notes/deleted.js";
import { createLineFinder } from "../../src/modules/notes/find.js";
import { createCloseFinder } from "../../src/modules/notes/find-close.js";
import { createKnowsStore } from "../../src/modules/notes/knows.js";
import { createLineChanger } from "../../src/modules/notes/line-change.js";
import { createNoteStore } from "../../src/modules/notes/lines.js";
import { createNoteList } from "../../src/modules/notes/list.js";
import { createPageStore } from "../../src/modules/notes/pages.js";
import { createPageSaver } from "../../src/modules/notes/save-page.js";
import { createReminderStore } from "../../src/modules/reminders/store.js";
import { createReminderAnswers } from "../../src/modules/reminders/answers.js";
import { createDeviceStore } from "../../src/modules/reminders/devices.js";
import { createRegularStore } from "../../src/modules/regulars/store.js";
import { createNudgeMaker } from "../../src/modules/nudges/night.js";
import { pretendDays } from "../../src/modules/nudges/pretend-days.js";
import { checkInStore } from "../../src/modules/checkin/store.js";
import type { Ai } from "../../src/modules/ai/nudges.js";
import type { Voyage } from "../../src/modules/ai/voyage.js";
import { createAgent, type AgentTraces } from "../../src/modules/agent/agent.js";

// Two-account test support (spec F1): the real app and the real database, with sign-in tokens made here instead of
// by Supabase. Every route that reads or changes someone's data gets an "account B can't touch A's" test.
const supabaseUrl = "https://test-project.supabase.co";

// Supabase's admin API, faked: it records which sign-ins were deleted, and can be told to fail. Each sign-in made by
// account() belongs to an Apple account; a deleted one is gone (404), as in Supabase.
export interface FakeSupabase {
  deleted: string[];
  failing: boolean;
  // Runs while Supabase is "deleting", to stand in for the phone calling the API at that moment.
  meanwhile: (() => Promise<unknown>) | null;
  appleIds: Map<string, string | null>;
  deleteSignIn: DeleteSignIn;
  appleIdOf: AppleIdOf;
}

export function fakeSupabase(): FakeSupabase {
  const fake: FakeSupabase = {
    deleted: [],
    failing: false,
    meanwhile: null,
    appleIds: new Map(),
    deleteSignIn: async (id) => {
      if (fake.meanwhile !== null) await fake.meanwhile();
      if (fake.failing) return { deleted: false, reason: "Supabase answered 500" };
      fake.deleted.push(id);
      return { deleted: true };
    },
    appleIdOf: (id) =>
      Promise.resolve(fake.deleted.includes(id) ? { found: false } : { found: true, appleUserId: fake.appleIds.get(id) ?? null }),
  };
  return fake;
}

// Apple's REST API, faked: one-time codes for an Apple account, each usable once, and the refresh tokens revoked.
export interface FakeApple {
  signIn: AppleSignIn;
  unreachable: boolean;
  revokeFails: boolean;
  revoked: string[];
  // A fresh code, as the phone gets when that Apple account confirms with Face ID.
  code(appleUserId: string): string;
}

export function fakeApple(): FakeApple {
  const codes = new Map<string, string>();
  const fake: FakeApple = {
    unreachable: false,
    revokeFails: false,
    revoked: [],
    code(appleUserId) {
      const code = `code-${randomUUID()}`;
      codes.set(code, appleUserId);
      return code;
    },
    signIn: {
      redeem(code) {
        if (fake.unreachable) return Promise.resolve({ ok: false, reason: "unreachable", detail: "timeout" });
        const appleUserId = codes.get(code);
        if (appleUserId === undefined) return Promise.resolve({ ok: false, reason: "refused", detail: "invalid_grant" });
        codes.delete(code);
        return Promise.resolve({ ok: true, appleUserId, refreshToken: `refresh-${appleUserId}` });
      },
      revoke(refreshToken) {
        if (fake.revokeFails) return Promise.resolve({ revoked: false, detail: "Apple answered 500" });
        fake.revoked.push(refreshToken);
        return Promise.resolve({ revoked: true });
      },
    },
  };
  return fake;
}

export interface TestAccounts {
  app: FastifyInstance;
  supabase: FakeSupabase;
  apple: FakeApple;
  // The app's clock: real time unless a test sets it.
  clock: { now: Date | null };
  // What would have gone to Sentry: [message, reason].
  reported: [string, string][];
  // The accounts Notes' reading call was asked for (the job queue's readSoon), in order.
  readAsked: string[];
  // A fresh signed-in account each call, with its Authorization header and the Apple account it signed in with.
  // Nothing is in the database until it PUTs.
  account(): Promise<{ id: string; authorization: string; appleUserId: string }>;
}

// stagingRoutes: build the app as staging does, with its sample and nudge routes (Claude left out of the nightly job:
// the hand-written list). ai: Anthropic, faked, for rerolls; without it a reroll is as with no key.
// voyage: Voyage AI, faked, for Notes search by meaning; without it, as with no key.
// traces: the chat inspector's, as the Mac's API keeps them (tracesFor).
export async function testAccounts(
  pool: pg.Pool,
  {
    stagingRoutes = false,
    ai = null,
    voyage = null,
    draftsOn = true,
    traces = null,
  }: { stagingRoutes?: boolean; ai?: Ai | null; voyage?: Voyage | null; draftsOn?: boolean; traces?: AgentTraces | null } = {},
): Promise<TestAccounts> {
  const { publicKey, privateKey } = await generateKeyPair("ES256");
  const keys = createLocalJWKSet({ keys: [{ ...(await exportJWK(publicKey)), kid: "test-key", alg: "ES256" }] });
  const supabase = fakeSupabase();
  const apple = fakeApple();
  const reported: [string, string][] = [];
  const readAsked: string[] = [];
  const clock: { now: Date | null } = { now: null };
  const app = buildApp({
    auth: { supabaseUrl, keys, allowTestUsers: false },
    users: createUserStore(pool, { pretendDays: stagingRoutes }),
    friends: createFriendStore(pool, makeDates),
    bubbles: createBubbleStore(pool, ai),
    notes: { ...createNoteStore(pool), ...createPageStore(pool), ...createPageSaver(pool), ...createNoteBin(pool), ...createNoteList(pool), ...createLineChanger(pool), ...createLineFinder(pool), ...createCloseFinder(pool, voyage, (message, reason) => reported.push([message, reason])), ...createKnowsStore(pool) },
    reminders: { ...createReminderStore(pool), ...createReminderAnswers(pool), ...createDeviceStore(pool) },
    regulars: createRegularStore(pool),
    // On, with Anthropic faked by `ai` (or none: the agent is off).
    agent: createAgent(pool, ai, {
      on: { tell: true, tidy: true },
      friends: createFriendStore(pool, makeDates),
      users: createUserStore(pool, { pretendDays: stagingRoutes }),
      traces,
    }),
    traces,
    draftsOn,
    now: () => clock.now ?? new Date(),
    deletion: {
      deleteSignIn: supabase.deleteSignIn,
      appleIdOf: supabase.appleIdOf,
      apple: apple.signIn,
      report: (message, reason) => reported.push([message, reason]),
    },
    ready: () => Promise.resolve([]),
    commit: "unknown",
    stagingRoutes,
    nudges: { maker: createNudgeMaker(pool, null, { pretendDays: stagingRoutes }), days: pretendDays(pool, makeDates) },
    checkIns: checkInStore(pool, { pretendDays: stagingRoutes }),
    readSoon: (userId) => readAsked.push(userId),
  });
  await app.ready();
  return {
    app,
    supabase,
    apple,
    clock,
    reported,
    readAsked,
    async account() {
      const id = randomUUID();
      const appleUserId = `001234.${id.replaceAll("-", "")}`;
      supabase.appleIds.set(id, appleUserId);
      // As Supabase issues it for a Sign in with Apple user.
      const token = await new SignJWT({
        aud: "authenticated",
        sub: id,
        role: "authenticated",
        is_anonymous: false,
        app_metadata: { provider: "apple", providers: ["apple"] },
      })
        .setProtectedHeader({ alg: "ES256", kid: "test-key" })
        .setIssuer(`${supabaseUrl}/auth/v1`)
        .setIssuedAt()
        .setExpirationTime("1h")
        .sign(privateKey);
      return { id, authorization: `Bearer ${token}`, appleUserId };
    },
  };
}
