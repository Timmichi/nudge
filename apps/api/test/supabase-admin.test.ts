import { createServer, type IncomingMessage, type Server } from "node:http";
import type { AddressInfo } from "node:net";
import { afterEach, describe, expect, it } from "vitest";
import { supabaseAppleIdOf, supabaseSignInDeleter, usableSecretKey } from "../src/modules/me/supabase-admin.js";

// Supabase's admin API is faked by a local server: no network, no real project. Expected answers from plan.md
// "API" (a sign-in that's already gone counts as deleted) and Supabase's admin API (DELETE /auth/v1/admin/users/:id).
let server: Server | undefined;

afterEach(async () => {
  await new Promise<void>((resolve) => { if (server === undefined) resolve(); else server.close(() => { resolve(); }); });
  server = undefined;
});

async function supabaseAnswering(status: number, seen: IncomingMessage[] = [], body = "{}"): Promise<string> {
  server = createServer((req, res) => {
    seen.push(req);
    res.statusCode = status;
    res.end(body);
  });
  await new Promise<void>((resolve) => server?.listen(0, "127.0.0.1", resolve));
  const { port } = server.address() as AddressInfo;
  return `http://127.0.0.1:${String(port)}`;
}

describe("deleting a Supabase sign-in", () => {
  it("sends DELETE to the admin API for that user, with the secret key as apikey", async () => {
    const seen: IncomingMessage[] = [];
    const url = await supabaseAnswering(200, seen);
    expect(await supabaseSignInDeleter(url, "sb_secret_test")("8f3c2a1e-0000-4000-8000-000000000001")).toEqual({ deleted: true });
    expect(seen[0]?.method).toBe("DELETE");
    expect(seen[0]?.url).toBe("/auth/v1/admin/users/8f3c2a1e-0000-4000-8000-000000000001");
    expect(seen[0]?.headers.apikey).toBe("sb_secret_test");
  });

  it("counts a sign-in that's already gone (404) as deleted", async () => {
    expect(await supabaseSignInDeleter(await supabaseAnswering(404), "k")("u")).toEqual({ deleted: true });
  });

  it.each([500, 401, 429])("reports a failure when Supabase answers %i", async (status) => {
    expect(await supabaseSignInDeleter(await supabaseAnswering(status), "k")("u")).toEqual({
      deleted: false,
      reason: `Supabase answered ${String(status)}`,
    });
  });

  it("reports a failure when Supabase can't be reached", async () => {
    expect(await supabaseSignInDeleter("http://127.0.0.1:1", "k")("u")).toMatchObject({ deleted: false });
  });
});

// Which values of SUPABASE_SECRET_KEY the server will use. Anything else means DELETE refuses before touching data.
describe("usableSecretKey", () => {
  it.each([
    ["sb_secret_abc123", "sb_secret_abc123"],
    ["  sb_secret_abc123\n", "sb_secret_abc123"],
  ])("uses %j", (value, key) => {
    expect(usableSecretKey(value)).toBe(key);
  });

  it.each([[undefined], [""], ["eyJhbGciOiJIUzI1NiJ9.old-service-role"], ["sb_publishable_abc"], ["sb_secret_"]])(
    "refuses %j",
    (value) => {
      expect(usableSecretKey(value)).toBeNull();
    },
  );
});

// Supabase's admin GET /auth/v1/admin/users/:id answers the user with identities; an Apple one keeps Apple's id for the
// person in identity_data.sub and as its id (identity_id is Supabase's own uuid). Break: reading the wrong field would
// refuse every delete as not_you, or accept anyone.
describe("finding the Apple account behind a sign-in", () => {
  it("answers the Apple identity's id for the person", async () => {
    const seen: IncomingMessage[] = [];
    const body = JSON.stringify({ id: "u1", identities: [{ identity_id: "5b1f0c2e-0000-4000-8000-000000000009", id: "001234.abcd", provider: "apple", identity_data: { sub: "001234.abcd" } }] });
    const url = await supabaseAnswering(200, seen, body);
    expect(await supabaseAppleIdOf(url, "sb_secret_test")("u1")).toEqual({ found: true, appleUserId: "001234.abcd" });
    expect(seen[0]?.method).toBe("GET");
    expect(seen[0]?.url).toBe("/auth/v1/admin/users/u1");
    expect(seen[0]?.headers.apikey).toBe("sb_secret_test");
  });

  it("answers no Apple account for a sign-in without one (a test user)", async () => {
    const url = await supabaseAnswering(200, [], JSON.stringify({ id: "u1", identities: [] }));
    expect(await supabaseAppleIdOf(url, "sb_secret_test")("u1")).toEqual({ found: true, appleUserId: null });
  });

  // Break: reading a garbled answer as "no identities" would skip confirming with Apple and delete the account.
  it("answers an error, never 'no Apple account', for an answer it can't read", async () => {
    const garbled = await supabaseAnswering(200, [], "{not json");
    expect(await supabaseAppleIdOf(garbled, "sb_secret_test")("u1")).toHaveProperty("error");
    await new Promise<void>((resolve) => server?.close(() => { resolve(); }));
    const noList = await supabaseAnswering(200, [], JSON.stringify({ id: "u1" }));
    expect(await supabaseAppleIdOf(noList, "sb_secret_test")("u1")).toHaveProperty("error");
    for (const identities of [[{}], [null]]) {
      await new Promise<void>((resolve) => server?.close(() => { resolve(); }));
      const odd = await supabaseAnswering(200, [], JSON.stringify({ id: "u1", identities }));
      expect(await supabaseAppleIdOf(odd, "sb_secret_test")("u1")).toHaveProperty("error");
    }
  });

  it("answers not found once the sign-in is gone", async () => {
    const url = await supabaseAnswering(404);
    expect(await supabaseAppleIdOf(url, "sb_secret_test")("u1")).toEqual({ found: false });
  });

  it("answers an error when Supabase fails", async () => {
    const url = await supabaseAnswering(500);
    expect(await supabaseAppleIdOf(url, "sb_secret_test")("u1")).toEqual({ error: "Supabase answered 500" });
  });
});

