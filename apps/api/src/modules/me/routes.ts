import type { FastifyInstance } from "fastify";
import type { ZodTypeProvider } from "fastify-type-provider-zod";
import { z } from "zod";
import { Unauthorized } from "../auth/plugin.js";

export const Me = z.object({ id: z.string() });

// GET /v1/me answers the signed-in user's id and nothing else (spec 001). User tables come in F1.
export function meRoutes(app: FastifyInstance): void {
  app.withTypeProvider<ZodTypeProvider>().get(
    "/v1/me",
    {
      schema: {
        operationId: "getMe",
        summary: "Who is signed in",
        security: [{ bearerAuth: [] }],
        response: { 200: Me, 401: Unauthorized },
      },
    },
    (request) => ({ id: request.userId }),
  );
}
