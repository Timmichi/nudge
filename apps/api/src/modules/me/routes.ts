import type { FastifyInstance } from "fastify";
import type { ZodTypeProvider } from "fastify-type-provider-zod";
import { z } from "zod";
import { Unauthorized } from "../auth/plugin.js";
import { canonicalTimeZone } from "./time-zone.js";
import type { UserStore } from "./users.js";

export const Me = z.object({ id: z.string(), timeZone: z.string() });
const NotFound = z.object({ error: z.literal("not_found") });
const BadTimeZone = z.object({ error: z.literal("bad_time_zone") });
const SaveMe = z.object({ timeZone: z.string().min(1).max(64) });

// Your account (spec F1). PUT makes it the first time and updates your time zone after that; GET reads it.
export function meRoutes(users: UserStore) {
  return (app: FastifyInstance): void => {
    const routes = app.withTypeProvider<ZodTypeProvider>();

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
          description: "The phone sends its time zone on sign-in, each time the app opens, and when it changes.",
          security: [{ bearerAuth: [] }],
          body: SaveMe,
          response: { 200: Me, 400: BadTimeZone, 401: Unauthorized },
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
