import type { FastifyInstance } from "fastify";
import type { ZodTypeProvider } from "fastify-type-provider-zod";
import { z } from "zod";
import { todayFor } from "../../rules/day.js";
import { isPatternKey } from "../../rules/patterns.js";
import { Unauthorized } from "../auth/plugin.js";
import type { UserStore } from "../me/users.js";
import { NotFound } from "../promises/routes.js";
import type { CloseFinder } from "./find-close.js";
import type { LineFinder } from "./find.js";
import type { KnowsStore } from "./knows.js";
import { BadRequest, PageLine } from "./page-routes.js";

const Found = z.object({
  // Newest day first, each day's lines in page order; `day` is the page the line is on, for Open.
  lines: z.array(PageLine.extend({ day: z.string() })),
  // Older lines left: ask again with `before` set to the last line's day.
  more: z.boolean(),
});
// `noteId` is the note to open: a day can hold several. Lines about every friend picked come first, then lines about
// only some of them; `aboutAll` says which group a line is in (always true with one friend or none).
const SearchFound = Found.extend({ lines: z.array(PageLine.extend({ noteId: z.string(), day: z.string(), aboutAll: z.boolean() })) });
const Before = z.iso.date().optional();
const TrueOrFalse = z.preprocess((said) => (said === "true" ? true : said === "false" ? false : said), z.boolean());
// In a URL one friend is text and several are a list, so one is made a list of one.
const PickedFriends = z.preprocess((ids) => (typeof ids === "string" ? [ids] : ids), z.array(z.uuid()).max(50)).optional();
// Always sent, and optional as wontUse is.
const AddedBy = z.enum(["you", "nudge"]).optional();
const FriendPage = Found.extend({
  // What Nudge knows about them, on the first page only (empty when `before` is sent).
  knows: z.object({
    // Every one, newest first. `text` is Nudge's short wording or your line's own words; `day` is the line's page; `by` is
    // who added it, for Undo after a removal.
    facts: z.array(z.object({ lineId: z.string(), day: z.string(), text: z.string(), by: AddedBy })),
    // Counted by code from the last 90 days: "You mostly text Priya", "Usually Saturdays".
    patterns: z.array(z.object({ key: z.string(), text: z.string() })),
    // The 5 newest facts a newer line replaced, shown struck through: `until` is the newer line's day.
    replaced: z.array(z.object({ lineId: z.string(), text: z.string(), until: z.string(), byLineId: z.string() })),
  }),
});

// How you talk joins as its own list (specs/015-notes, "How you talk").
const Known = z.object({
  // Facts about you, newest day first. `text` is Nudge's short wording or your line's own words; `day` is the line's page;
  // `by` is who added it, for Undo after a removal.
  you: z.array(z.object({ lineId: z.string(), text: z.string(), from: z.enum(["notes"]), day: z.string(), by: AddedBy })),
  // Friends Nudge knows something about, the most first: how many facts and patterns, and the newest one's words.
  friends: z.array(z.object({ friendId: z.string(), count: z.int(), newest: z.string() })),
});

// The first 10 words typed.
const wordsIn = (q = "") => q.split(/\s+/).filter((word) => word !== "").slice(0, 10);
const eachOnce = (ids: string[] = []) => [...new Set(ids.map((id) => id.toLowerCase()))];

// Finding lines across your pages (specs/015-notes, "Searching notes" and spec item 4). Needs your account.
export function findRoutes(notes: LineFinder & CloseFinder & KnowsStore, users: UserStore, clock: () => Date) {
  return (app: FastifyInstance): void => {
    app.withTypeProvider<ZodTypeProvider>().get(
      "/v1/notes/search",
      {
        schema: {
          operationId: "searchNotes",
          summary: "Search all notes by words, friends or both",
          description:
            "Every line, tagged or not, holding each word of `q` in any case; only lines tagged to at least one " +
            "`friendId` when any are given (up to 50). Lines tagged to all of them come first, newest day first, then " +
            "the others, newest day first; `aboutAll` on each line says which, and `noteId` which note it's on. 50 lines a page in whole days: for the " +
            "next, send the last line's `day` as `before` and its `aboutAll` as `aboutAll` (true when left out). " +
            "400 with neither words nor a friend. Pages in Recently deleted are left out.",
          security: [{ bearerAuth: [] }],
          querystring: z.object({
            q: z.string().trim().max(100).optional(),
            friendId: PickedFriends,
            before: Before,
            aboutAll: TrueOrFalse.optional(),
          }),
          response: { 200: SearchFound, 400: BadRequest, 401: Unauthorized, 404: NotFound },
        },
      },
      async (request, reply) => {
        const account = await users.find(request.userId);
        if (account === null) return reply.code(404).send({ error: "not_found" });
        const { before, aboutAll } = request.query;
        const words = wordsIn(request.query.q);
        const friendIds = eachOnce(request.query.friendId);
        if (words.length === 0 && friendIds.length === 0) return reply.code(400).send({ error: "bad_request" });
        const after = before === undefined ? null : { day: before, aboutAll: aboutAll ?? true };
        return reply.send(await notes.search(account.id, words, friendIds, after));
      },
    );

    app.withTypeProvider<ZodTypeProvider>().get(
      "/v1/notes/search/close",
      {
        schema: {
          operationId: "searchNotesClose",
          summary: "Lines close in meaning to a search, a moment after the ones with its words",
          description:
            "Up to 10 lines about a friend, from notes that GET /v1/notes/search with the same `q` and `friendId` " +
            "doesn't find: those tagged to all the friends first, then the closest. No more pages. An empty list, never " +
            "an error, when Voyage AI doesn't answer in 1 second or isn't set up, when `searchConsent` is false " +
            "(GET /v1/me), and for a search with crisis words, which is never sent to it.",
          security: [{ bearerAuth: [] }],
          querystring: z.object({ q: z.string().trim().min(1).max(100), friendId: PickedFriends }),
          response: { 200: SearchFound.omit({ more: true }), 401: Unauthorized, 404: NotFound },
        },
      },
      async (request, reply) => {
        const account = await users.find(request.userId);
        if (account === null) return reply.code(404).send({ error: "not_found" });
        if (!account.searchConsent) return reply.send({ lines: [] });
        const { q, friendId } = request.query;
        return reply.send({ lines: await notes.closeLines(account.id, q, wordsIn(q), eachOnce(friendId)) });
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
        const facts = (knows?.facts ?? []).map(({ lineId, day, text, by }) => ({ lineId, day, text, by }));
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
