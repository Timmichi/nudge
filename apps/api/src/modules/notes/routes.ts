import type { FastifyInstance } from "fastify";
import type { ZodTypeProvider } from "fastify-type-provider-zod";
import { z } from "zod";
import { todayFor } from "../../rules/day.js";
import { Unauthorized } from "../auth/plugin.js";
import type { UserStore } from "../me/users.js";
import { NotFound } from "../promises/routes.js";
import { soundsLikeCrisis } from "../../rules/crisis.js";
import type { NoteStore } from "./lines.js";

const NewLine = z.object({
  // The app's id for this line, which becomes the line's id: a resend with it answers the line already saved.
  actionId: z.uuid(),
  // Every friend it's about, all yours.
  friendIds: z.array(z.uuid()).min(1).max(20),
  text: z.string().trim().min(1).max(500),
});
const NoteLine = z.object({ id: z.string(), text: z.string(), day: z.string(), friendIds: z.array(z.string()) });
// A friend who isn't yours (or is in Recently deleted), or a body that doesn't fit.
const BadRequest = z.object({ error: z.literal("bad_request") });
// Save as a note (specs/010-nudge-agent, decision 9): the long text the app split into lines, untagged or tagged.
const NewLines = z.object({
  lines: z
    // Every character kept (spaces and line breaks too), so no trim: 1 to 500 characters as sent.
    .array(NewLine.extend({ friendIds: z.array(z.uuid()).max(20), text: z.string().min(1).max(500) }))
    .min(1)
    .max(200)
    .refine((lines) => new Set(lines.map((l) => l.actionId.toLowerCase())).size === lines.length, "each actionId once"),
});
const SavedLines = z.object({ lines: z.array(NoteLine) });
const NotSaved = z.object({ error: z.enum(["note_full", "in_recently_deleted"]) });
// Today's page is in Recently deleted: the app asks you to restore it first.
const InRecentlyDeleted = z.object({ error: z.literal("in_recently_deleted") });
const Crisis = z.object({ error: z.literal("crisis") });

// Lines on today's note (specs/007-hold-drop, "The API"). Needs your account.
// `readSoon` asks for Notes' reading call after a line is saved.
export function noteRoutes(notes: NoteStore, users: UserStore, clock: () => Date, readSoon: (userId: string) => void) {
  return (app: FastifyInstance): void => {
    app.withTypeProvider<ZodTypeProvider>().post(
      "/v1/notes/today/lines/batch",
      {
        schema: {
          operationId: "addNoteLines",
          summary: "Save as a note: every line on today's note, or none",
          description:
            "For a message too long for Nudge: the app splits it into lines (each 1 to 500 characters, every " +
            "character kept) and sends them all. 201 the lines, all saved in one go; a resend (every actionId saved) " +
            "answers them (200) and saves nothing. 422 crisis when the words mention suicide or self-harm: the app " +
            "shows the crisis screen, and nothing is saved. 409 note_full when today's note hasn't room (20,000 " +
            "characters a day): nothing is saved. 409 in_recently_deleted when today's page is in Recently deleted " +
            "(restore it first): nothing is saved. 400 when a friend isn't yours.",
          security: [{ bearerAuth: [] }],
          body: NewLines,
          response: { 200: SavedLines, 201: SavedLines, 400: BadRequest, 401: Unauthorized, 404: NotFound, 409: NotSaved, 422: Crisis },
        },
      },
      async (request, reply) => {
        const account = await users.find(request.userId);
        if (account === null) return reply.code(404).send({ error: "not_found" });
        const { lines } = request.body;
        // The gate's crisis word list first (decision 5), on the words as one text so a phrase split across lines is found.
        if (soundsLikeCrisis(lines.map((l) => l.text).join(" "))) return reply.code(422).send({ error: "crisis" });
        const result = await notes.rememberAll(account.id, todayFor(account, clock()).date, lines);
        if (result.status === "bad_request") return reply.code(400).send({ error: "bad_request" });
        if (result.status === "note_full" || result.status === "in_recently_deleted") return reply.code(409).send({ error: result.status });
        if (result.status === "saved") readSoon(account.id);
        return reply.code(result.status === "saved" ? 201 : 200).send({ lines: result.lines });
      },
    );

    app.withTypeProvider<ZodTypeProvider>().post(
      "/v1/notes/today/lines",
      {
        schema: {
          operationId: "addNoteLine",
          summary: "Add a line to today's note, tagged to friends",
          description:
            "\"Anything to remember about Noah?\": the line (1 to 500 characters) goes on today's note (made if " +
            "there's none), tagged to every friend sent. 201 the line; a resend with the same actionId answers the " +
            "line already saved (200) and saves nothing. 409 in_recently_deleted when today's page is in Recently " +
            "deleted (restore it first). 400 when a friend isn't yours.",
          security: [{ bearerAuth: [] }],
          body: NewLine,
          response: { 200: NoteLine, 201: NoteLine, 400: BadRequest, 401: Unauthorized, 404: NotFound, 409: InRecentlyDeleted },
        },
      },
      async (request, reply) => {
        const account = await users.find(request.userId);
        if (account === null) return reply.code(404).send({ error: "not_found" });
        const { actionId, friendIds, text } = request.body;
        const today = todayFor(account, clock()).date;
        const result = await notes.remember(account.id, today, actionId, friendIds, text);
        if (result.status === "bad_request") return reply.code(400).send({ error: "bad_request" });
        if (result.status === "in_recently_deleted") return reply.code(409).send({ error: "in_recently_deleted" });
        if (result.status === "saved") readSoon(account.id);
        return reply.code(result.status === "saved" ? 201 : 200).send(result.line);
      },
    );
  };
}
