import fastifySwagger from "@fastify/swagger";
import Fastify, { type FastifyInstance, type FastifyServerOptions } from "fastify";
import { jsonSchemaTransform, serializerCompiler, validatorCompiler } from "fastify-type-provider-zod";
import { healthRoutes } from "./modules/health/routes.js";

// Builds the app without listening, so tests can call it with inject().
// Every route declares Zod schemas: they validate requests, shape responses, and become openapi.json.
export function buildApp(options: FastifyServerOptions = {}): FastifyInstance {
  const app = Fastify(options);
  app.setValidatorCompiler(validatorCompiler);
  app.setSerializerCompiler(serializerCompiler);
  app.register(fastifySwagger, {
    openapi: {
      info: { title: "Nudge API", version: "0.1.0" },
    },
    transform: jsonSchemaTransform,
  });
  app.register(healthRoutes);
  return app;
}
