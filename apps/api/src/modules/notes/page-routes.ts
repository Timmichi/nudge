import type { FastifyInstance } from "fastify";
import type { ZodTypeProvider } from "fastify-type-provider-zod";
import { z } from "zod";
import { todayFor } from "../../rules/day.js";
import { Unauthorized } from "../auth/plugin.js";
import type { UserStore } from "../me/users.js";
import { NotFound } from "../promises/routes.js";
import type { PageStore } from "./pages.js";

const Day = z.object({ day: z.iso.date() });
const PageLine = z.object({
  id: z.string(),
  text: z.string(),
  // The Nudge day it was first written; an edit never moves it.
  writtenOn: z.string(),
  tags: z.array(z.object({ friendId: z.string(), state: z.enum(["you", "auto"]) })),
  // "Sam?" or "Who?": the words, and the friends it could be, for a tap.
  unsure: z.array(z.object({ said: z.string(), friendIds: z.array(z.string()) })),
  me: z.enum(["you", "auto"]).nullable(),
  // Up to 2, in the line's order. `sure` is false only for a guess from vague words ("Week of Dec 28?").
  dates: z.array(
    z.object({ place: z.number().int(), on: z.string(), until: z.string().nullable(), span: z.enum(["day", "days", "week", "month"]), sure: z.boolean() }),
  ),
});
const Page = z.object({
  day: z.string(),
  title: z.string(),
  // Send it back with the next save; null before the page's first save.
  version: z.string().nullable(),
  lines: z.array(PageLine),
});
const Pages = z.object({
  days: z.array(z.object({ day: z.string(), title: z.string(), firstWords: z.string(), faces: z.array(z.string()) })),
  more: z.boolean(),
});

const nextDay = (day: string) => new Date(Date.parse(`${day}T00:00:00Z`) + 86_400_000).toISOString().slice(0, 10);

// The Notes tab's pages (specs/015-notes, plan.md "Routes"). Needs your account.
export function pageRoutes(notes: PageStore, users: UserStore, clock: () => Date) {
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
  };
}
