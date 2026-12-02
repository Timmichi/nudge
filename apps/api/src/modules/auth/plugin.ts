import type { FastifyInstance, FastifyReply, FastifyRequest } from "fastify";
import { z } from "zod";
import type { VerifyToken } from "./verify.js";

declare module "fastify" {
  interface FastifyRequest {
    userId: string;
  }
}

export const Unauthorized = z.object({ error: z.literal("unauthorized") });

// Every route registered inside `routes` needs a valid session. A request without one gets 401 and nothing more.
export function requireSession(verify: VerifyToken, routes: (app: FastifyInstance) => void) {
  return (app: FastifyInstance): void => {
    app.decorateRequest("userId", "");
    app.addHook("onRequest", async (request: FastifyRequest, reply: FastifyReply) => {
      const match = /^Bearer (\S+)$/i.exec(request.headers.authorization ?? "");
      const userId = match?.[1] === undefined ? null : await verify(match[1]);
      if (userId === null) {
        return reply.code(401).send({ error: "unauthorized" });
      }
      request.userId = userId;
    });
    routes(app);
  };
}
