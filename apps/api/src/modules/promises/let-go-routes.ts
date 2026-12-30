import type { FastifyInstance } from "fastify";
import type { ZodTypeProvider } from "fastify-type-provider-zod";
import { z } from "zod";
import { todayFor } from "../../rules/day.js";
import { tapDay } from "../../rules/late.js";
import { Unauthorized } from "../auth/plugin.js";
import type { UserStore } from "../me/users.js";
import type { LetGoStore } from "./let-go.js";
import { BadRequest, madeAt, NotFound } from "./routes.js";
import { BubbleShape, present } from "./shape.js";

// Let it go (specs/008-stars-streak): the end of a promise you missed and won't keep.
export function letGoRoutes(promises: LetGoStore, users: UserStore, clock: () => Date) {
  return (app: FastifyInstance): void => {
    app.withTypeProvider<ZodTypeProvider>().post(
      "/v1/bubbles/:id/let-go",
      {
        schema: {
          operationId: "letGoPromise",
          summary: "Let it go: end a promise whose day has passed, as a miss",
          description:
            "Your unanswered parts of it end as missed, and your streak goes out today (specs/008-stars-streak). " +
            "changeId is for Undo; a resend with the same actionId changes nothing. 409 not_missed before its day has " +
            "passed (Call it off is for that), not_open when it's kept, cancelled or let go already, or isn't a promise. " +
            "madeAt: when it was tapped, for one sent later: it counts for that day. 409 too_old when that was more than 6 days ago.",
          security: [{ bearerAuth: [] }],
          params: z.object({ id: z.string() }),
          body: z.object({ actionId: z.uuid(), madeAt }),
          response: {
            200: z.object({ bubble: BubbleShape, changeId: z.string() }),
            400: BadRequest,
            401: Unauthorized,
            404: NotFound,
            409: z.object({ error: z.enum(["not_missed", "not_open", "too_old"]) }),
          },
        },
      },
      async (request, reply) => {
        const account = await users.find(request.userId);
        if (account === null) return reply.code(404).send({ error: "not_found" });
        const moment = clock();
        const today = todayFor(account, moment);
        const tapped = tapDay(account, request.body.madeAt, moment);
        const result = await promises.letGo(request.userId, tapped, moment, request.params.id, request.body.actionId);
        if (result.status === "not_found") return reply.code(404).send({ error: "not_found" });
        if (result.status === "bad_request") return reply.code(400).send({ error: "bad_request" });
        if (result.status !== "let_go") return reply.code(409).send({ error: result.status });
        return { bubble: present(result.bubble, today), changeId: result.changeId };
      },
    );
  };
}
