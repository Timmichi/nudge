import type { FastifyInstance } from "fastify";
import type { ZodTypeProvider } from "fastify-type-provider-zod";
import { z } from "zod";
import { Unauthorized } from "../auth/plugin.js";
import { todayIn } from "../friends/standing.js";
import type { UserStore } from "../me/users.js";
import type { BubbleStore } from "../today/bubbles.js";
import { NotFound } from "./routes.js";
import { BubbleShape, present } from "./shape.js";

const BubbleId = z.object({ id: z.string() });
// What keeping it earned (the kind's stars and the Kept your word bonus, for every friend on it), your total now,
// and the change, for Undo.
const KeptShape = z.object({
  bubble: BubbleShape,
  stars: z.object({ kind: z.int(), keptYourWord: z.int() }),
  starTotal: z.int(),
  changeId: z.string().optional(),
});
const Conflict = z.object({ error: z.enum(["not_open", "in_check_in"]) });

// Answering a bubble (specs/005-promises, "The rules", state table). Needs your account; anyone else's bubble is 404.
// Every call is safe to repeat: a resend answers what the first one did.
export function answerRoutes(bubbles: BubbleStore, users: UserStore, clock: () => Date) {
  return (app: FastifyInstance): void => {
    const routes = app.withTypeProvider<ZodTypeProvider>();

    routes.post(
      "/v1/bubbles/:id/done",
      {
        schema: {
          operationId: "keepBubble",
          summary: "Keep it: done today, on its day or early",
          description:
            "Every open answer on it becomes done today and each of those friends is caught up today. With none open " +
            "but a friend who cancelled, it's \"I went anyway\": stars as if for them, no catch-up. Stars once: " +
            "already done answers the same, nothing new. stars is what this bubble earned; starTotal is your total. " +
            "409 not_open when called off or broken; 409 in_check_in for a promise from an earlier day (F7).",
          security: [{ bearerAuth: [] }],
          params: BubbleId,
          response: { 200: KeptShape, 401: Unauthorized, 404: NotFound, 409: Conflict },
        },
      },
      async (request, reply) => {
        const account = await users.find(request.userId);
        if (account === null) return reply.code(404).send({ error: "not_found" });
        const moment = clock();
        const now = todayIn(account.timeZone, moment);
        const result = await bubbles.done(request.userId, now.date, moment, request.params.id);
        if (result.status === "not_found") return reply.code(404).send({ error: "not_found" });
        if (result.status !== "done") return reply.code(409).send({ error: result.status });
        const { stars, starTotal, changeId } = result;
        return { bubble: present(result.bubble, now), stars, starTotal, ...(changeId === null ? {} : { changeId }) };
      },
    );
  };
}
