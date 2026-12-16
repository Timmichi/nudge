import type { FastifyInstance } from "fastify";
import { hasZodFastifySchemaValidationErrors } from "fastify-type-provider-zod";

// A body or URL that fails its schema (missing, too long, not text) or isn't JSON at all is a 400 { error:
// "bad_request" }, the shape every route declares, not Fastify's own error, which a declared 400 schema can't
// serialize (it became a 500). Anything else, a server error included, goes on to Fastify's usual handling.
export function answerBadRequests(app: FastifyInstance): void {
  app.setErrorHandler((error, _request, reply) => {
    const status = (error as { statusCode?: unknown }).statusCode;
    // Over a route's rate limit (the agent's 5 a minute).
    if (status === 429) return reply.code(429).send({ error: "too_many" });
    const clientError = typeof status === "number" && status >= 400 && status < 500;
    if (hasZodFastifySchemaValidationErrors(error) || clientError) return reply.code(400).send({ error: "bad_request" });
    throw error;
  });
}
