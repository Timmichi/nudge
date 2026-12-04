import { randomUUID } from "node:crypto";
import { createLocalJWKSet, exportJWK, generateKeyPair, SignJWT } from "jose";
import type { FastifyInstance } from "fastify";
import type pg from "pg";
import { buildApp } from "../../src/app.js";
import type { DeleteSignIn } from "../../src/modules/me/supabase-admin.js";
import { createUserStore } from "../../src/modules/me/users.js";

// Two-account test support (spec F1): the real app and the real database, with sign-in tokens made here instead of
// by Supabase. Every route that reads or changes someone's data gets an "account B can't touch A's" test.
const supabaseUrl = "https://test-project.supabase.co";

// Supabase's admin API, faked: it records which sign-ins were deleted, and can be told to fail.
export interface FakeSupabase {
  deleted: string[];
  failing: boolean;
  deleteSignIn: DeleteSignIn;
}

export function fakeSupabase(): FakeSupabase {
  const fake: FakeSupabase = {
    deleted: [],
    failing: false,
    deleteSignIn: (id) => {
      if (fake.failing) return Promise.resolve({ deleted: false, reason: "Supabase answered 500" });
      fake.deleted.push(id);
      return Promise.resolve({ deleted: true });
    },
  };
  return fake;
}

export interface TestAccounts {
  app: FastifyInstance;
  supabase: FakeSupabase;
  // A fresh signed-in account each call, with its Authorization header. Nothing is in the database until it PUTs.
  account(): Promise<{ id: string; authorization: string }>;
}

export async function testAccounts(pool: pg.Pool): Promise<TestAccounts> {
  const { publicKey, privateKey } = await generateKeyPair("ES256");
  const keys = createLocalJWKSet({ keys: [{ ...(await exportJWK(publicKey)), kid: "test-key", alg: "ES256" }] });
  const supabase = fakeSupabase();
  const app = buildApp({
    auth: { supabaseUrl, keys, allowTestUsers: false },
    users: createUserStore(pool),
    deleteSignIn: supabase.deleteSignIn,
    ready: () => Promise.resolve([]),
    commit: "unknown",
    stagedErrorRoute: false,
  });
  await app.ready();
  return {
    app,
    supabase,
    async account() {
      const id = randomUUID();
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
      return { id, authorization: `Bearer ${token}` };
    },
  };
}
