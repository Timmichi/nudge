import type { FastifyInstance } from "fastify";
import type { ZodTypeProvider } from "fastify-type-provider-zod";
import { z } from "zod";
import type { ReadinessCheck } from "./readiness.js";

// commit: the commit the server was built from (release.ts), so a deploy can prove which commit answers.
export const Health = z.object({ status: z.literal("ok"), commit: z.string() });
export const Ready = z.object({ status: z.literal("ready") });
export const NotReady = z.object({ status: z.literal("not_ready"), missing: z.array(z.string()) });

// GET /health answers while the process is up. GET /health/ready answers 200 only when it can serve traffic.
export function healthRoutes(ready: ReadinessCheck, commit: string) {
  return (app: FastifyInstance): void => {
    const typed = app.withTypeProvider<ZodTypeProvider>();
    typed.get(
      "/health",
      { schema: { operationId: "getHealth", summary: "The process is up", response: { 200: Health } } },
      () => ({ status: "ok" as const, commit }),
    );
    typed.get(
      "/health/ready",
      {
        schema: {
          operationId: "getReady",
          summary: "The database answers and every migration is applied",
          response: { 200: Ready, 503: NotReady },
        },
      },
      async (_request, reply) => {
        const missing = await ready();
        if (missing.length > 0) return reply.code(503).send({ status: "not_ready" as const, missing });
        return { status: "ready" as const };
      },
    );
  };
}
