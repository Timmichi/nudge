import { decodeJwt, importPKCS8, SignJWT } from "jose";

// Sign in with Apple's REST API, for deleting an account (spec F1, flow 4): the phone confirms with Apple and sends the
// one-time code it got; we hand that code to Apple, which tells us which Apple account confirmed and gives a refresh
// token, then we revoke that token, which removes Nudge from the person's Apple ID. Apple only takes these calls from
// the app's own developer, so each one carries a short note signed with our Sign in with Apple key.
const appleBase = "https://appleid.apple.com";

export interface AppleKey {
  // The 10-character Team ID from the Apple Developer site.
  teamId: string;
  // The 10-character id of the Sign in with Apple key.
  keyId: string;
  // The .p8 file's text (PKCS #8, "-----BEGIN PRIVATE KEY-----…").
  privateKey: string;
  // The app's bundle id for this environment (so.trynudge.app or so.trynudge.app.staging).
  clientId: string;
}

// The key the server was given, if every part is there. Railway keeps newlines in a pasted .p8; a value written on
// one line with \n in it works too.
export function appleKeyFrom(env: NodeJS.ProcessEnv): AppleKey | null {
  const teamId = env.APPLE_TEAM_ID?.trim() ?? "";
  const keyId = env.APPLE_KEY_ID?.trim() ?? "";
  const clientId = env.APPLE_CLIENT_ID?.trim() ?? "";
  const privateKey = (env.APPLE_PRIVATE_KEY ?? "").replace(/\\n/g, "\n").trim();
  if (teamId === "" || keyId === "" || clientId === "" || !privateKey.includes("BEGIN PRIVATE KEY")) return null;
  return { teamId, keyId, privateKey, clientId };
}

export type Redeemed =
  | { ok: true; appleUserId: string; refreshToken: string }
  // refused: Apple said no to the code (expired, used, or not ours). unreachable: Apple didn't answer properly.
  | { ok: false; reason: "refused" | "unreachable"; detail: string };

export interface AppleSignIn {
  redeem(code: string): Promise<Redeemed>;
  // True once Apple has revoked it (Apple answers 200 for a token that was already revoked too).
  revoke(refreshToken: string): Promise<{ revoked: true } | { revoked: false; detail: string }>;
}

export function appleSignIn(key: AppleKey, fetchImpl: typeof fetch = fetch): AppleSignIn {
  let signingKey: Promise<CryptoKey> | undefined;

  // The note that proves a call comes from Nudge's developer team. Apple allows up to six months; ours lasts 5 minutes.
  async function clientSecret(): Promise<string> {
    signingKey ??= importPKCS8(key.privateKey, "ES256");
    return new SignJWT({})
      .setProtectedHeader({ alg: "ES256", kid: key.keyId })
      .setIssuer(key.teamId)
      .setIssuedAt()
      .setExpirationTime("5m")
      .setAudience(appleBase)
      .setSubject(key.clientId)
      .sign(await signingKey);
  }

  async function post(path: string, fields: Record<string, string>): Promise<Response> {
    const body = new URLSearchParams({ client_id: key.clientId, client_secret: await clientSecret(), ...fields });
    return fetchImpl(`${appleBase}${path}`, {
      method: "POST",
      headers: { "content-type": "application/x-www-form-urlencoded" },
      body,
      signal: AbortSignal.timeout(5000),
    });
  }

  return {
    async redeem(code) {
      let res: Response;
      try {
        // No redirect_uri: the code comes from the app, which never sends one.
        res = await post("/auth/token", { grant_type: "authorization_code", code });
      } catch (error) {
        return { ok: false, reason: "unreachable", detail: error instanceof Error ? error.message : String(error) };
      }
      const answer: unknown = await res.json().catch(() => null);
      // invalid_grant: the code is expired, already used, or for another app; confirming again fixes it. Any other
      // 400 (invalid_client, invalid_request…) is our own setup being wrong, which confirming again never fixes.
      if (res.status === 400 && errorName(answer) === "invalid_grant") {
        return { ok: false, reason: "refused", detail: "invalid_grant" };
      }
      if (!res.ok) {
        return { ok: false, reason: "unreachable", detail: `Apple answered ${String(res.status)} ${errorName(answer)}` };
      }
      const fields = (answer ?? {}) as { refresh_token?: unknown; id_token?: unknown };
      if (typeof fields.refresh_token !== "string" || typeof fields.id_token !== "string") {
        return { ok: false, reason: "unreachable", detail: "Apple's answer had no refresh_token or id_token" };
      }
      // Who confirmed. The id_token came straight from Apple over HTTPS in answer to our own signed call, so its
      // contents are read without checking its signature.
      let appleUserId: unknown;
      try {
        appleUserId = decodeJwt(fields.id_token).sub;
      } catch {
        return { ok: false, reason: "unreachable", detail: "Apple's id_token isn't a JWT" };
      }
      if (typeof appleUserId !== "string" || appleUserId === "") {
        return { ok: false, reason: "unreachable", detail: "Apple's id_token had no sub" };
      }
      return { ok: true, appleUserId, refreshToken: fields.refresh_token };
    },

    async revoke(refreshToken) {
      try {
        const res = await post("/auth/revoke", { token: refreshToken, token_type_hint: "refresh_token" });
        await res.body?.cancel().catch(() => undefined);
        return res.ok ? { revoked: true } : { revoked: false, detail: `Apple answered ${String(res.status)}` };
      } catch (error) {
        return { revoked: false, detail: error instanceof Error ? error.message : String(error) };
      }
    },
  };
}

function errorName(answer: unknown): string {
  const error = (answer as { error?: unknown } | null)?.error;
  return typeof error === "string" ? error : "(no error name)";
}
