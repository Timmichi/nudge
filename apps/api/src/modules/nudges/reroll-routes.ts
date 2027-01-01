import type { FastifyInstance } from "fastify";
import type { ZodTypeProvider } from "fastify-type-provider-zod";
import { z } from "zod";
import { todayFor } from "../../rules/day.js";
import { countsAsKinds } from "../../rules/stars.js";
import { rerollHows } from "../ai/reroll.js";
import { Unauthorized } from "../auth/plugin.js";
import type { UserStore } from "../me/users.js";
import { NotFound } from "../promises/routes.js";
import { BubbleShape, present } from "../promises/shape.js";
import type { BubbleStore } from "../today/bubbles.js";

const BubbleId = z.object({ id: z.string() });
const Reroll = z
  .object({
    // The app's id for this reroll: a resend with it answers the same (7a).
    actionId: z.uuid(),
    how: z.enum(rerollHows),
    // make_it only: the kind to make it.
    kind: z.enum(countsAsKinds).optional(),
    // tell only: what you want, in your words. Sent to Nudge's AI as data, never logged.
    words: z.string().trim().min(1).max(300).optional(),
  })
  .refine((r) => (r.how === "make_it") === (r.kind !== undefined) && (r.how === "tell") === (r.words !== undefined));
const Rerolled = z.object({ bubble: BubbleShape, rerollsLeft: z.int() });
// An actionId already used for something else, or a body that doesn't fit.
const BadRequest = z.object({ error: z.literal("bad_request") });
const CantReroll = z.object({ error: z.enum(["no_consent", "not_rhythm", "not_open", "no_rerolls_left", "daily_limit"]) });
const Unavailable = z.object({ error: z.literal("nudge_unavailable") });

// Reroll (specs/006-nudges, "The API"). Needs your account; anyone else's bubble is 404.
export function rerollRoutes(bubbles: BubbleStore, users: UserStore, clock: () => Date) {
  return (app: FastifyInstance): void => {
    app.withTypeProvider<ZodTypeProvider>().post(
      "/v1/bubbles/:id/reroll",
      {
        schema: {
          operationId: "rerollNudge",
          summary: "Reroll a rhythm nudge: different words from Nudge",
          description:
            "New text and counts as, written by Nudge, with the details cleared, and one roll fewer (3 per nudge); the day stays. " +
            "how: like_this, what_nudge_knows, surprise, challenge, make_it (with kind) or tell (with words, up to " +
            "300 characters). Waits at most 15 seconds. 409 not_rhythm for any other bubble, not_open once it's " +
            "answered, no_rerolls_left, daily_limit at your 40 calls today (back at 3 AM), no_consent before Allow on " +
            "Nudge's consent sheet, with no call and the roll not used. 503 nudge_unavailable " +
            "when Nudge can't write one now: the roll isn't used. A resend with the same actionId answers the same.",
          security: [{ bearerAuth: [] }],
          params: BubbleId,
          body: Reroll,
          response: { 200: Rerolled, 400: BadRequest, 401: Unauthorized, 404: NotFound, 409: CantReroll, 503: Unavailable },
        },
      },
      async (request, reply) => {
        const account = await users.find(request.userId);
        if (account === null) return reply.code(404).send({ error: "not_found" });
        // Allow covers rerolls, as it covers the chat and Text drafts (specs/010-nudge-agent, "What Allow covers").
        if (!account.agentConsent) return reply.code(409).send({ error: "no_consent" });
        const moment = clock();
        // The caps count real days, never Next day's pretend ones.
        const user = { id: account.id, timeZone: account.timeZone };
        const today = todayFor(account, moment);
        const result = await bubbles.reroll(user, moment, today.date, request.params.id, request.body);
        if (result.status === "rerolled") {
          return { bubble: present(result.bubble, today), rerollsLeft: result.rerollsLeft };
        }
        if (result.status === "not_found") return reply.code(404).send({ error: "not_found" });
        if (result.status === "bad_request") return reply.code(400).send({ error: "bad_request" });
        if (result.status === "nudge_unavailable") return reply.code(503).send({ error: "nudge_unavailable" });
        return reply.code(409).send({ error: result.status });
      },
    );
  };
}
