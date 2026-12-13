import type { FastifyInstance } from "fastify";
import type { ZodTypeProvider } from "fastify-type-provider-zod";
import { z } from "zod";
import { Unauthorized } from "../auth/plugin.js";
import { todayFor } from "../../rules/day.js";
import type { UserStore } from "../me/users.js";
import type { BubbleStore } from "../today/bubbles.js";
import { BadRequest, NotFound } from "../promises/routes.js";
import { BubbleShape, present } from "../promises/shape.js";

const BubbleId = z.object({ id: z.string() });
// The app's id for this answer: a resend with it changes nothing.
const Answer = z.object({ actionId: z.uuid() });
const Answered = z.object({ bubble: BubbleShape, changeId: z.string() });
const NotSkippable = z.object({ error: z.enum(["not_skippable", "not_open"]) });
const NotRhythm = z.object({ error: z.enum(["due_today", "not_rhythm", "not_open"]) });

// Answering a nudge from Nudge with no (specs/006-nudges, "The API"). Needs your account; anyone else's bubble is 404.
export function nudgeAnswerRoutes(bubbles: BubbleStore, users: UserStore, clock: () => Date) {
  return (app: FastifyInstance): void => {
    const routes = app.withTypeProvider<ZodTypeProvider>();

    routes.post(
      "/v1/bubbles/:id/skip",
      {
        schema: {
          operationId: "skipNudge",
          summary: "Skip a nudge: no, for good, at no cost",
          description:
            "A just-in-time or birthday nudge answered no: it leaves Today and never comes back; nothing earned or " +
            "lost. changeId is for Undo; a resend with the same actionId changes nothing. 409 not_skippable for a " +
            "rhythm nudge (its no is Not today) or a promise (Call it off); 409 not_open when it's already answered.",
          security: [{ bearerAuth: [] }],
          params: BubbleId,
          body: Answer,
          response: { 200: Answered, 400: BadRequest, 401: Unauthorized, 404: NotFound, 409: NotSkippable },
        },
      },
      async (request, reply) => {
        const account = await users.find(request.userId);
        if (account === null) return reply.code(404).send({ error: "not_found" });
        const moment = clock();
        const now = todayFor(account, moment);
        const result = await bubbles.skip(request.userId, now.date, moment, request.params.id, request.body.actionId);
        if (result.status === "not_found") return reply.code(404).send({ error: "not_found" });
        if (result.status === "bad_request") return reply.code(400).send({ error: "bad_request" });
        if (result.status !== "answered") return reply.code(409).send({ error: result.status });
        return { bubble: present(result.bubble, now), changeId: result.changeId };
      },
    );

    routes.post(
      "/v1/bubbles/:id/not-today",
      {
        schema: {
          operationId: "notTodayNudge",
          summary: "Not today: a rhythm nudge goes to tomorrow",
          description:
            "A rhythm nudge leaves today's board and is on tomorrow's; its due day doesn't move. 409 due_today on " +
            "its due day (it can't wait any longer); overdue, it can go again every day. 409 not_rhythm for any other " +
            "bubble; 409 not_open when it's answered or already on a later day. changeId is for Undo; a resend with " +
            "the same actionId changes nothing.",
          security: [{ bearerAuth: [] }],
          params: BubbleId,
          body: Answer,
          response: { 200: Answered, 400: BadRequest, 401: Unauthorized, 404: NotFound, 409: NotRhythm },
        },
      },
      async (request, reply) => {
        const account = await users.find(request.userId);
        if (account === null) return reply.code(404).send({ error: "not_found" });
        const moment = clock();
        const now = todayFor(account, moment);
        const result = await bubbles.notToday(request.userId, now.date, moment, request.params.id, request.body.actionId);
        if (result.status === "not_found") return reply.code(404).send({ error: "not_found" });
        if (result.status === "bad_request") return reply.code(400).send({ error: "bad_request" });
        if (result.status !== "answered") return reply.code(409).send({ error: result.status });
        return { bubble: present(result.bubble, now), changeId: result.changeId };
      },
    );
  };
}
