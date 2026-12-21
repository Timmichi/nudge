import type { FastifyInstance } from "fastify";
import type { ZodTypeProvider } from "fastify-type-provider-zod";
import { z } from "zod";
import { Unauthorized } from "../auth/plugin.js";
import type { UserStore } from "../me/users.js";
import { NotFound } from "../promises/routes.js";
import type { LineFinder } from "./find.js";
import { PageLine } from "./page-routes.js";

const Found = z.object({
  // Newest day first, each day's lines in page order; `day` is the page the line is on, for Open.
  lines: z.array(PageLine.extend({ day: z.string() })),
  // Older lines left: ask again with `before` set to the last line's day.
  more: z.boolean(),
});
const Before = z.iso.date().optional();

// Finding lines across your pages (specs/015-notes, spec items 4 and 5). Needs your account.
export function findRoutes(notes: LineFinder, users: UserStore) {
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
          summary: "A friend's page: every line tagged to them",
          description:
            "Lines tagged to them (yours or Nudge's), newest day first, 50 lines a page in whole days, before " +
            "`before` when given. Pages in Recently deleted are left out. 404 when they aren't your friend or are " +
            "in Recently deleted.",
          security: [{ bearerAuth: [] }],
          params: z.object({ id: z.uuid() }),
          querystring: z.object({ before: Before }),
          response: { 200: Found, 401: Unauthorized, 404: NotFound },
        },
      },
      async (request, reply) => {
        const account = await users.find(request.userId);
        if (account === null) return reply.code(404).send({ error: "not_found" });
        const found = await notes.friendLines(account.id, request.params.id.toLowerCase(), request.query.before ?? null);
        if (found === null) return reply.code(404).send({ error: "not_found" });
        return reply.send(found);
      },
    );
  };
}
