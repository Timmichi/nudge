import type { FastifyInstance } from "fastify";
import { hasZodFastifySchemaValidationErrors, type ZodTypeProvider } from "fastify-type-provider-zod";
import { z } from "zod";
import { Unauthorized } from "../auth/plugin.js";
import { canonicalTimeZone } from "./time-zone.js";
import type { UserStore } from "./users.js";

export const Me = z.object({ id: z.string(), timeZone: z.string() });
const NotFound = z.object({ error: z.literal("not_found") });
// bad_time_zone: a name that isn't a real time zone; bad_request: a body that isn't { timeZone: "…" } at all.
const BadRequest = z.object({ error: z.enum(["bad_time_zone", "bad_request"]) });
const SaveMe = z.object({ timeZone: z.string().min(1).max(64) });

// Your account (spec F1). PUT makes it the first time and updates your time zone after that; GET reads it.
export function meRoutes(users: UserStore) {
  return (app: FastifyInstance): void => {
    const routes = app.withTypeProvider<ZodTypeProvider>();
    // A body that fails its schema (missing, too long, not text) or isn't JSON at all is a 400 in the shape the routes
    // declare, not Fastify's own error, which the declared 400 schema can't serialize (it became a 500). Anything
    // else, a server error included, goes on to Fastify's usual handling.
    app.setErrorHandler((error, _request, reply) => {
      const status = (error as { statusCode?: unknown }).statusCode;
      const clientError = typeof status === "number" && status >= 400 && status < 500;
      if (hasZodFastifySchemaValidationErrors(error) || clientError) return reply.code(400).send({ error: "bad_request" });
      throw error;
    });

    routes.get(
      "/v1/me",
      {
        schema: {
          operationId: "getMe",
          summary: "Your account",
          description: "404 until the first PUT /v1/me makes it.",
          security: [{ bearerAuth: [] }],
          response: { 200: Me, 401: Unauthorized, 404: NotFound },
        },
      },
      async (request, reply) => {
        const account = await users.find(request.userId);
        if (account === null) return reply.code(404).send({ error: "not_found" });
        return account;
      },
    );

    routes.put(
      "/v1/me",
      {
        schema: {
          operationId: "putMe",
          summary: "Make your account, or update its time zone",
          security: [{ bearerAuth: [] }],
          body: SaveMe,
          response: { 200: Me, 400: BadRequest, 401: Unauthorized },
        },
      },
      async (request, reply) => {
        const timeZone = canonicalTimeZone(request.body.timeZone);
        if (timeZone === null) return reply.code(400).send({ error: "bad_time_zone" });
        return users.saveTimeZone(request.userId, timeZone);
      },
    );
  };
}
