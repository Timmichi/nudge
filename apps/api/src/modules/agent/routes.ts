import rateLimit from "@fastify/rate-limit";
import type { FastifyInstance } from "fastify";
import type { ZodTypeProvider } from "fastify-type-provider-zod";
import { z } from "zod";
import { countsAsKinds } from "../../rules/stars.js";
import { Unauthorized } from "../auth/plugin.js";
import { NotFound } from "../promises/routes.js";
import { repeatOf, RepeatShape, sentRepeat } from "../regulars/shape.js";
import type { Card } from "../ai/tell-cards.js";
import type { UserStore } from "../me/users.js";
import { EDITABLE, type Agent, type AgentAnswer, type AgentTraces } from "./agent.js";
import { LOOKED_MAX } from "./looked.js";

// The most characters in a message (decision 9), as a person counts them: about 2 minutes of talking.
export const MESSAGE_MAX = 2000;
// Messages a minute per account on /v1/agent/* (decision 9).
export const MESSAGES_A_MINUTE = 5;
// The open chat's last turns the model reads (talk first, 2026-12-20; was 10). Nothing older is summarised.
export const TURNS_MAX = 20;

const Text = z.string().refine((s) => !s.includes("\u0000"));
const Message = z.object({
  actionId: z.uuid(),
  text: Text.trim().refine((s) => s.length > 0 && Array.from(s).length <= MESSAGE_MAX),
  spoken: z.boolean(),
  pinnedId: z.uuid().optional(),
  friendIds: z
    .array(z.uuid())
    .max(20)
    .optional()
    .describe("The friends you picked with @ in this message, in order. 400 when one isn't yours"),
  turns: z.array(z.object({ from: z.enum(["you", "nudge"]), text: Text.max(MESSAGE_MAX) })).max(TURNS_MAX),
  cards: z
    .array(
      z.object({
        ref: z.string().min(1).max(40),
        kind: z.enum(["promise", "reminder"]),
        // Counted as people count characters, as Nudge's answers are (an emoji is one).
        what: Text.refine((s) => Array.from(s).length <= 200),
        details: Text.refine((s) => Array.from(s).length <= 500).optional(),
        day: z.string().max(10).optional(),
        time: z.string().max(5).optional(),
        happensOn: z.string().max(10).optional(),
        repeat: RepeatShape.optional(),
        countsAs: z.enum(countsAsKinds).optional(),
        friendIds: z.array(z.uuid()).max(20),
        unknownNames: z.array(Text.max(100)).max(20).optional(),
        // As many as an answered card may have (tell-cards.ts PINGS_MAX).
        pings: z.array(z.object({ day: z.string().max(10), time: z.string().max(5) })).max(20),
        guessed: z.object({ day: Text.max(40).optional(), time: Text.max(40).optional() }).optional(),
      }),
    )
    // 10: a chat's 3 ideas don't push out the card being changed (from /code-review).
    .max(10)
    .optional()
    .describe("The chat's open cards, not yet saved, each with the app's ref for it, so a change can name the card it replaces"),
});

const Ping = z.object({ day: z.string(), time: z.string() });
// One card, as the app's card for it: fields left out when they don't apply to its kind or are empty.
const CardShape = z.object({
  kind: z.enum(["promise", "reminder", "note"]),
  ref: z.string().optional().describe("The open card (a ref the app sent in cards) this one replaces"),
  what: z.string().optional(),
  details: z.string().optional(),
  line: z.string().optional(),
  day: z.string().optional(),
  time: z.string().optional(),
  happensOn: z.string().optional(),
  repeat: RepeatShape.optional().describe("How a promise or reminder repeats, from its day or happensOn on. Save it with POST /v1/regulars"),
  countsAs: z.enum(countsAsKinds).optional(),
  friendIds: z.array(z.string()).describe("A promise's friends, or a reminder's or note's one friend"),
  unknownNames: z.array(z.string()).describe('Names that aren\'t exactly one of your friends: "Who is Lily?"'),
  pings: z.array(Ping).optional(),
  needed: z.array(z.string()).optional().describe('What to ask for before saving. "repeats": it repeats, but how is still to pick'),
  guessed: z
    .object({ day: z.string().optional(), time: z.string().optional() })
    .optional()
    .describe('A promise\'s day or time that is Nudge\'s guess, with your words for it ("this weekend", "after 7"): shown with a "?"'),
});
const AnswerShape = z
  .object({
    outcome: z
      .enum(["answered", "off_topic", "cannot_help", "unclear", "crisis", "paused", "daily_limit", "no_consent"])
      .describe(
        "answered: line and answer. Otherwise the app shows Nudge's fixed words: off_topic, cannot_help, unclear " +
          "(words it can't read, \"J\"), the crisis " +
          "screen, paused until 3 AM, daily_limit (saved as a note for now), or no_consent (the consent sheet).",
      ),
    line: z.string().optional(),
    looked: z
      .array(
        z.object({
          text: z.string(),
          details: z.array(z.string()).describe('What code found, shown when the line is opened ("Sat, Dec 26: nothing else planned")'),
          friendId: z.string().nullable().describe("The friend whose notes went, whose page the line opens; null for a day"),
        }),
      )
      .max(LOOKED_MAX)
      .optional()
      .describe(
        'answered: what Nudge looked at, written by the server, never the model ("Looked at your notes about Noah", ' +
          '"Checked your Saturday"), shown above the reply; empty for none.',
      ),
    answer: z
      .object({
        kind: z.enum(["cards", "ideas", "feedback", "talk"]),
        cards: z
          .array(CardShape)
          .optional()
          .describe("cards: the cards asked for. talk: what Nudge offers to save under its words (0 to 5), each with Not now"),
        offerNote: z.boolean().optional(),
        ideas: z
          .array(
            z.object({
              text: z.string(),
              details: z.string(),
              countsAs: z.enum(countsAsKinds),
              friendIds: z
                .array(z.string())
                .optional()
                .describe("The friends it's for: named in its words, or the one the message names; none for just you"),
            }),
          )
          .optional(),
        words: z.string().optional(),
        notes: z
          .array(z.string())
          .optional()
          .describe("talk: the days the saved notes Nudge's words used were written (YYYY-MM-DD), each once, at most 2, shown under the words"),
        whoFor: z
          .array(z.string())
          .optional()
          .describe('Ideas with no friend named: Nudge asks "Who\'s it for?" with these friends, most due first (and Just me), and no ideas yet'),
      })
      .optional(),
  })
  .meta({ id: "AgentAnswer" });
const Unavailable = z.object({ error: z.literal("nudge_unavailable") });
// Speech can run past 2,000 characters (the box then says Too long), so tidying takes up to twice that.
const TIDY_MAX = 2 * MESSAGE_MAX;
const Tidy = z.object({ text: Text.trim().refine((s) => s.length > 0 && Array.from(s).length <= TIDY_MAX) });
const TidyShape = z.object({
  text: z.string(),
  tidied: z.boolean().describe('false: your words as they were, marked "not tidied"'),
});
const Consent = z.object({
  allow: z.boolean().describe("Allow (true) or Not now (false)"),
  // Spec 010, "Fixed words": builds from before the version was sent showed the words before talk first.
  version: z.int().min(1).optional().describe("Which consent sheet words the app showed; left out means 1"),
});
const Saved = z.object({
  actionId: z.uuid().describe("The message whose answer had the card"),
  // An answer has at most 5 cards (tell-cards.ts).
  card: z.number().int().min(0).max(4).describe("The card's place in that answer's cards, from 0"),
  kind: z.enum(["promise", "reminder", "note"]),
  edited: z.array(z.enum(EDITABLE)).max(EDITABLE.length).describe("The fields changed by hand since Nudge filled them; empty for none"),
});
// Saving every card of an answer, retries too, never meets the messages' limit.
const SAVES_A_MINUTE = 60;

// A card for the app: nulls left out (the Swift client reads a missing field as nil).
function cardShape(card: Card): z.infer<typeof CardShape> {
  const shown = Object.fromEntries(Object.entries(card).filter(([, value]) => value !== null)) as Record<string, unknown>;
  const { friendId, friendIds, ...rest } = shown;
  const ids = Array.isArray(friendIds) ? (friendIds as string[]) : typeof friendId === "string" ? [friendId] : [];
  const repeat = card.kind === "note" || card.repeat === undefined ? {} : { repeat: sentRepeat(card.repeat) };
  return { ...(rest as Omit<z.infer<typeof CardShape>, "friendIds">), ...repeat, friendIds: ids };
}

// The answer for the app; the route answers not_found (404), bad_request (400) and nudge_unavailable (503) itself.
function present(answer: AgentAnswer): z.infer<typeof AnswerShape> {
  if (answer.outcome === "not_found" || answer.outcome === "bad_request" || answer.outcome === "nudge_unavailable") throw new Error("Not a 200 answer.");
  if (answer.outcome !== "answered") return { outcome: answer.outcome };
  const told = answer.answer;
  const shown = told.kind === "cards" || told.kind === "talk" ? { ...told, cards: told.cards.map(cardShape) } : told;
  return { outcome: "answered", line: answer.line, looked: answer.looked, answer: shown };
}

// The chat's routes (specs/010-nudge-agent, plan.md "Proposed routes"), 5 a minute per account.
// `readSoon` asks for Notes' reading call: lines saved before Allow are read once it's given.
export function agentRoutes(agent: Agent, users: UserStore, clock: () => Date, readSoon: (userId: string) => void) {
  return async (app: FastifyInstance): Promise<void> => {
    await app.register(rateLimit, {
      max: MESSAGES_A_MINUTE,
      timeWindow: "1 minute",
      hook: "preHandler",
      keyGenerator: (request) => request.userId,
    });
    const routes = app.withTypeProvider<ZodTypeProvider>();
    routes.post(
      "/v1/agent/messages",
      {
        schema: {
          operationId: "tellNudge",
          summary: "Send a message to Nudge from the chat",
          description:
            "Nudge proposes cards, 3 ideas or feedback to send; nothing is saved until you tap. A resent actionId " +
            "answers what it answered, with no second call. Over 2,000 characters is 400; over 5 a minute is 429 " +
            "too_many; 503 nudge_unavailable when Nudge couldn't be reached (Try again).",
          security: [{ bearerAuth: [] }],
          body: Message,
          response: { 200: AnswerShape, 400: z.object({ error: z.literal("bad_request") }), 401: Unauthorized, 404: NotFound, 503: Unavailable },
        },
      },
      async (request, reply) => {
        const unread = request.body.cards?.some(({ repeat }) => repeat !== undefined && repeatOf(repeat) === null);
        if (unread === true) return reply.code(400).send({ error: "bad_request" });
        const cards = request.body.cards?.map((card) => ({ ...card, repeat: card.repeat && (repeatOf(card.repeat) ?? undefined) }));
        const answer = await agent.message(request.userId, clock(), { ...request.body, cards });
        if (answer.outcome === "not_found") return reply.code(404).send({ error: "not_found" });
        if (answer.outcome === "bad_request") return reply.code(400).send({ error: "bad_request" });
        if (answer.outcome === "nudge_unavailable") return reply.code(503).send({ error: "nudge_unavailable" });
        return present(answer);
      },
    );

    routes.post(
      "/v1/agent/tidy",
      {
        schema: {
          operationId: "tidyWords",
          summary: "Tidy what you said, after ✓ on the mic",
          description:
            "Your words with punctuation and without the ums; your phone numbers and emails never go to the AI and " +
            "come back as they were. Without Allow, while paused, over the limit or when Nudge can't be reached: " +
            "your words as they were, tidied false.",
          security: [{ bearerAuth: [] }],
          body: Tidy,
          response: { 200: TidyShape, 400: z.object({ error: z.literal("bad_request") }), 401: Unauthorized },
        },
      },
      async (request) => agent.tidy(request.userId, clock(), request.body.text),
    );

    routes.post(
      "/v1/agent/saved",
      {
        config: { rateLimit: { max: SAVES_A_MINUTE, timeWindow: "1 minute" } },
        schema: {
          operationId: "chatCardSaved",
          summary: "A chat card was saved",
          description:
            "After a card from Nudge's answer is saved, which of its fields you changed by hand first, so a field " +
            "changed often is where Nudge should ask. Field names only. Once per card; 404 when no answered message " +
            "of yours has that actionId, 400 when its answer had no such card. The app never waits for it.",
          security: [{ bearerAuth: [] }],
          body: Saved,
          response: { 204: z.null(), 400: z.object({ error: z.literal("bad_request") }), 401: Unauthorized, 404: NotFound },
        },
      },
      async (request, reply) => {
        const saved = await agent.saved(request.userId, request.body);
        if (saved === "not_found") return reply.code(404).send({ error: "not_found" });
        if (saved === "no_card") return reply.code(400).send({ error: "bad_request" });
        return reply.code(204).send(null);
      },
    );

    routes.post(
      "/v1/agent/consent",
      {
        schema: {
          operationId: "agentConsent",
          summary: "Allow or Not now on the consent sheet",
          description:
            "Allow lets the chat, tidying of speech, Text drafts, rerolls and the nightly nudge ideas call Nudge's AI; " +
            "until then the chat, drafts and rerolls answer no_consent, tidying gives your words as they were, and " +
            "rhythm nudges come from the hand-written list. " +
            "Allow covers the version of the words the app showed; while that's older than the current words, the " +
            "chat answers no_consent, so the app asks again. GET /v1/me shows it.",
          security: [{ bearerAuth: [] }],
          body: Consent,
          response: { 204: z.null(), 400: z.object({ error: z.literal("bad_request") }), 401: Unauthorized, 404: NotFound },
        },
      },
      async (request, reply) => {
        const { allow, version = 1 } = request.body;
        const saved = await users.saveConsent(request.userId, allow ? version : null, clock());
        if (!saved) return reply.code(404).send({ error: "not_found" });
        if (allow) readSoon(request.userId);
        return reply.code(204).send(null);
      },
    );
  };
}

// The Mac and staging only (the chat inspector, apps/api/evals/inspector): one of your messages' steps, by its
// actionId; 404 for one that isn't yours or wasn't kept (stopped before the AI, a resend, or the server restarted).
// The server registers it only with traces (tracesFor: APP_ENV local or staging), so production has no such route.
// Hidden from openapi.json: the app never calls it.
export function traceRoutes(traces: AgentTraces) {
  return (app: FastifyInstance): void => {
    const route = "/v1/debug/agent-trace/:actionId";
    app.get<{ Params: { actionId: string } }>(route, { schema: { hide: true } }, async (request, reply) => {
      const trace = traces.find(request.userId, request.params.actionId);
      return trace === null ? reply.code(404).send({ error: "not_found" }) : trace;
    });
  };
}
