import type { FastifyInstance } from "fastify";
import type { ZodTypeProvider } from "fastify-type-provider-zod";
import { z } from "zod";
import { countsAsKinds, type CountsAs } from "../../rules/stars.js";
import { titleFits } from "../../rules/title.js";
import { Unauthorized } from "../auth/plugin.js";
import { todayIn } from "../friends/standing.js";
import type { UserStore } from "../me/users.js";
import { BubbleShape, present } from "./shape.js";
import type { PromiseStore } from "./store.js";

// What a request may say about a promise. Fields left out are left out, never null (the generated Swift client can't
// send null). Text is 1 to 40 characters as a person counts them, after the spaces around it; a place 1 to 200. No
// NUL character, which Postgres can't store.
const Text = z.string().refine((s) => !s.includes("\u0000"));
export const Title = Text.trim().normalize("NFC").refine(titleFits);
export const Details = Text.max(2000);
export const Clock = z.string().regex(/^([01]\d|2[0-3]):[0-5]\d$/);
export const Place = Text.trim().min(1).max(200);
// At most 5 friends on a promise (decision 17). Lowercase, so the same id twice is seen as twice.
export const FriendIds = z.array(z.string().toLowerCase()).max(5);
const MakePromise = z.object({
  id: z.uuid(),
  text: Title,
  details: Details.optional(),
  countsAs: z.enum(countsAsKinds),
  day: z.iso.date(),
  time: Clock.optional(),
  place: Place.optional(),
  friendIds: FriendIds,
});
export const NotFound = z.object({ error: z.literal("not_found") });
// past_day: a day before today in your time zone.
export const BadRequest = z.object({ error: z.enum(["bad_request", "past_day"]) });
const IdTaken = z.object({ error: z.literal("id_taken") });

// A list that names the same id twice.
export const hasDuplicates = (ids: string[]): boolean => new Set(ids).size !== ids.length;

// A place only on Help and Meet up (the database checks it too).
export const placeAllowed = (countsAs: CountsAs): boolean => countsAs === "help" || countsAs === "meet_up";
export const placeFits = (countsAs: CountsAs, place: string | null): boolean => place === null || placeAllowed(countsAs);

// Making promises (specs/005-promises, "The API"). Every route needs your account (PUT /v1/me), for your time zone:
// without it, 404. Someone else's bubble or friend is 404, never 403.
export function promiseRoutes(promises: PromiseStore, users: UserStore, clock: () => Date) {
  return (app: FastifyInstance): void => {
    const routes = app.withTypeProvider<ZodTypeProvider>();

    routes.post(
      "/v1/bubbles",
      {
        schema: {
          operationId: "makePromise",
          summary: "Make a promise, for friends or for yourself",
          description:
            "friendIds [] is a promise to yourself; at most 5 friends. A place only with help or meet_up. Each friend " +
            "is promised today. Sending the same id again answers the promise already made (200), so a resend after " +
            "a dropped connection makes one. 400 past_day for a day before today; 404 when a friend isn't yours, or for " +
            "a resend of a promise since deleted; 409 " +
            "id_taken when the id is someone else's.",
          security: [{ bearerAuth: [] }],
          body: MakePromise,
          response: { 200: BubbleShape, 201: BubbleShape, 400: BadRequest, 401: Unauthorized, 404: NotFound, 409: IdTaken },
        },
      },
      async (request, reply) => {
        const { id, text, countsAs, day, friendIds } = request.body;
        const place = request.body.place ?? null;
        if (!placeFits(countsAs, place) || hasDuplicates(friendIds)) {
          return reply.code(400).send({ error: "bad_request" });
        }
        const account = await users.find(request.userId);
        if (account === null) return reply.code(404).send({ error: "not_found" });
        const now = todayIn(account.timeZone, clock());
        const details = request.body.details ?? "";
        const time = request.body.time ?? null;
        const result = await promises.make(request.userId, now.date, { id, text, details, countsAs, day, time, place, friendIds });
        if (result.made === "new" || result.made === "again") {
          return reply.code(result.made === "new" ? 201 : 200).send(present(result.bubble, now));
        }
        if (result.made === "past_day") return reply.code(400).send({ error: "past_day" });
        if (result.made === "id_taken") return reply.code(409).send({ error: "id_taken" });
        // A friend who isn't yours, or a resend of a promise since deleted (in Recently deleted, hidden everywhere).
        return reply.code(404).send({ error: "not_found" });
      },
    );
  };
}
