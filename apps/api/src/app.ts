import Fastify, { type FastifyInstance, type FastifyServerOptions } from "fastify";
import { healthRoutes } from "./modules/health/routes.js";

// Builds the app without listening, so tests can call it with inject().
export function buildApp(options: FastifyServerOptions = {}): FastifyInstance {
  const app = Fastify(options);
  app.register(healthRoutes);
  return app;
}
