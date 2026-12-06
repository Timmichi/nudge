import { decodeJwt, decodeProtectedHeader, exportPKCS8, generateKeyPair, SignJWT } from "jose";
import { describe, expect, it } from "vitest";
import { appleKeyFrom, appleSignIn, type AppleKey } from "../src/modules/me/apple.js";

// Sign in with Apple's REST API, faked: no network. Expected requests and answers from Apple's docs ("Generate and
// validate tokens", "Revoke tokens", "Creating a client secret"): form-encoded POSTs with client_id and a client_secret
// signed ES256 with the key's kid, iss = Team ID, aud = https://appleid.apple.com, sub = the bundle id.
async function key(): Promise<AppleKey> {
  const { privateKey } = await generateKeyPair("ES256", { extractable: true });
  return { teamId: "TEAM123456", keyId: "KEY1234567", privateKey: await exportPKCS8(privateKey), clientId: "so.trynudge.app" };
}

interface Seen {
  url: string;
  form: URLSearchParams;
}

function appleAnswering(status: number, body: unknown, seen: Seen[]): typeof fetch {
  return (input, init) => {
    seen.push({ url: input as string, form: init?.body as URLSearchParams });
    return Promise.resolve(new Response(body === null ? null : JSON.stringify(body), { status }));
  };
}

async function idToken(sub: string): Promise<string> {
  const { privateKey } = await generateKeyPair("ES256");
  return new SignJWT({}).setProtectedHeader({ alg: "ES256" }).setSubject(sub).sign(privateKey);
}

describe("handing Apple the code from the phone", () => {
  // Break: a wrong field, audience or subject in the signed note and Apple refuses every delete.
  it("posts the code with a client secret Apple accepts", async () => {
    const seen: Seen[] = [];
    const answer = { refresh_token: "r1", id_token: await idToken("001234.abcd"), access_token: "a", token_type: "Bearer" };
    const apple = appleSignIn(await key(), appleAnswering(200, answer, seen));

    expect(await apple.redeem("the-code")).toEqual({ ok: true, appleUserId: "001234.abcd", refreshToken: "r1" });
    expect(seen[0]?.url).toBe("https://appleid.apple.com/auth/token");
    const form = seen[0]?.form;
    expect(form?.get("grant_type")).toBe("authorization_code");
    expect(form?.get("code")).toBe("the-code");
    expect(form?.get("client_id")).toBe("so.trynudge.app");
    expect(form?.has("redirect_uri")).toBe(false);
    const secret = form?.get("client_secret") ?? "";
    expect(decodeProtectedHeader(secret)).toMatchObject({ alg: "ES256", kid: "KEY1234567" });
    expect(decodeJwt(secret)).toMatchObject({ iss: "TEAM123456", aud: "https://appleid.apple.com", sub: "so.trynudge.app" });
  });

  // Break: treating a refused code as "Apple is down" would say try again forever instead of asking for Face ID.
  it("calls a 400 from Apple refused", async () => {
    const apple = appleSignIn(await key(), appleAnswering(400, { error: "invalid_grant" }, []));
    expect(await apple.redeem("old")).toEqual({ ok: false, reason: "refused", detail: "invalid_grant" });
  });

  // Break: calling our own wrong setup (invalid_client) "refused" would ask for Face ID again and again, never fixed.
  it("calls any other 400 unreachable, since confirming again won't fix it", async () => {
    const apple = appleSignIn(await key(), appleAnswering(400, { error: "invalid_client" }, []));
    expect(await apple.redeem("c")).toMatchObject({ ok: false, reason: "unreachable" });
  });

  // Break: treating Apple being down as a refused code would ask for Face ID instead of saying try again.
  it("calls a 500 unreachable", async () => {
    const apple = appleSignIn(await key(), appleAnswering(500, null, []));
    expect(await apple.redeem("c")).toMatchObject({ ok: false, reason: "unreachable" });
  });

  // Break: reading a garbled id_token without a guard throws, and the delete answers an undeclared 500.
  it("calls a garbled id_token unreachable", async () => {
    const apple = appleSignIn(await key(), appleAnswering(200, { refresh_token: "r", id_token: "not-a-jwt" }, []));
    expect(await apple.redeem("c")).toMatchObject({ ok: false, reason: "unreachable" });
  });
});

describe("revoking at Apple", () => {
  // Break: sending the wrong token or hint leaves Nudge in the person's Apple ID while saying it's gone.
  it("posts the refresh token with its hint", async () => {
    const seen: Seen[] = [];
    const apple = appleSignIn(await key(), appleAnswering(200, null, seen));

    expect(await apple.revoke("r1")).toEqual({ revoked: true });
    expect(seen[0]?.url).toBe("https://appleid.apple.com/auth/revoke");
    expect(seen[0]?.form.get("token")).toBe("r1");
    expect(seen[0]?.form.get("token_type_hint")).toBe("refresh_token");
  });
});

describe("the Sign in with Apple key from the environment", () => {
  // Break: a .p8 pasted on one line with \n would fail to load, and every delete would answer 503.
  it("reads a key pasted on one line with \\n", async () => {
    const { privateKey } = await key();
    const env = { APPLE_TEAM_ID: "T", APPLE_KEY_ID: "K", APPLE_CLIENT_ID: "so.trynudge.app", APPLE_PRIVATE_KEY: privateKey.replaceAll("\n", "\\n") };
    expect(appleKeyFrom(env)?.privateKey).toBe(privateKey.trim());
  });

  // Break: a half-set key counted as usable would fail at Apple on every delete instead of a clear 503 and log.
  it("is missing if any part is", () => {
    expect(appleKeyFrom({ APPLE_TEAM_ID: "T", APPLE_KEY_ID: "K", APPLE_CLIENT_ID: "c" })).toBeNull();
  });
});
