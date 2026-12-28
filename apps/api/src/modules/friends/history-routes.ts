import type { FastifyInstance } from "fastify";
import type { ZodTypeProvider } from "fastify-type-provider-zod";
import { z } from "zod";
import { PAGE_END } from "../../rules/friend-history.js";
import { countsAsKinds } from "../../rules/stars.js";
import { Unauthorized } from "../auth/plugin.js";
import type { UserStore } from "../me/users.js";
import { NotFound } from "../promises/routes.js";
import type { HistoryReads } from "../streak/friend-history.js";
import type { FriendStore } from "./friends.js";

const HistoryItem = z.object({
  // For the app's list only: a missed due day has no bubble.
  id: z.string(),
  // rules/friend-history.ts HistoryKind. A plain string, so the app can skip a kind added after it was built.
  kind: z.string(),
  // The day you did it; for the rest the promise's day, or the due day (YYYY-MM-DD).
  day: z.string(),
  // A promise's words, to follow others ("Let go: call Leo").
  title: z.string().optional(),
  countsAs: z.enum(countsAsKinds).optional(),
  // What it added with this friend, the Kept your word bonus included. Left out when it added none.
  stars: z.int().optional(),
});

// The "With Leo" list on a friend's page (specs/003-friends "Friend history"). Needs your account.
export function friendHistoryRoutes(friends: FriendStore, users: UserStore, clock: () => Date, history: HistoryReads) {
  return (app: FastifyInstance): void => {
    app.withTypeProvider<ZodTypeProvider>().get(
      "/v1/friends/:id/history",
      {
        schema: {
          operationId: "getFriendHistory",
          summary: "What happened with one friend, newest first",
          description:
            "30 at a time. `kind` is did (a nudge or a catch-up you did), kept or kept_late (a promise kept by its day, or " +
            "after it), late (a due day that passed), missed (a promise with no answer), let_go, they_cancelled or " +
            "called_off. `next` when there are older ones: ask again with it as `after`. 404 when the friend isn't yours.",
          security: [{ bearerAuth: [] }],
          params: z.object({ id: z.uuid() }),
          querystring: z.object({ after: z.string().regex(PAGE_END).optional() }),
          response: { 200: z.object({ items: z.array(HistoryItem), next: z.string().nullable() }), 401: Unauthorized, 404: NotFound },
        },
      },
      async (request, reply) => {
        const account = await users.find(request.userId);
        const friend = account === null ? null : await friends.find(account.id, account.timeZone, request.params.id);
        if (account === null || friend === null) return reply.code(404).send({ error: "not_found" });
        return reply.send(await history.friendHistory(account, friend, clock(), request.query.after ?? null));
      },
    );
  };
}
