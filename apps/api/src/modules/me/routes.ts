import type { FastifyInstance } from "fastify";
import { hasZodFastifySchemaValidationErrors, type ZodTypeProvider } from "fastify-type-provider-zod";
import { z } from "zod";
import { Unauthorized } from "../auth/plugin.js";
import { canonicalTimeZone } from "./time-zone.js";
import type { DeleteSignIn } from "./supabase-admin.js";
import type { UserStore } from "./users.js";

export const Me = z.object({ id: z.string(), timeZone: z.string() });
const NotFound = z.object({ error: z.literal("not_found") });
// bad_time_zone: a name that isn't a real time zone; bad_request: a body that isn't { timeZone: "…" } at all.
const BadRequest = z.object({ error: z.enum(["bad_time_zone", "bad_request"]) });
const SaveMe = z.object({ timeZone: z.string().min(1).max(64) });
const TryAgain = z.object({ error: z.literal("try_again") });

// Your account (spec F1). PUT makes it the first time and updates your time zone after that; GET reads it;
// DELETE removes it with everything of yours, then your Supabase sign-in. deleteSignIn is null when the server has
// no SUPABASE_SECRET_KEY: then DELETE refuses before touching anything, so no account is left half-deleted.
export function meRoutes(users: UserStore, deleteSignIn: DeleteSignIn | null) {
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

    routes.delete(
      "/v1/me",
      {
        schema: {
          operationId: "deleteMe",
          summary: "Delete your account and everything in it",
          description:
            "204 once your account and your sign-in are both gone. 503 means try again: the same sign-in finishes it.",
          security: [{ bearerAuth: [] }],
          response: { 204: z.null(), 401: Unauthorized, 503: TryAgain },
        },
      },
      async (request, reply) => {
        if (deleteSignIn === null) {
          request.log.error("DELETE /v1/me refused: SUPABASE_SECRET_KEY is missing or not an sb_secret_ key");
          return reply.code(503).send({ error: "try_again" });
        }
        // Your rows first: if the sign-in delete then fails, a retry with the same token finishes it.
        await users.remove(request.userId);
        const result = await deleteSignIn(request.userId);
        if (!result.deleted) {
          request.log.error(
            { reason: result.reason },
            "DELETE /v1/me: the account rows are gone but Supabase didn't delete the sign-in",
          );
          return reply.code(503).send({ error: "try_again" });
        }
        // Again, in case the phone made the account again (PUT /v1/me on opening) while Supabase was deleting the sign-in.
        await users.remove(request.userId);
        return reply.code(204).send(null);
      },
    );
  };
}
