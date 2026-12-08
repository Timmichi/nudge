import type { FastifyInstance } from "fastify";
import type { ZodTypeProvider } from "fastify-type-provider-zod";
import { z } from "zod";
import { countsAsKinds } from "../../rules/stars.js";
import { Unauthorized } from "../auth/plugin.js";
import { todayIn } from "../friends/standing.js";
import type { UserStore } from "../me/users.js";
import type { BubbleStore } from "../today/bubbles.js";
import type { PromiseChanges } from "./change.js";
import { BadRequest, Clock, Details, FriendIds, hasDuplicates, NotFound, Place, Title } from "./routes.js";
import { BubbleShape, present } from "./shape.js";

const BubbleId = z.object({ id: z.string() });
// Fields left out don't change; clearing time or place is `remove`, never null (#126).
const Removable = z.enum(["time", "place"]);
const ChangePromise = z.object({
  text: Title.optional(),
  details: Details.optional(),
  countsAs: z.enum(countsAsKinds).optional(),
  day: z.iso.date().optional(),
  time: Clock.optional(),
  place: Place.optional(),
  friendIds: FriendIds.optional(),
  remove: z.array(Removable).optional(),
  // The app's id for this action: required with a move; a resend with it changes nothing.
  actionId: z.uuid().optional(),
});
// changeId: a move, for Undo; left out when the day didn't change.
const ChangedShape = z.object({ bubble: BubbleShape, changeId: z.string().optional() });
const Conflict = z.object({ error: z.enum(["locked_on_its_day", "not_open"]) });

// Changing a promise (specs/005-promises, "Editing"). Needs your account; anyone else's bubble
// is 404.
export function changeRoutes(bubbles: BubbleStore, users: UserStore, clock: () => Date) {
  return (app: FastifyInstance): void => {
    const routes = app.withTypeProvider<ZodTypeProvider>();

    routes.patch(
      "/v1/bubbles/:id",
      {
        schema: {
          operationId: "changePromise",
          summary: "Change a promise: words, details, kind, day, time, place or who's on it",
          description:
            "Only the fields sent change; remove clears time or place. Before its day anything changes; on its day " +
            "(or later) not the day, and nobody can be taken off (409 locked_on_its_day): adding someone is fine. A " +
            "move answers changeId, for Undo, and ends the Kept your word bonus, even moved back. A place only with " +
            "help or meet_up; another kind empties it. A move needs actionId (400 without); a resend with a known " +
            "actionId changes nothing and answers the same changeId. 409 not_open when it isn't an open promise.",
          security: [{ bearerAuth: [] }],
          params: BubbleId,
          body: ChangePromise,
          response: { 200: ChangedShape, 400: BadRequest, 401: Unauthorized, 404: NotFound, 409: Conflict },
        },
      },
      async (request, reply) => {
        const { remove = [], friendIds, ...sent } = request.body;
        const removing = new Set(remove);
        const both = Removable.options.some((field) => removing.has(field) && sent[field] !== undefined);
        if (both || (friendIds !== undefined && hasDuplicates(friendIds))) {
          return reply.code(400).send({ error: "bad_request" });
        }
        const changes: PromiseChanges = { ...sent, friendIds };
        for (const field of removing) changes[field] = null;
        const account = await users.find(request.userId);
        if (account === null) return reply.code(404).send({ error: "not_found" });
        const moment = clock();
        const now = todayIn(account.timeZone, moment);
        const result = await bubbles.change(request.userId, now.date, moment, request.params.id, changes);
        if (result.status === "changed") {
          const answer = { bubble: present(result.bubble, now) };
          return result.changeId === null ? answer : { ...answer, changeId: result.changeId };
        }
        if (result.status === "not_found") return reply.code(404).send({ error: "not_found" });
        if (result.status === "past_day") return reply.code(400).send({ error: "past_day" });
        if (result.status === "bad_place" || result.status === "bad_request") {
          return reply.code(400).send({ error: "bad_request" });
        }
        return reply.code(409).send({ error: result.status });
      },
    );
  };
}
