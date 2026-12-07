import type { FastifyInstance } from "fastify";
import type { ZodTypeProvider } from "fastify-type-provider-zod";
import { z } from "zod";
import { Unauthorized } from "../auth/plugin.js";
import { todayIn } from "../friends/standing.js";
import type { UserStore } from "../me/users.js";
import type { BubbleStore } from "../today/bubbles.js";
import { BadRequest, FriendIds, hasDuplicates, NotFound } from "./routes.js";
import { BubbleShape, present } from "./shape.js";

const BubbleId = z.object({ id: z.string() });
// What keeping it earned (the kind's stars and the Kept your word bonus, for every friend on it), your total now,
// and the change, for Undo.
const KeptShape = z.object({
  bubble: BubbleShape,
  stars: z.object({ kind: z.int(), keptYourWord: z.int() }),
  starTotal: z.int(),
  changeId: z.string(),
});
const Conflict = z.object({ error: z.enum(["not_open", "in_check_in"]) });
// The app's id for this action (a resend with it changes nothing), and optionally only these friends' parts.
const Answer = z.object({ actionId: z.uuid(), friendIds: FriendIds.optional() });
const UndoIt = z.object({ changeId: z.string() });
const TooLate = z.object({ error: z.literal("too_late") });

// Answering a bubble (specs/005-promises, "The rules", state table). Needs your account; anyone else's bubble is 404.
// Every call is safe to repeat: a resend (the same actionId) answers what the first one did.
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
            "Your open answers on it (or only friendIds') become done today, each earning its stars, and each of " +
            "those friends is caught up today. A friend in friendIds who cancelled is \"I went anyway\": stars as if " +
            "for them, no catch-up. A resend with the same actionId changes nothing and answers the same. stars is " +
            "what this keep earned; starTotal is your total. 409 not_open when there's nothing open to keep; 409 " +
            "in_check_in for a promise from an earlier day (F7).",
          security: [{ bearerAuth: [] }],
          params: BubbleId,
          body: Answer,
          response: { 200: KeptShape, 400: BadRequest, 401: Unauthorized, 404: NotFound, 409: Conflict },
        },
      },
      async (request, reply) => {
        const account = await users.find(request.userId);
        if (account === null) return reply.code(404).send({ error: "not_found" });
        const moment = clock();
        const now = todayIn(account.timeZone, moment);
        const { actionId, friendIds } = request.body;
        if (friendIds !== undefined && hasDuplicates(friendIds)) return reply.code(400).send({ error: "bad_request" });
        const result = await bubbles.done(request.userId, now.date, moment, request.params.id, actionId, friendIds);
        if (result.status === "not_found") return reply.code(404).send({ error: "not_found" });
        if (result.status === "bad_request") return reply.code(400).send({ error: "bad_request" });
        if (result.status !== "done") return reply.code(409).send({ error: result.status });
        const { stars, starTotal, changeId } = result;
        return { bubble: present(result.bubble, now), stars, starTotal, changeId };
      },
    );

    routes.post(
      "/v1/bubbles/:id/undo",
      {
        schema: {
          operationId: "undoChange",
          summary: "Undo a move, call-off or done, from the toast",
          description:
            "Puts it back as it was: a move's day (and with it the Kept your word bonus), a call-off's or done's " +
            "answers and catch-ups. Works for about 10 s and only " +
            "on the bubble's latest change (409 too_late). Already undone: answered as it is.",
          security: [{ bearerAuth: [] }],
          params: BubbleId,
          body: UndoIt,
          response: { 200: BubbleShape, 401: Unauthorized, 404: NotFound, 409: TooLate },
        },
      },
      async (request, reply) => {
        const account = await users.find(request.userId);
        if (account === null) return reply.code(404).send({ error: "not_found" });
        const moment = clock();
        const result = await bubbles.undo(request.userId, moment, request.params.id, request.body.changeId);
        if (result.status === "not_found") return reply.code(404).send({ error: "not_found" });
        if (result.status === "too_late") return reply.code(409).send({ error: "too_late" });
        return present(result.bubble, todayIn(account.timeZone, moment));
      },
    );
  };
}
