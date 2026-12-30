import type { FastifyInstance } from "fastify";
import type { ZodTypeProvider } from "fastify-type-provider-zod";
import { z } from "zod";
import { partsOfDay, setsBoth } from "../../rules/part-of-day.js";
import { countsAsKinds, type CountsAs } from "../../rules/stars.js";
import { titleFits } from "../../rules/title.js";
import { Unauthorized } from "../auth/plugin.js";
import { todayFor } from "../../rules/day.js";
import { tapOf } from "../../rules/late.js";
import type { UserStore } from "../me/users.js";
import { BubbleShape, present } from "./shape.js";
import { defaultChoice } from "../reminders/promise-reminder.js";
import { Clock, Ping } from "../reminders/shape.js";

export { Clock };
import type { PromiseStore } from "./store.js";

// What a request may say about a promise. Fields left out are left out, never null (the generated Swift client can't
// send null). Text is 1 to 40 characters as a person counts them, after the spaces around it; a place 1 to 200. No
// NUL character, which Postgres can't store.
const Text = z.string().refine((s) => !s.includes("\u0000"));
export const Title = Text.trim().normalize("NFC").refine(titleFits);
export const Details = Text.max(2000);
export const Place = Text.trim().min(1).max(200);
// 1 to 5 friends on a promise (decision 17; a promise is always for a friend, Tim 2026-12-22). None is answered no_friend
// by the routes. Lowercase, so the same id twice is seen as twice.
export const FriendIds = z.array(z.string().toLowerCase()).max(5);
// When it was tapped, for a change sent later (specs/020-offline): it counts for that moment's Nudge day (rules/late.ts
// tapDay). Left out: now.
export const madeAt = z.iso.datetime().optional();
const MakePromise = z.object({
  id: z.uuid(),
  text: Title,
  details: Details.optional(),
  countsAs: z.enum(countsAsKinds),
  day: z.iso.date(),
  time: Clock.optional(),
  // Or a part of the day; both is 400.
  partOfDay: z.enum(partsOfDay).optional(),
  place: Place.optional(),
  friendIds: FriendIds,
  // The Remind me row (specs/012-reminders). Left out: the default pings (GET /v1/reminders/default-pings
  // for=promise), on with a time or a part of the day and off with neither. on true: on at the default pings; on false:
  // switched off. pings: those, in place of the default, on unless on false.
  reminder: z.object({ on: z.boolean().optional(), pings: z.array(Ping).max(20).optional() }).optional(),
  // The reminder it replaces ("Make this a promise instead?"): it goes to Recently deleted as the promise is made.
  fromReminderId: z.uuid().optional(),
  madeAt,
});
export const NotFound = z.object({ error: z.literal("not_found") });
// past_day: a day before today in your time zone. no_friend: a promise with nobody on it.
export const BadRequest = z.object({ error: z.enum(["bad_request", "past_day", "no_friend"]) });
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
          summary: "Make a promise, for 1 to 5 friends",
          description:
            "friendIds: 1 to 5 friends (400 no_friend with none). A place only with help or meet_up. " +
            "time or partOfDay, never both (400). Each friend " +
            "is promised today. Sending the same id again answers the promise already made (200), so a resend after " +
            "a dropped connection makes one. Its reminder is made with it: reminder left out is at the default pings, " +
            "on with a time or a part of the day and off with neither; on true is on at the default pings, on false switches it off, pings " +
            "replaces the default; with no ping still to come it starts off. fromReminderId: the reminder it replaces, moved " +
            "to Recently deleted in the same step. 400 " +
            "past_day for a day before today, bad_request for a ping not still to come. madeAt: when it was tapped, for one " +
            "sent later: both are judged as of then (the day as of now once that was more than 6 days ago), and a ping " +
            "whose time has passed since is left out; 404 when a friend isn't yours, or " +
            "the reminder isn't yours or is deleted already (and then no promise is made), or for " +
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
        if (friendIds.length === 0) return reply.code(400).send({ error: "no_friend" });
        if (!placeFits(countsAs, place) || hasDuplicates(friendIds) || setsBoth(request.body)) {
          return reply.code(400).send({ error: "bad_request" });
        }
        const account = await users.find(request.userId);
        if (account === null) return reply.code(404).send({ error: "not_found" });
        const moment = clock();
        const now = todayFor(account, moment);
        const details = request.body.details ?? "";
        const { time = null, partOfDay = null } = request.body;
        const sent = request.body.reminder ?? {};
        const reminder =
          sent.on === undefined && sent.pings === undefined
            ? defaultChoice({ time, partOfDay })
            : { on: sent.on ?? true, pings: sent.pings ?? null };
        const made = { id, text, details, countsAs, day, time, partOfDay, place, friendIds, reminder, fromReminderId: request.body.fromReminderId ?? null };
        const tap = tapOf(account, request.body.madeAt, moment);
        const result = await promises.make(request.userId, tap.today, moment, made, tap.at);
        if (result.made === "new" || result.made === "again") {
          return reply.code(result.made === "new" ? 201 : 200).send(present(result.bubble, now));
        }
        if (result.made === "past_day") return reply.code(400).send({ error: "past_day" });
        if (result.made === "past_ping") return reply.code(400).send({ error: "bad_request" });
        if (result.made === "id_taken") return reply.code(409).send({ error: "id_taken" });
        // A friend or reminder that isn't yours, or a resend of a promise since deleted (in Recently deleted, hidden everywhere).
        return reply.code(404).send({ error: "not_found" });
      },
    );
  };
}
