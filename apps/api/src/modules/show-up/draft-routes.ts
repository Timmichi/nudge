import type { FastifyInstance } from "fastify";
import type { ZodTypeProvider } from "fastify-type-provider-zod";
import { z } from "zod";
import { Unauthorized } from "../auth/plugin.js";
import type { UserStore } from "../me/users.js";
import { todayFor } from "../../rules/day.js";
import { NotFound } from "../promises/routes.js";
import type { DraftStore } from "./draft.js";

const BubbleId = z.object({ id: z.string() });
const Draft = z
  .object({
    // The app's id for this request: a resend with it answers its own words while they're the bubble's draft.
    actionId: z.uuid(),
    // The friend it's for: one of the bubble's.
    friendId: z.uuid(),
    // A change (Change it): warmer, shorter, casual, or your own words. Sent to Nudge's AI as data, never logged.
    change: z.string().trim().min(1).max(140).optional(),
    // With a change: the words in the bubble now, your edits included. Sent as data, never logged.
    current: z.string().trim().min(1).max(500).optional(),
  })
  .refine((d) => (d.change === undefined) === (d.current === undefined));
const Undo = z.object({
  // The change's own actionId.
  actionId: z.uuid(),
});
const Drafted = z.object({ text: z.string(), draftsLeft: z.int() });
const Saved = z.object({
  // The saved draft and whom it's for; both null when there is none.
  text: z.string().nullable(),
  friendId: z.uuid().nullable(),
  draftsLeft: z.int(),
  // The actionId Undo can give back now: the saved draft is a change not given back yet. Else null.
  undo: z.uuid().nullable(),
});
const NotOpen = z.object({ error: z.literal("not_open") });
// An actionId already used for another bubble, a bubble that takes no text, a friend who isn't on it, or a body that
// doesn't fit.
const BadRequest = z.object({ error: z.literal("bad_request") });
const CantUndo = z.object({ error: z.enum(["not_open", "nothing_to_undo"]) });
const CantDraft = z.object({
  error: z.enum(["no_consent", "not_open", "no_drafts_left", "draft_replaced", "daily_limit", "nudge_unavailable"]),
});

// Show up now's Text draft (specs/007-hold-drop, "The API"). Needs your account; anyone else's bubble is 404.
// `on`: Nudge's off switches allow drafts (specs/010-nudge-agent, "Off switches").
export function draftRoutes(drafts: DraftStore, users: UserStore, clock: () => Date, on: boolean) {
  return (app: FastifyInstance): void => {
    app.withTypeProvider<ZodTypeProvider>().post(
      "/v1/bubbles/:id/draft",
      {
        schema: {
          operationId: "draftText",
          summary: "A text message from Nudge to a bubble's friend",
          description:
            "Nudge's AI writes a short message to the friend picked, for you to edit and send from Messages; the " +
            "latest is kept on the bubble. With change (warmer, shorter, casual, or your words, up to 140 " +
            "characters) and current (the words in the bubble now, up to 500), it rewrites current as asked; phone " +
            "numbers and emails in current are kept. 4 drafts per bubble (the first and 3 changes), counted in " +
            "draftsLeft. Waits at most 15 seconds. Text bubbles, and a due friend's nudge of any " +
            "kind. 409 not_open once it's done or deleted, " +
            "no_drafts_left, daily_limit at your 40 calls today (back at 3 AM), nudge_unavailable when Nudge can't " +
            "write one now (a first draft: show an empty bubble to type in; a change: keep the words). A resend " +
            "with the same actionId answers its own words with no new call, even at the limit, while they're the " +
            "bubble's draft; draft_replaced after a newer draft, its Undo, or when the draft was cleared. 409 " +
            "no_consent before Allow on Nudge's consent sheet, with no call: the app shows the sheet. " +
            "nudge_unavailable too, with no call, while Nudge is switched off or paused for you.",
          security: [{ bearerAuth: [] }],
          params: BubbleId,
          body: Draft,
          response: { 200: Drafted, 400: BadRequest, 401: Unauthorized, 404: NotFound, 409: CantDraft },
        },
      },
      async (request, reply) => {
        const account = await users.find(request.userId);
        if (account === null) return reply.code(404).send({ error: "not_found" });
        // Allow covers drafts, as it covers the chat (specs/010-nudge-agent, "What Allow covers").
        if (!account.agentConsent) return reply.code(409).send({ error: "no_consent" });
        // Nudge switched off, or paused for you until 3 AM (decision 9), as the chat's gate does: no call, and the app
        // shows your details with no draft (spec 010, "Fallbacks").
        const paused = account.agentPausedUntil !== null && account.agentPausedUntil > clock();
        if (!on || paused) return reply.code(409).send({ error: "nudge_unavailable" });
        // The caps count real days, never Next day's pretend ones.
        const user = { id: account.id, timeZone: account.timeZone };
        const { actionId, friendId, change, current } = request.body;
        const asked = change === undefined || current === undefined ? undefined : { asked: change, current };
        const moment = clock();
        const result = await drafts.draft(user, moment, todayFor(account, moment).date, request.params.id, { actionId, friendId, change: asked });
        if (result.status === "drafted") return { text: result.text, draftsLeft: result.draftsLeft };
        if (result.status === "not_found") return reply.code(404).send({ error: "not_found" });
        if (result.status === "bad_request") return reply.code(400).send({ error: "bad_request" });
        return reply.code(409).send({ error: result.status });
      },
    );

    app.withTypeProvider<ZodTypeProvider>().get(
      "/v1/bubbles/:id/draft",
      {
        schema: {
          operationId: "savedDraft",
          summary: "A Text bubble's saved draft, read back when Show up now opens",
          description:
            "The saved draft and whom it's for (both null when there is none), the drafts left, and undo: the " +
            "actionId Undo can give back now (the saved draft is a change not given back yet), else null. No AI call, " +
            "nothing used. 409 not_open once it's done or deleted.",
          security: [{ bearerAuth: [] }],
          params: BubbleId,
          response: { 200: Saved, 401: Unauthorized, 404: NotFound, 409: NotOpen },
        },
      },
      async (request, reply) => {
        const result = await drafts.readDraft(request.userId, request.params.id);
        if (result.status === "saved") {
          const { text, friendId, draftsLeft, undo } = result;
          return { text, friendId, draftsLeft, undo };
        }
        if (result.status === "not_found") return reply.code(404).send({ error: "not_found" });
        return reply.code(409).send({ error: "not_open" });
      },
    );

    app.withTypeProvider<ZodTypeProvider>().post(
      "/v1/bubbles/:id/draft/undo",
      {
        schema: {
          operationId: "undoDraftChange",
          summary: "The words from before a Text draft's last change, and that change given back",
          description:
            "Undo of the change with this actionId, while it's the bubble's draft: answers the words from before it " +
            "and gives the change back in draftsLeft. No AI call. A resend answers the same words. 409 not_open once " +
            "it's done or deleted; nothing_to_undo for a first draft, after a newer draft, or for a change that " +
            "wasn't saved.",
          security: [{ bearerAuth: [] }],
          params: BubbleId,
          body: Undo,
          response: { 200: Drafted, 400: BadRequest, 401: Unauthorized, 404: NotFound, 409: CantUndo },
        },
      },
      async (request, reply) => {
        const result = await drafts.undoDraft(request.userId, request.params.id, request.body.actionId);
        if (result.status === "drafted") return { text: result.text, draftsLeft: result.draftsLeft };
        if (result.status === "not_found") return reply.code(404).send({ error: "not_found" });
        return reply.code(409).send({ error: result.status });
      },
    );
  };
}
