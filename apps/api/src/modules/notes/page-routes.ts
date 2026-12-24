import type { FastifyInstance } from "fastify";
import type { ZodTypeProvider } from "fastify-type-provider-zod";
import { z } from "zod";
import { dayAt, todayFor } from "../../rules/day.js";
import { Unauthorized } from "../auth/plugin.js";
import type { UserStore } from "../me/users.js";
import { NotFound } from "../promises/routes.js";
import type { NoteBin } from "./deleted.js";
import { NOTE_MAX } from "./lines.js";
import type { PageStore } from "./pages.js";
import type { PageSaver } from "./save-page.js";

export const Day = z.object({ day: z.iso.date() });
// Always sent. Optional here so an app that knows it still reads the answer of a server that doesn't yet.
export const WontUse = z.boolean().optional();
export const PageLine = z.object({
  id: z.string(),
  text: z.string(),
  // The Nudge day it was first written; an edit never moves it.
  writtenOn: z.string(),
  tags: z.array(z.object({ friendId: z.string(), state: z.enum(["you", "auto"]) })),
  // "Sam?" or "Who?": the words, and the friends it could be, for a tap.
  unsure: z.array(z.object({ said: z.string(), friendIds: z.array(z.string()) })),
  me: z.enum(["you", "auto"]).nullable(),
  // In What Nudge knows: you or Nudge put it there (a fact you removed reads null).
  known: z.enum(["you", "nudge"]).nullable(),
  // This line is marked "Nudge won't use this". A line in a marked note says only its own mark; the note says the note's.
  wontUse: WontUse,
  // Up to 2, in the line's order. `sure` is false only for a guess from vague words ("Week of Dec 28?").
  dates: z.array(
    z.object({ place: z.number().int(), on: z.string(), until: z.string().nullable(), span: z.enum(["day", "days", "week", "month"]), sure: z.boolean() }),
  ),
});
export const Page = z.object({
  day: z.string(),
  // Optional in the contract so an app built from it also works with a server that no longer sends it.
  title: z.string().optional(),
  // Send it back with the next save; null before the page's first save.
  version: z.string().nullable(),
  // The whole note is marked "Nudge won't use this", lines added later too.
  wontUse: WontUse,
  lines: z.array(PageLine),
});
const SavedPage = Page.extend({
  // A new or changed line has words about suicide or self-harm: the app shows the crisis card once. The line is saved.
  crisis: z.boolean(),
});
// A title or version left out is null: the app's generated client leaves a nil out instead of sending null.
export const NewLines = z.object({
  version: z.string().nullish(),
  lines: z
    .array(z.object({ id: z.uuid(), text: z.string().min(1).max(NOTE_MAX) }))
    .max(1000)
    .refine((lines) => new Set(lines.map((l) => l.id.toLowerCase())).size === lines.length, "each id once"),
});
const NewPage = NewLines.extend({ title: z.string().trim().min(1).max(100).nullish() });
const Pages = z.object({
  days: z.array(z.object({ day: z.string(), title: z.string().optional(), firstWords: z.string(), faces: z.array(z.string()) })),
  more: z.boolean(),
});
export const BadRequest = z.object({ error: z.literal("bad_request") });
export const NotSaved = z.object({ error: z.enum(["changed", "note_full", "in_recently_deleted"]) });

const nextDay = (day: string) => new Date(Date.parse(`${day}T00:00:00Z`) + 86_400_000).toISOString().slice(0, 10);

// The Notes tab's pages (specs/015-notes, plan.md "Routes"). Needs your account.
// `readSoon` asks for Notes' reading call after a save or a restore.
export function pageRoutes(notes: PageStore & PageSaver & NoteBin, users: UserStore, clock: () => Date, readSoon: (userId: string) => void) {
  return (app: FastifyInstance): void => {
    app.withTypeProvider<ZodTypeProvider>().get(
      "/v1/notes",
      {
        schema: {
          operationId: "listNotes",
          summary: "The Notes list: your pages, newest first",
          description:
            "Each day's title, first words and the friends tagged on it, 30 days at a time, before `before` (today " +
            "included when left out). `more` when there are older pages.",
          security: [{ bearerAuth: [] }],
          querystring: z.object({ before: z.iso.date().optional() }),
          response: { 200: Pages, 401: Unauthorized, 404: NotFound },
        },
      },
      async (request, reply) => {
        const account = await users.find(request.userId);
        if (account === null) return reply.code(404).send({ error: "not_found" });
        return reply.send(await notes.pages(account.id, request.query.before ?? nextDay(todayFor(account, clock()).date)));
      },
    );

    app.withTypeProvider<ZodTypeProvider>().get(
      "/v1/notes/:day",
      {
        schema: {
          operationId: "getNote",
          summary: "One day's page with its lines, tags and dates",
          description: "An empty page (version null) when there's no note for that day yet; it's made on the first save.",
          security: [{ bearerAuth: [] }],
          params: Day,
          response: { 200: Page, 401: Unauthorized, 404: NotFound },
        },
      },
      async (request, reply) => {
        const account = await users.find(request.userId);
        if (account === null) return reply.code(404).send({ error: "not_found" });
        return reply.send(await notes.page(account.id, request.params.day));
      },
    );

    app.withTypeProvider<ZodTypeProvider>().put(
      "/v1/notes/:day",
      {
        schema: {
          operationId: "saveNote",
          summary: "Save a day's page as typed",
          description:
            "The whole page: its title (null for the day's own) and its lines, each with the id the app made, with " +
            "the version it started from. New lines are written today; pasted text is split into lines at its line " +
            "breaks, and a line over 2,000 characters at its last sentence end. Answers the page with code's tags on " +
            "it. 409 changed when another phone saved since `version`; 409 note_full over 20,000 characters; 409 " +
            "in_recently_deleted when the day's note is in Recently deleted (restore it first); 400 for " +
            "a day after today or a line id on another of your pages.",
          security: [{ bearerAuth: [] }],
          params: Day,
          body: NewPage,
          response: { 200: SavedPage, 400: BadRequest, 401: Unauthorized, 404: NotFound, 409: NotSaved },
        },
      },
      async (request, reply) => {
        const account = await users.find(request.userId);
        if (account === null) return reply.code(404).send({ error: "not_found" });
        const today = todayFor(account, clock()).date;
        if (request.params.day > today) return reply.code(400).send({ error: "bad_request" });
        const result = await notes.savePage(account.id, request.params.day, today, {
          ...request.body,
          title: request.body.title ?? null,
          version: request.body.version ?? null,
        });
        if (result.status === "bad_request") return reply.code(400).send({ error: "bad_request" });
        if (result.status !== "saved") return reply.code(409).send({ error: result.status });
        readSoon(account.id);
        return reply.send({ ...result.page, crisis: result.crisis });
      },
    );
    app.withTypeProvider<ZodTypeProvider>().delete(
      "/v1/notes/:day",
      {
        schema: {
          operationId: "deleteNote",
          summary: "Move a day's page to Recently deleted",
          description:
            "It waits there 30 days with its lines and tags, hidden from the Notes list, search, your friends' pages " +
            "and Nudge's AI, until restored. 404 when you have no note that day.",
          security: [{ bearerAuth: [] }],
          params: Day,
          response: { 204: z.null(), 401: Unauthorized, 404: NotFound },
        },
      },
      async (request, reply) => {
        const account = await users.find(request.userId);
        if (account === null) return reply.code(404).send({ error: "not_found" });
        if (!(await notes.deleteNote(account.id, request.params.day, clock()))) return reply.code(404).send({ error: "not_found" });
        return reply.code(204).send(null);
      },
    );

    app.withTypeProvider<ZodTypeProvider>().post(
      "/v1/notes/:day/restore",
      {
        schema: {
          operationId: "restoreNote",
          summary: "Bring a day's page back from Recently deleted",
          description:
            "Answers the page as GET does, with its lines and tags as they were. Not deleted: answered as it is. " +
            "404 when you have no note that day, or its 30 days are up.",
          security: [{ bearerAuth: [] }],
          params: Day,
          response: { 200: Page, 401: Unauthorized, 404: NotFound },
        },
      },
      async (request, reply) => {
        const account = await users.find(request.userId);
        if (account === null) return reply.code(404).send({ error: "not_found" });
        // Real days, as the wipe counts them.
        const real = dayAt(account.timeZone, clock()).date;
        const page = await notes.restoreNote(account.id, account.timeZone, real, request.params.day);
        if (page === null) return reply.code(404).send({ error: "not_found" });
        readSoon(account.id);
        return reply.send(page);
      },
    );
  };
}
