import type { FastifyInstance } from "fastify";
import type { ZodTypeProvider } from "fastify-type-provider-zod";
import { z } from "zod";
import { dayAt, todayFor, writtenDay } from "../../rules/day.js";
import { Unauthorized } from "../auth/plugin.js";
import type { UserStore } from "../me/users.js";
import { NotFound } from "../promises/routes.js";
import type { NoteBin } from "./deleted.js";
import type { NoteList } from "./list.js";
import { BadRequest, NewLines, NotSaved, PageLine, WontUse } from "./page-routes.js";
import type { PageSaver } from "./save-page.js";

const NoteId = z.object({ id: z.uuid() });
// A note: the day is only its label. `version` goes back with the next save. `wontUse`: the whole note is marked "Nudge won't
// use this", lines added later too.
const Note = z.object({ id: z.string(), day: z.string(), version: z.string().nullable(), wontUse: WontUse, lines: z.array(PageLine) });
const SavedNote = Note.extend({
  // A new or changed line has words about suicide or self-harm, or any line does when the same words are sent again (a
  // lost answer). The line is saved. The app shows the crisis card once, for a line it hadn't heard about.
  crisis: z.boolean(),
});

// The Notes tab as one running list (specs/015-notes, "One running list"): notes by their id, where page-routes.ts goes
// by day for the app before it. Needs your account. `readSoon` asks for Notes' reading call after a save or a restore.
export function noteListRoutes(notes: NoteList & PageSaver & NoteBin, users: UserStore, clock: () => Date, readSoon: (userId: string) => void) {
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

    routes.put(
      "/v1/notes/one/:id",
      {
        schema: {
          operationId: "saveOneNote",
          summary: "Save a note as typed",
          description:
            "The whole note: its lines, each with the id the app made, and the version it started from. Leave the " +
            "version out for a new note, with an id the app made. A new note and new lines are written today, or on " +
            "`writtenOn` when they waited on the phone since then; a day still to come or over 30 days back counts as " +
            "today. Lines are split, tagged and dated as in saveNote. 409 changed when it was saved since `version` " +
            "(or a first save already landed), note_full over 20,000 characters, in_recently_deleted when it has to be " +
            "restored first; 400 for an id that's taken or a line id on another of your notes.",
          security: [{ bearerAuth: [] }],
          params: NoteId,
          body: NewLines.extend({ writtenOn: z.iso.date().optional() }),
          response: { 200: SavedNote, 400: BadRequest, 401: Unauthorized, 404: NotFound, 409: NotSaved },
        },
      },
      async (request, reply) => {
        const account = await users.find(request.userId);
        if (account === null) return reply.code(404).send({ error: "not_found" });
        const id = request.params.id.toLowerCase();
        const writtenOn = writtenDay(request.body.writtenOn, todayFor(account, clock()).date);
        const result = await notes.saveNote(account.id, id, writtenOn, {
          lines: request.body.lines,
          version: request.body.version ?? null,
        });
        if (result.status === "bad_request") return reply.code(400).send({ error: "bad_request" });
        if (result.status !== "saved") return reply.code(409).send({ error: result.status });
        readSoon(account.id);
        return reply.send({ ...result.page, id, crisis: result.crisis });
      },
    );

    routes.delete(
      "/v1/notes/one/:id",
      {
        schema: {
          operationId: "deleteOneNote",
          summary: "Move a note to Recently deleted",
          description: "It waits there 30 days with its lines and tags, hidden everywhere until restored. 404 when it isn't yours.",
          security: [{ bearerAuth: [] }],
          params: NoteId,
          response: { 204: z.null(), 401: Unauthorized, 404: NotFound },
        },
      },
      async (request, reply) => {
        const account = await users.find(request.userId);
        if (account === null || !(await notes.binNote(account.id, request.params.id, clock()))) return reply.code(404).send({ error: "not_found" });
        return reply.code(204).send(null);
      },
    );

    routes.post(
      "/v1/notes/one/:id/restore",
      {
        schema: {
          operationId: "restoreOneNote",
          summary: "Bring a note back from Recently deleted",
          description: "Answers the note as it was. Not deleted: answered as it is. 404 when it isn't yours or its 30 days are up.",
          security: [{ bearerAuth: [] }],
          params: NoteId,
          response: { 200: Note, 401: Unauthorized, 404: NotFound },
        },
      },
      async (request, reply) => {
        const account = await users.find(request.userId);
        if (account === null) return reply.code(404).send({ error: "not_found" });
        // Real days, as the wipe counts them.
        const real = dayAt(account.timeZone, clock()).date;
        const note = await notes.unbinNote(account.id, account.timeZone, real, request.params.id);
        if (note?.id == null) return reply.code(404).send({ error: "not_found" });
        readSoon(account.id);
        return reply.send({ ...note, id: note.id });
      },
    );
  };
}
