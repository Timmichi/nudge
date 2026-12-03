import type { FastifyInstance } from "fastify";
import { StagedError } from "../../sentry.js";

// Staging only (spec section 8): POST /debug/error throws on purpose, to prove the API's errors reach
// Sentry. buildApp registers it only when APP_ENV is "staging", so production has no such route.
// Hidden from openapi.json: it's not part of the contract the app is generated from.
export function debugRoutes(app: FastifyInstance): void {
  app.post("/debug/error", { schema: { hide: true } }, () => {
    throw new StagedError();
  });
}
