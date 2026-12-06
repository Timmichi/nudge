import type { FastifyInstance } from "fastify";
import type { ZodTypeProvider } from "fastify-type-provider-zod";
import { z } from "zod";
import { Unauthorized } from "../auth/plugin.js";
import type { Birthday, FriendStore } from "./friends.js";

const BirthdayShape = z.object({
  month: z.int().min(1).max(12),
  day: z.int().min(1).max(31),
  year: z.int().min(1900).nullable(),
});
// One shared "Friend" in openapi.json, so the app has one Friend type for every route.
export const FriendShape = z.object({
  id: z.string(),
  name: z.string(),
  rhythmDays: z.int().nullable(),
  birthday: BirthdayShape.nullable(),
  pips: z.int(),
  lastCaughtUpOn: z.string().nullable(),
}).meta({ id: "Friend" });
// A birthday as the app sends it: no year is left out, never null (the generated Swift client can't send null).
export const BirthdayIn = z.object({
  month: z.int().min(1).max(12),
  day: z.int().min(1).max(31),
  year: z.int().min(1900).optional(),
});
// Fields the app leaves out are left out, never sent as null: the generated Swift client can't send null.
const AddFriend = z.object({
  name: z.string().trim().min(1).max(60),
  // Left out is rhythm None. The app fills it in from "How close are you?" (7, 14, 30 or 90); any 1 to 365 is fine.
  rhythmDays: z.int().min(1).max(365).optional(),
  birthday: BirthdayIn.optional(),
});
const FriendId = z.object({ id: z.string() });
const NotFound = z.object({ error: z.literal("not_found") });
// bad_birthday: a date that doesn't exist (Feb 30, or Feb 29 in a year that had none) or a year still to come.
const BadRequest = z.object({ error: z.enum(["bad_request", "bad_birthday"]) });

// A birthday that could happen: the day exists in that month (Feb 29 only in a leap year, or with no year) and the
// year, if given, isn't in the future.
export function realBirthday(birthday: Birthday, now: Date): boolean {
  const date = new Date(Date.UTC(birthday.year ?? 2000, birthday.month - 1, birthday.day));
  const exists = date.getUTCMonth() === birthday.month - 1 && date.getUTCDate() === birthday.day;
  return exists && (birthday.year === null || birthday.year <= now.getUTCFullYear());
}

// Your friends (spec F2, specs/003-friends "The API"). Someone else's friend id is 404, never 403.
export function friendsRoutes(friends: FriendStore) {
  return (app: FastifyInstance): void => {
    const routes = app.withTypeProvider<ZodTypeProvider>();

    routes.post(
      "/v1/friends",
      {
        schema: {
          operationId: "addFriend",
          summary: "Add a friend",
          description:
            "Only a name is needed. A new friend starts at 3 pips. 404 when you have no account yet (PUT /v1/me first).",
          security: [{ bearerAuth: [] }],
          body: AddFriend,
          response: { 201: FriendShape, 400: BadRequest, 401: Unauthorized, 404: NotFound },
        },
      },
      async (request, reply) => {
        const { name } = request.body;
        const rhythmDays = request.body.rhythmDays ?? null;
        const sent = request.body.birthday;
        const birthday = sent === undefined ? null : { month: sent.month, day: sent.day, year: sent.year ?? null };
        if (birthday !== null && !realBirthday(birthday, new Date())) return reply.code(400).send({ error: "bad_birthday" });
        const friend = await friends.add(request.userId, { name, rhythmDays, birthday });
        if (friend === null) return reply.code(404).send({ error: "not_found" });
        return reply.code(201).send(friend);
      },
    );

    routes.get(
      "/v1/friends/:id",
      {
        schema: {
          operationId: "getFriend",
          summary: "One of your friends",
          description: "404 for an id that isn't one of your friends.",
          security: [{ bearerAuth: [] }],
          params: FriendId,
          response: { 200: FriendShape, 401: Unauthorized, 404: NotFound },
        },
      },
      async (request, reply) => {
        const friend = await friends.find(request.userId, request.params.id);
        if (friend === null) return reply.code(404).send({ error: "not_found" });
        return friend;
      },
    );
  };
}
