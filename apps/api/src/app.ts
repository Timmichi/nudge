import fastifySwagger from "@fastify/swagger";
import Fastify, { type FastifyInstance, type FastifyServerOptions } from "fastify";
import { jsonSchemaTransform, serializerCompiler, validatorCompiler } from "fastify-type-provider-zod";
import { requireSession } from "./modules/auth/plugin.js";
import { createTokenVerifier, type AuthConfig } from "./modules/auth/verify.js";
import { debugRoutes } from "./modules/debug/routes.js";
import type { ReadinessCheck } from "./modules/health/readiness.js";
import { healthRoutes } from "./modules/health/routes.js";
import { meRoutes } from "./modules/me/routes.js";
import type { DeleteSignIn } from "./modules/me/supabase-admin.js";
import type { UserStore } from "./modules/me/users.js";

// Sign-in tokens never reach the logs (the 6 Nov incident: a token printed into a transcript).
// Fastify's request log leaves headers out anyway; this also covers any log line that includes them.
export const logRedaction = {
  paths: ["req.headers.authorization", "headers.authorization", "*.headers.authorization"],
  censor: "[redacted]",
};

export interface AppConfig {
  auth: AuthConfig;
  // Account rows (users table). The server passes the real store; unit tests pass one in memory.
  users: UserStore;
  // Deletes a Supabase sign-in (DELETE /v1/me). null when SUPABASE_SECRET_KEY isn't set: deleting then answers 503.
  deleteSignIn: DeleteSignIn | null;
  // What /health/ready checks. The server passes the real database check; tests can pass their own.
  ready: ReadinessCheck;
  // The commit this server was built from (release.ts), which GET /health reports.
  commit: string;
  // Staging's POST /debug/error, which throws to prove errors reach Sentry. Only when APP_ENV is "staging".
  stagedErrorRoute: boolean;
}

// Builds the app without listening, so tests can call it with inject().
// Every route declares Zod schemas: they validate requests, shape responses, and become openapi.json.
export function buildApp(config: AppConfig, options: FastifyServerOptions = {}): FastifyInstance {
  const app = Fastify(options);
  app.setValidatorCompiler(validatorCompiler);
  app.setSerializerCompiler(serializerCompiler);
  app.register(fastifySwagger, {
    openapi: {
      info: { title: "Nudge API", version: "0.1.0" },
      components: {
        securitySchemes: { bearerAuth: { type: "http", scheme: "bearer", bearerFormat: "JWT" } },
      },
    },
    transform: jsonSchemaTransform,
  });
  app.register(healthRoutes(config.ready, config.commit));
  app.register(requireSession(createTokenVerifier(config.auth), meRoutes(config.users, config.deleteSignIn)));
  if (config.stagedErrorRoute) app.register(debugRoutes);
  return app;
}
