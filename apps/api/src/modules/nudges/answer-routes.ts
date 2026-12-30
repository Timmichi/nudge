import type { FastifyInstance, FastifyReply, FastifyRequest } from "fastify";
import type { ZodTypeProvider } from "fastify-type-provider-zod";
import { z } from "zod";
import { Unauthorized } from "../auth/plugin.js";
import { todayFor } from "../../rules/day.js";
import { tapDay } from "../../rules/late.js";
import type { CheckInStore } from "../checkin/store.js";
import type { UserStore } from "../me/users.js";
import type { BubbleStore } from "../today/bubbles.js";
import type { YourBubble } from "../promises/read.js";
import { ClearedStreak, streakAfter } from "../promises/answer-routes.js";
import { madeAt, NotFound } from "../promises/routes.js";
import { BubbleShape, present } from "../promises/shape.js";

const BubbleId = z.object({ id: z.string() });
// An actionId already used for something else.
const BadRequest = z.object({ error: z.literal("bad_request") });
// The app's id for this answer: a resend with it changes nothing.
// madeAt: when you tapped it, for one sent later (it counts for that day).
const Answer = z.object({ actionId: z.uuid(), madeAt });
const Answered = z.object({ bubble: BubbleShape, changeId: z.string(), ...ClearedStreak });
const NotSkippable = z.object({ error: z.enum(["not_skippable", "not_open", "too_old"]) });
const NotRhythm = z.object({ error: z.enum(["due_today", "not_rhythm", "not_open", "too_old"]) });

// Answering a nudge from Nudge with no (specs/006-nudges, "The API"). Needs your account; anyone else's bubble is 404.
export function nudgeAnswerRoutes(bubbles: BubbleStore, users: UserStore, clock: () => Date, checkIns: CheckInStore) {
  // Answers with the store's answer for your today and this moment, or the error it gave.
  type StoreAnswer = { status: "answered"; bubble: YourBubble; changeId: string } | { status: string };
  const answer =
    (store: (userId: string, today: string | null, moment: Date, id: string, actionId: string) => Promise<StoreAnswer>) =>
    async (request: FastifyRequest<{ Params: { id: string }; Body: { actionId: string; madeAt?: string | undefined } }>, reply: FastifyReply) => {
      const account = await users.find(request.userId);
      if (account === null) return reply.code(404).send({ error: "not_found" });
      const moment = clock();
      const now = todayFor(account, moment);
      const tapped = tapDay(account, request.body.madeAt, moment);
      const result = await store(request.userId, tapped, moment, request.params.id, request.body.actionId);
      if (!("bubble" in result)) {
        const code = result.status === "not_found" ? 404 : result.status === "bad_request" ? 400 : 409;
        return reply.code(code).send({ error: result.status });
      }
      return { bubble: present(result.bubble, now), changeId: result.changeId, streak: await streakAfter(checkIns, request, account, moment) };
    };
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
            "rhythm nudge (it stays until something is done for that friend) or a promise (Call it off); 409 not_open when it's already answered " +
            "or on no board today (a later day's, or a friend's you're taking a break from); 409 too_old when madeAt is more than 6 days ago.",
          security: [{ bearerAuth: [] }],
          params: BubbleId,
          body: Answer,
          response: { 200: Answered, 400: BadRequest, 401: Unauthorized, 404: NotFound, 409: NotSkippable },
        },
      },
      answer((...args) => bubbles.skip(...args)),
    );

    routes.post(
      "/v1/bubbles/:id/not-today",
      {
        schema: {
          operationId: "notTodayNudge",
          summary: "Going: Not today, which no nudge takes any more",
          description:
            "Kept for older apps. 409 due_today for a rhythm nudge, which comes on its due day and stays until " +
            "something is done for that friend; 409 not_open when it's answered; 409 not_rhythm for any other bubble.",
          security: [{ bearerAuth: [] }],
          params: BubbleId,
          body: Answer,
          response: { 200: Answered, 400: BadRequest, 401: Unauthorized, 404: NotFound, 409: NotRhythm },
        },
      },
      answer((userId, _today, _moment, id) => bubbles.notToday(userId, id)),
    );
  };
}
