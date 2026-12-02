import { createRemoteJWKSet, errors, jwtVerify, type JWTVerifyGetKey } from "jose";

export interface AuthConfig {
  // The Supabase project's URL, e.g. https://abcd.supabase.co. Tokens must come from this project.
  supabaseUrl: string;
  // The project's public signing keys. Defaults to Supabase's published key set; tests pass a local one.
  keys?: JWTVerifyGetKey;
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

// Checks a Supabase access token: signed by the project's asymmetric key, issued by the project,
// meant for a signed-in user, not expired. Returns the user's id, or null for a token that fails those checks.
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
      return typeof payload.sub === "string" && payload.sub !== "" ? payload.sub : null;
    } catch (error) {
      if (TOKEN_PROBLEMS.some((problem) => error instanceof problem)) return null;
      // Anything else (Supabase's key service timing out, answering 503 or sending bad JSON) is an outage.
      throw error;
    }
  };
}
