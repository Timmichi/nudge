import type { FastifyInstance } from "fastify";
import { StagedError } from "../../sentry.js";

// Staging and the Mac only, never production (spec section 8): POST /debug/error throws on purpose, to prove the
// API's errors reach Sentry. The server registers it only when this says so, so production has no such route.
export function stagingRoutesAllowed(env: Record<string, string | undefined>): boolean {
  // Also the Mac's API (pnpm dev, APP_ENV=local), so Debug builds' "Fill Today with samples" works there; a staged error
  // from it only reaches Sentry if a DSN is set, which pnpm dev doesn't.
  return env.APP_ENV === "staging" || env.APP_ENV === "local";
}

// The route needs no sign-in (a curl is the check), so anyone who finds staging's address can call it.
// At most one staged error a minute: a flood answers 429, which isn't reported, and can't use up the
// Sentry quota that production's real errors share.
const STAGED_ERROR_EVERY_MS = 60_000;

// Hidden from openapi.json: it's not part of the contract the app is generated from.
export function debugRoutes(app: FastifyInstance): void {
  let lastStagedAt = -Infinity;
  app.post("/debug/error", { schema: { hide: true } }, (_request, reply) => {
    const now = Date.now();
    if (now - lastStagedAt < STAGED_ERROR_EVERY_MS) {
      return reply.code(429).send({ message: "One staged error a minute. Try again shortly." });
    }
    lastStagedAt = now;
    throw new StagedError();
  });
}
