import type { FastifyInstance } from "fastify";
import type { ZodTypeProvider } from "fastify-type-provider-zod";
import { z } from "zod";
import { Unauthorized } from "../auth/plugin.js";
import { todayFor } from "../../rules/day.js";
import type { UserStore } from "../me/users.js";
import type { BubbleStore } from "../today/bubbles.js";

// Staging only (specs/004-today, question G): fills your Today with sample bubbles, so Today can be seen on TestFlight
// before F4 and F5 make real ones. Registered only on staging, like POST /debug/error.

const Added = z.object({ added: z.int() });
const Problem = z.object({ error: z.enum(["not_found", "add_a_friend_first"]) });

export function sampleRoutes(bubbles: BubbleStore, users: UserStore, clock: () => Date) {
  return (app: FastifyInstance): void => {
    app.withTypeProvider<ZodTypeProvider>().post(
      "/v1/debug/sample-today",
      {
        schema: {
          operationId: "addSampleBubbles",
          summary: "Staging only: replace your sample bubbles with fresh ones, and set your first friends' rhythms",
          description:
            "Seven bubbles: a promise to yourself, then for your first three friends today's promise, a birthday, " +
            "rhythm nudges, a just-in-time nudge and a promise in two days (six with two friends). Each rhythm nudge " +
            "is linked to its friend, and those friends are changed to match: rhythms of 7, 14 and 30 days due today, " +
            "in 3 days and in 6, no rhythm change waiting, no break, added 400 days ago; their own open rhythm nudge " +
            "is replaced. 404 on production, where the route doesn't exist.",
          security: [{ bearerAuth: [] }],
          response: { 201: Added, 401: Unauthorized, 404: Problem, 409: Problem },
        },
      },
      async (request, reply) => {
        const account = await users.find(request.userId);
        if (account === null) return reply.code(404).send({ error: "not_found" });
        const added = await bubbles.replaceSamples(request.userId, todayFor(account, clock()).date);
        if (added === null) return reply.code(409).send({ error: "add_a_friend_first" });
        return reply.code(201).send({ added });
      },
    );
  };
}
