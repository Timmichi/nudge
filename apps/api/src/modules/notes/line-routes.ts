import type { FastifyInstance } from "fastify";
import type { ZodTypeProvider } from "fastify-type-provider-zod";
import { z } from "zod";
import { Unauthorized } from "../auth/plugin.js";
import type { UserStore } from "../me/users.js";
import { NotFound } from "../promises/routes.js";
import { type LineChanger, NOT_A_FRIEND } from "./line-change.js";
import { BadRequest, Page } from "./page-routes.js";

const LineId = z.object({ id: z.uuid() });
const Friends = z.array(z.uuid()).max(20);
const LineChange = z.object({
  tags: z.object({ add: Friends.optional(), remove: Friends.optional() }).optional(),
  // A "Sam?" or "Who?" on the line, by the words in its `unsure`: the friend picked, or not_a_friend.
  who: z.object({ said: z.string().min(1).max(40), answer: z.union([z.uuid(), z.literal(NOT_A_FRIEND)]) }).optional(),
  me: z.enum(["you", "removed"]).optional(),
  // Add the line to What Nudge knows (in your words); mark it "Nudge won't use this", a fact or not (removed); or let Nudge
  // use it again (allowed).
  known: z.enum(["you", "removed", "allowed"]).optional(),
  // removed or allowed for the line's whole note, lines added later too. Each line's own mark stays as it is. (true, not
  // a yes or no: leaving it out means this line only.)
  wholeNote: z.literal(true).optional(),
  // Not replaced: a struck-through fact is current again. (false, not null: the Swift client can't send null.)
  replaced: z.literal(false).optional(),
  // The date at `place`: confirm (That's right), { on } (another day), or remove (No date). null also means No date,
  // but the app's generated client never sends null, so it says remove.
  date: z
    .object({
      place: z.union([z.literal(1), z.literal(2)]),
      to: z.union([z.enum(["confirm", "remove"]), z.object({ on: z.iso.date() }), z.null()]),
    })
    .optional(),
});

// One line, from anywhere (specs/015-notes, plan "Routes"). Needs your account. `readSoon` asks for the job that also gets
// a newly tagged line its numbers for Notes search.
export function lineRoutes(notes: LineChanger, users: UserStore, readSoon: (userId: string) => void) {
  return (app: FastifyInstance): void => {
    app.withTypeProvider<ZodTypeProvider>().patch(
      "/v1/notes/lines/:id",
      {
        schema: {
          operationId: "changeNoteLine",
          summary: "Change one line's tags, Me tag, date or place in What Nudge knows",
          description:
            "Any of: tags added (yours) or removed (a removed tag never comes back on that line); a \"Sam?\" or " +
            "\"Who?\" answered, which answers it on every line of the page about the same person; Me set or removed; " +
            "the date at a place confirmed, moved to one day, or removed; added to What Nudge knows in your words (known " +
            "you), marked \"Nudge won't use this\" (removed) or let Nudge use it again (allowed), or with wholeNote the " +
            "line's whole note marked or allowed; replaced false (Not replaced) makes a struck-through fact current again. Answers the line's page as GET does; its " +
            "version doesn't change. 404 when the line isn't yours or its page is in Recently deleted; 400 for a " +
            "friend who isn't yours, no \"Who?\" with those words, no date at that place, or wholeNote without removed or allowed.",
          security: [{ bearerAuth: [] }],
          params: LineId,
          body: LineChange,
          response: { 200: Page, 400: BadRequest, 401: Unauthorized, 404: NotFound },
        },
      },
      async (request, reply) => {
        const account = await users.find(request.userId);
        if (account === null) return reply.code(404).send({ error: "not_found" });
        const { date, ...rest } = request.body;
        const change = date === undefined ? rest : { ...rest, date: { place: date.place, to: date.to === "remove" ? null : date.to } };
        const result = await notes.changeLine(account.id, request.params.id.toLowerCase(), change);
        if (result.status === "not_found") return reply.code(404).send({ error: "not_found" });
        if (result.status === "bad_request") return reply.code(400).send({ error: "bad_request" });
        readSoon(account.id);
        return reply.send(result.page);
      },
    );
  };
}
