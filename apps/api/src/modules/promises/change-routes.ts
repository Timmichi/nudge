import type { FastifyInstance } from "fastify";
import type { ZodTypeProvider } from "fastify-type-provider-zod";
import { z } from "zod";
import { partsOfDay, setsBoth } from "../../rules/part-of-day.js";
import { countsAsKinds } from "../../rules/stars.js";
import { Unauthorized } from "../auth/plugin.js";
import { todayFor } from "../../rules/day.js";
import { tapOf } from "../../rules/late.js";
import type { CheckInStore } from "../checkin/store.js";
import type { UserStore } from "../me/users.js";
import { Day } from "../regulars/shape.js";
import type { BubbleStore } from "../today/bubbles.js";
import type { PromiseChanges } from "./change.js";
import { BadRequest, Clock, Details, FriendIds, hasDuplicates, madeAt, NotFound, Place, Title } from "./routes.js";
import { ClearedStreak, streakAfter } from "./answer-routes.js";
import { BubbleShape, present } from "./shape.js";

const BubbleId = z.object({ id: z.string() });
// Fields left out don't change; clearing time, partOfDay or place is `remove`, never null (#126). Setting time clears
// partOfDay, and the other way round; both at once is refused.
const Removable = z.enum(["time", "partOfDay", "place"]);
const ChangePromise = z.object({
  text: Title.optional(),
  details: Details.optional(),
  countsAs: z.enum(countsAsKinds).optional(),
  day: Day.optional(),
  time: Clock.optional(),
  partOfDay: z.enum(partsOfDay).optional(),
  place: Place.optional(),
  friendIds: FriendIds.optional(),
  remove: z.array(Removable).optional(),
  // The app's id for this action: required with a move; a resend with it changes nothing.
  actionId: z.uuid().optional(),
  // "Move your reminder too?" when the day or time changes: move (also when left out) or keep.
  reminder: z.enum(["move", "keep"]).optional(),
  madeAt,
});
const PromiseIt = z.object({
  day: z.iso.date(),
  time: Clock.optional(),
  // Or a part of the day; both is 400.
  partOfDay: z.enum(partsOfDay).optional(),
  text: Title.optional(),
  details: Details.optional(),
  countsAs: z.enum(countsAsKinds).optional(),
  place: Place.optional(),
  // The app's id for this tap: a resend with it answers the same changeId (or, once undone, the nudge as it is).
  actionId: z.uuid().optional(),
  madeAt,
});
// The promise, as before, plus changeId for Undo: left out for a promise made before Undo could take it back. And
// streak: the flame, when nobody is late.
const PromisedShape = BubbleShape.and(z.object({ changeId: z.string().optional(), ...ClearedStreak }));
// changeId: a move, for Undo; left out when the day didn't change.
const ChangedShape = z.object({ bubble: BubbleShape, changeId: z.string().optional() });
const Conflict = z.object({ error: z.enum(["locked_on_its_day", "not_open", "same_rule_day"]) });
const NotOpen = z.object({ error: z.literal("not_open") });
const PromiseRefused = z.object({ error: z.enum(["bad_request", "past_day", "past_due_day"]) });

// Changing a promise and promising a nudge (specs/005-promises, "Editing"). Needs your account; anyone else's bubble
// is 404.
export function changeRoutes(bubbles: BubbleStore, users: UserStore, clock: () => Date, checkIns: CheckInStore) {
  return (app: FastifyInstance): void => {
    const routes = app.withTypeProvider<ZodTypeProvider>();

    routes.patch(
      "/v1/bubbles/:id",
      {
        schema: {
          operationId: "changePromise",
          summary: "Change a promise (words, details, kind, day, time of day, place, who's on it), or a nudge's words",
          description:
            "Only the fields sent change; remove clears time, partOfDay or place. A time and a part of the day replace each " +
            "other: sending one clears the other, and both is 400. Before its day anything changes; on its day " +
            "(or later) not the day, and nobody can be taken off (409 locked_on_its_day): adding someone is fine. " +
            "friendIds names everyone on it, 1 to 5 (400 no_friend with none). A " +
            "move answers changeId, for Undo, and past its first day ends the Kept your word bonus until it's moved back to " +
            "that day or before it (not on a make-up). A place only with " +
            "help or meet_up; another kind empties it. A move needs actionId (400 without); a resend with a known " +
            "actionId changes nothing and answers the same changeId. An open nudge changes only text, details and " +
            "countsAs, and stays a nudge in your words (writtenBy you); anything else on a nudge is 400. When the day or " +
            "time changes, reminder move (or left out) shifts the pings not sent yet by as much (a ping then in the " +
            "past is dropped; a move's Undo puts them back) and keep leaves them. With another part of the day, or a " +
            "time in place of one, pings you didn't pick become the new choice's own. 409 not_open " +
            "when it isn't open; 409 same_rule_day for a move onto another date of its repeat, made yet or not. madeAt: when it " +
            "was tapped, for one sent later: its day and the new one are judged as of then (as of now once that was more than 6 days ago).",
          security: [{ bearerAuth: [] }],
          params: BubbleId,
          body: ChangePromise,
          response: { 200: ChangedShape, 400: BadRequest, 401: Unauthorized, 404: NotFound, 409: Conflict },
        },
      },
      async (request, reply) => {
        const { remove = [], friendIds, madeAt: tapped, ...sent } = request.body;
        const removing = new Set(remove);
        if (friendIds?.length === 0) return reply.code(400).send({ error: "no_friend" });
        const both = Removable.options.some((field) => removing.has(field) && sent[field] !== undefined);
        if (both || setsBoth(sent) || (friendIds !== undefined && hasDuplicates(friendIds))) {
          return reply.code(400).send({ error: "bad_request" });
        }
        const changes: PromiseChanges = { ...sent, friendIds };
        for (const field of removing) changes[field] = null;
        const account = await users.find(request.userId);
        if (account === null) return reply.code(404).send({ error: "not_found" });
        const moment = clock();
        const now = todayFor(account, moment);
        const { today, tappedOn } = tapOf(account, tapped, moment);
        const result = await bubbles.change(request.userId, today, moment, request.params.id, changes, tappedOn);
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

    routes.post(
      "/v1/bubbles/:id/promise",
      {
        schema: {
          operationId: "promiseNudge",
          summary: "Promise a nudge: it becomes the promise, with a day",
          description:
            "The nudge itself becomes the promise (it isn't copied), its day first set, each friend promised today. " +
            "Answers changeId, for Undo (POST /v1/bubbles/:id/undo gives back the same nudge for about 10 s, unless it " +
            "was edited, a catch-up with a friend on it renewed their rhythm since, or the rhythm nudge that took its place " +
            "was answered). time or partOfDay, never both (400). A promised rhythm nudge leaves another open one, which shows while no promise stands in for it. A resend with the same actionId " +
            "answers the same changeId, or once undone the nudge as it is; actionId is optional (the server makes one). " +
            "Already a promise: answered as it is, with its changeId unless that was undone (Undo still answers 409 too_late once 10 s or an edit has passed). 400 past_day for a " +
            "day before today (past_due_day is going: never sent); 409 not_open when it was already answered. madeAt: when it was tapped, " +
            "as for a change; a nudge that ended since then can still be promised.",
          security: [{ bearerAuth: [] }],
          params: BubbleId,
          body: PromiseIt,
          response: { 200: PromisedShape, 400: PromiseRefused, 401: Unauthorized, 404: NotFound, 409: NotOpen },
        },
      },
      async (request, reply) => {
        if (setsBoth(request.body)) return reply.code(400).send({ error: "bad_request" });
        const account = await users.find(request.userId);
        if (account === null) return reply.code(404).send({ error: "not_found" });
        const moment = clock();
        const now = todayFor(account, moment);
        const { madeAt: tapped, ...changes } = request.body;
        const { today, tappedOn } = tapOf(account, tapped, moment);
        const result = await bubbles.promise(request.userId, today, moment, request.params.id, changes, tappedOn);
        if (result.status === "promised") {
          const bubble = { ...present(result.bubble, now), streak: await streakAfter(checkIns, request, account, moment) };
          return result.changeId === null ? bubble : { ...bubble, changeId: result.changeId };
        }
        if (result.status === "not_found") return reply.code(404).send({ error: "not_found" });
        if (result.status === "past_day") return reply.code(400).send({ error: "past_day" });
        if (result.status === "bad_place") return reply.code(400).send({ error: "bad_request" });
        return reply.code(409).send({ error: "not_open" });
      },
    );
  };
}
