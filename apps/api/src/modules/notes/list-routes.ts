import type { FastifyInstance } from "fastify";
import type { ZodTypeProvider } from "fastify-type-provider-zod";
import { z } from "zod";
import { Unauthorized } from "../auth/plugin.js";
import type { UserStore } from "../me/users.js";
import { NotFound } from "../promises/routes.js";
import type { NoteList } from "./list.js";
import { PageLine } from "./page-routes.js";

const NoteId = z.object({ id: z.uuid() });
// A note: the day is only its label. `version` goes back with the next save.
const Note = z.object({ id: z.string(), day: z.string(), version: z.string().nullable(), lines: z.array(PageLine) });

// The Notes tab as one running list (specs/015-notes, "One running list"): notes by their id, where page-routes.ts goes
// by day for the app before it. Needs your account.
export function noteListRoutes(notes: NoteList, users: UserStore) {
  return (app: FastifyInstance): void => {
    const routes = app.withTypeProvider<ZodTypeProvider>();

    routes.get(
      "/v1/notes/list",
      {
        schema: {
          operationId: "listNotesByNote",
          summary: "The Notes tab: every note, newest first",
          description:
            "Whole notes, 30 at a time, only those tagged to `friendId` when given. `more` when there are older ones: " +
            "ask again with `before` set to the last note's id. 404 when the friend or that note isn't yours.",
          security: [{ bearerAuth: [] }],
          querystring: z.object({ friendId: z.uuid().optional(), before: z.uuid().optional() }),
          response: { 200: z.object({ notes: z.array(Note), more: z.boolean() }), 401: Unauthorized, 404: NotFound },
        },
      },
      async (request, reply) => {
        const account = await users.find(request.userId);
        if (account === null) return reply.code(404).send({ error: "not_found" });
        const list = await notes.noteList(account.id, request.query.friendId ?? null, request.query.before ?? null);
        if (list === null) return reply.code(404).send({ error: "not_found" });
        return reply.send(list);
      },
    );

    routes.get(
      "/v1/notes/one/:id",
      {
        schema: {
          operationId: "getOneNote",
          summary: "One note with its lines, tags and dates",
          description: "404 when it isn't yours or is in Recently deleted.",
          security: [{ bearerAuth: [] }],
          params: NoteId,
          response: { 200: Note, 401: Unauthorized, 404: NotFound },
        },
      },
      async (request, reply) => {
        const account = await users.find(request.userId);
        const note = account === null ? null : await notes.oneNote(account.id, request.params.id);
        if (note?.id == null) return reply.code(404).send({ error: "not_found" });
        return reply.send({ ...note, id: note.id });
      },
    );
  };
}
