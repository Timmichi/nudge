import { createRemoteJWKSet, errors, jwtVerify, type JWTPayload, type JWTVerifyGetKey } from "jose";

export interface AuthConfig {
  // The Supabase project's URL, e.g. https://abcd.supabase.co. Tokens must come from this project.
  supabaseUrl: string;
  // The project's public signing keys. Defaults to Supabase's published key set; tests pass a local one.
  keys?: JWTVerifyGetKey;
  // Whether test users (Supabase anonymous sign-ins) count as signed in. Only on the Mac and in CI tests:
  // see testSignInAllowed.
  allowTestUsers: boolean;
}

// Test users are allowed only on the Mac: ALLOW_TEST_SIGN_IN is exactly "true" and APP_ENV is exactly "local".
// Deploys never set APP_ENV=local, so the flag copied to staging or production, a missing APP_ENV, or a
// misspelled value all mean no (spec section 9, test sign-in).
export function testSignInAllowed(env: Record<string, string | undefined>): boolean {
  return env.ALLOW_TEST_SIGN_IN === "true" && env.APP_ENV === "local";
}

export type VerifyToken = (token: string) => Promise<string | null>;

// The errors that mean "this token is no good". Only these become 401; every other error is an outage.
const TOKEN_PROBLEMS = [
  errors.JWTExpired,
  errors.JWTClaimValidationFailed,
  errors.JWTInvalid,
  errors.JWSInvalid,
  errors.JWSSignatureVerificationFailed,
  errors.JWKSNoMatchingKey,
  errors.JWKSMultipleMatchingKeys,
  errors.JOSEAlgNotAllowed,
  errors.JOSENotSupported,
];

// Supabase marks a test user (an anonymous sign-in) with is_anonymous: true and an "anonymous" sign-in method
// in amr. Anything but an explicit is_anonymous: false counts as a test user, so a missing or reformatted claim
// is refused rather than let through.
function isTestUser(payload: JWTPayload): boolean {
  const methods: unknown[] = Array.isArray(payload.amr) ? payload.amr : [];
  const signedInAnonymously = methods.some(
    (entry) => typeof entry === "object" && entry !== null && "method" in entry && entry.method === "anonymous",
  );
  return payload.is_anonymous !== false || signedInAnonymously;
}

// The ways of proving who you are that Supabase records in a token's amr and that aren't Sign in with Apple: email
// passwords and codes, phone codes, magic links and links from invite or recovery emails.
const NOT_APPLE_METHODS = new Set(["password", "otp", "magiclink", "email/signup", "email_change", "recovery", "invite"]);

// Whether this is a Sign in with Apple account signed in with Apple. Supabase writes app_metadata (users can't change
// it): provider is the way the account was first made, providers every way linked to it. The amr claim says how this
// session signed in, so an Apple account that also has an email linked is refused when it signs in by email. Email,
// phone or any other way is refused (spec F1: Sign in with Apple only), so a sign-in method turned on by mistake in
// Supabase still can't get in.
function signedInWithApple(payload: JWTPayload): boolean {
  const meta = payload.app_metadata;
  if (typeof meta !== "object" || meta === null) return false;
  const { provider, providers } = meta as { provider?: unknown; providers?: unknown };
  const appleAccount = provider === "apple" || (Array.isArray(providers) && providers.includes("apple"));
  const methods: unknown[] = Array.isArray(payload.amr) ? payload.amr : [];
  const notApple = methods.some(
    (entry) =>
      typeof entry === "object" && entry !== null && "method" in entry && NOT_APPLE_METHODS.has(String(entry.method)),
  );
  return appleAccount && !notApple;
}

// Checks a Supabase access token: signed by the project's asymmetric key, issued by the project,
// meant for a signed-in user, not expired, and either a Sign in with Apple account or a test user where test
// users are allowed. Returns the user's id, or null for a token that fails those checks.
// If the keys themselves can't be fetched (Supabase slow or down), it throws instead: that request becomes a
// logged 500, not a 401, so an outage never looks like everyone being signed out.
// No Supabase secret is needed: only the public keys.
export function createTokenVerifier(config: AuthConfig): VerifyToken {
  const issuer = `${config.supabaseUrl.replace(/\/+$/, "")}/auth/v1`;
  const keys = config.keys ?? createRemoteJWKSet(new URL(`${issuer}/.well-known/jwks.json`));
  return async (token) => {
    try {
      const { payload } = await jwtVerify(token, keys, {
        issuer,
        audience: "authenticated",
        algorithms: ["ES256", "RS256"],
      });
      if (isTestUser(payload) ? !config.allowTestUsers : !signedInWithApple(payload)) return null;
      return typeof payload.sub === "string" && payload.sub !== "" ? payload.sub : null;
    } catch (error) {
      if (TOKEN_PROBLEMS.some((problem) => error instanceof problem)) return null;
      // Anything else (Supabase's key service timing out, answering 503 or sending bad JSON) is an outage.
      throw error;
    }
  };
}
