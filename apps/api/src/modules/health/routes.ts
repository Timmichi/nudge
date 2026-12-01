import type { FastifyInstance } from "fastify";

// GET /health answers while the process is up. Readiness (database, migrations) is /health/ready, task 9.
export function healthRoutes(app: FastifyInstance): void {
  app.get("/health", () => ({ status: "ok" }));
}
