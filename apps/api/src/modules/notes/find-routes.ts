import type { FastifyInstance } from "fastify";
import type { ZodTypeProvider } from "fastify-type-provider-zod";
import { z } from "zod";
import { todayFor } from "../../rules/day.js";
import { isPatternKey } from "../../rules/patterns.js";
import { Unauthorized } from "../auth/plugin.js";
import type { UserStore } from "../me/users.js";
import { NotFound } from "../promises/routes.js";
import type { LineFinder } from "./find.js";
import type { KnowsStore } from "./knows.js";
import { BadRequest, PageLine } from "./page-routes.js";

const Found = z.object({
  // Newest day first, each day's lines in page order; `day` is the page the line is on, for Open.
  lines: z.array(PageLine.extend({ day: z.string() })),
  // Older lines left: ask again with `before` set to the last line's day.
  more: z.boolean(),
});
const Before = z.iso.date().optional();
const FriendPage = Found.extend({
  // What Nudge knows about them, on the first page only (empty when `before` is sent).
  knows: z.object({
    // Every one, newest first. `text` is Nudge's short wording or your line's own words; `day` is the line's page.
    facts: z.array(z.object({ lineId: z.string(), day: z.string(), text: z.string() })),
    // Counted by code from the last 90 days: "You mostly text Priya", "Usually Saturdays".
    patterns: z.array(z.object({ key: z.string(), text: z.string() })),
    // The 5 newest facts a newer line replaced, shown struck through: `until` is the newer line's day.
    replaced: z.array(z.object({ lineId: z.string(), text: z.string(), until: z.string(), byLineId: z.string() })),
  }),
});

// How you talk joins as its own list (specs/015-notes, "How you talk").
const Known = z.object({
  // Facts about you, newest day first. `text` is Nudge's short wording or your line's own words; `day` is the line's page.
  you: z.array(z.object({ lineId: z.string(), text: z.string(), from: z.enum(["notes"]), day: z.string() })),
  // Friends Nudge knows something about, the most first: how many facts and patterns, and the newest one's words.
  friends: z.array(z.object({ friendId: z.string(), count: z.int(), newest: z.string() })),
});

// Finding lines across your pages (specs/015-notes, spec items 4 and 5). Needs your account.
export function findRoutes(notes: LineFinder & KnowsStore, users: UserStore, clock: () => Date) {
  return (app: FastifyInstance): void => {
    app.withTypeProvider<ZodTypeProvider>().get(
      "/v1/notes/search",
      {
        schema: {
          operationId: "searchNotes",
          summary: "Search all notes: lines with every word typed",
          description:
            "Every line, tagged or not, holding each word of `q` in any case; only lines tagged to `friendId` when " +
            "given (Search Noah's notes). 50 lines a page in whole days, before `before` when given. Pages in " +
            "Recently deleted are left out.",
          security: [{ bearerAuth: [] }],
          querystring: z.object({ q: z.string().trim().min(1).max(100), friendId: z.uuid().optional(), before: Before }),
          response: { 200: Found, 401: Unauthorized, 404: NotFound },
        },
      },
      async (request, reply) => {
        const account = await users.find(request.userId);
        if (account === null) return reply.code(404).send({ error: "not_found" });
        const { q, friendId, before } = request.query;
        return reply.send(await notes.search(account.id, q.split(/\s+/).slice(0, 10), friendId?.toLowerCase() ?? null, before ?? null));
      },
    );

    app.withTypeProvider<ZodTypeProvider>().get(
      "/v1/friends/:id/notes",
      {
        schema: {
          operationId: "getFriendNotes",
          summary: "A friend's page: What Nudge knows, then every line tagged to them",
          description:
            "What Nudge knows about them (their lasting facts with each source line, and patterns from the last 90 " +
            "days), then lines tagged to them (yours or Nudge's), newest day first, 50 lines a page in whole days, " +
            "before `before` when given. Pages in Recently deleted are left out. 404 when they aren't your friend " +
            "or are in Recently deleted.",
          security: [{ bearerAuth: [] }],
          params: z.object({ id: z.uuid() }),
          querystring: z.object({ before: Before }),
          response: { 200: FriendPage, 401: Unauthorized, 404: NotFound },
        },
      },
      async (request, reply) => {
        const account = await users.find(request.userId);
        if (account === null) return reply.code(404).send({ error: "not_found" });
        const friendId = request.params.id.toLowerCase();
        const before = request.query.before ?? null;
        const found = await notes.friendLines(account.id, friendId, before);
        if (found === null) return reply.code(404).send({ error: "not_found" });
        const knows = before === null ? await notes.knows(account.id, friendId, todayFor(account, clock()).date) : null;
        // Each fact without its private flag, which is for Nudge's own use.
        const facts = (knows?.facts ?? []).map(({ lineId, day, text }) => ({ lineId, day, text }));
        return reply.send({ ...found, knows: { facts, patterns: knows?.patterns ?? [], replaced: knows?.replaced ?? [] } });
      },
    );

    app.withTypeProvider<ZodTypeProvider>().get(
      "/v1/knows",
      {
        schema: {
          operationId: "getKnows",
          summary: "What Nudge knows: about you, and how much about each friend",
          description:
            "Your own lasting facts, each with its source line and that line's day, and each friend Nudge knows " +
            "something about, with how many facts and patterns and the newest. Pages and friends in Recently deleted " +
            "are left out. Remove a fact with PATCH /v1/notes/lines/:id (`known: removed`).",
          security: [{ bearerAuth: [] }],
          response: { 200: Known, 401: Unauthorized, 404: NotFound },
        },
      },
      async (request, reply) => {
        const account = await users.find(request.userId);
        if (account === null) return reply.code(404).send({ error: "not_found" });
        return reply.send(await notes.knowsAll(account.id, todayFor(account, clock()).date));
      },
    );

    app.withTypeProvider<ZodTypeProvider>().delete(
      "/v1/friends/:id/patterns/:key",
      {
        schema: {
          operationId: "hideFriendPattern",
          summary: "Remove a pattern from What Nudge knows",
          description:
            "The pattern (its `key`, as GET /v1/friends/:id/notes sends it) is never shown or sent to Nudge's AI " +
            "again for this friend. The same key again changes nothing (204). 400 for a key that isn't a pattern; " +
            "404 when they aren't your friend or are in Recently deleted.",
          security: [{ bearerAuth: [] }],
          params: z.object({ id: z.uuid(), key: z.string().max(40) }),
          response: { 204: z.null(), 400: BadRequest, 401: Unauthorized, 404: NotFound },
        },
      },
      async (request, reply) => {
        const account = await users.find(request.userId);
        if (account === null) return reply.code(404).send({ error: "not_found" });
        if (!isPatternKey(request.params.key)) return reply.code(400).send({ error: "bad_request" });
        if (!(await notes.hidePattern(account.id, request.params.id.toLowerCase(), request.params.key))) return reply.code(404).send({ error: "not_found" });
        return reply.code(204).send(null);
      },
    );
  };
}
