import type { FastifyInstance } from "fastify";
import type { ZodTypeProvider } from "fastify-type-provider-zod";
import { z } from "zod";

export const Health = z.object({ status: z.literal("ok") });

// GET /health answers while the process is up. Readiness (database, migrations) is /health/ready, task 9.
export function healthRoutes(app: FastifyInstance): void {
  app.withTypeProvider<ZodTypeProvider>().get(
    "/health",
    {
      schema: {
        operationId: "getHealth",
        summary: "The process is up",
        response: { 200: Health },
      },
    },
    () => ({ status: "ok" as const }),
  );
}
