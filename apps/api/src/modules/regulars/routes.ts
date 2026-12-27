import type { FastifyInstance } from "fastify";
import type { ZodTypeProvider } from "fastify-type-provider-zod";
import { z } from "zod";
import { todayFor } from "../../rules/day.js";
import { partsOfDay, setsBoth } from "../../rules/part-of-day.js";
import { remindsByDefault } from "../../rules/reminders.js";
import { countsAsKinds } from "../../rules/stars.js";
import { Unauthorized } from "../auth/plugin.js";
import type { UserStore } from "../me/users.js";
import { NotNow } from "../promises/answer-routes.js";
import { Details, hasDuplicates, NotFound, Place, placeFits, Title } from "../promises/routes.js";
import { What } from "../reminders/routes.js";
import { Clock } from "../reminders/shape.js";
import type { Regular } from "./dates.js";
import { Day, present, RegularShape, repeatOf, RepeatShape, RulePingShape } from "./shape.js";
import type { RegularStore } from "./store.js";

const NewRegular = z.object({
  // The app's id for this repeat: a resend with it answers the one already made.
  actionId: z.uuid(),
  makes: z.enum(["reminder", "promise"]),
  // Nobody (Just me) or one friend for a reminder, 1 to 5 for a promise.
  friendIds: z.array(z.uuid().toLowerCase()).max(5),
  // 1 to 140 characters for a reminder, 1 to 40 for a promise.
  text: z.string(),
  details: Details.optional(),
  // A promise only: what it counts as, which it needs, and its place, on Help and Meet up.
  countsAs: z.enum(countsAsKinds).optional(),
  place: Place.optional(),
  time: Clock.optional(),
  // A promise only, instead of a time; both is 400.
  partOfDay: z.enum(partsOfDay).optional(),
  repeat: RepeatShape,
  // Left out: on, with the default pings; for a promise with no time or part of the day, off, as on a one-time promise.
  remind: z.object({ on: z.boolean(), pings: z.array(RulePingShape).max(20).optional() }).optional(),
  // Your saved reminder that becomes the first date, or for a promise your saved promise.
  fromReminderId: z.string().optional(),
  fromBubbleId: z.string().optional(),
});
// What only a promise or only a reminder takes is told by the rule it changes (change.ts, change-promise.ts).
const ChangeRegular = NewRegular.omit({ actionId: true, makes: true, fromReminderId: true, fromBubbleId: true })
  .partial()
  .extend({ text: What.optional() })
  // Fields to empty: the time, and a promise's part of the day and place.
  .extend({ remove: z.array(z.enum(["time", "partOfDay", "place"])).max(3).optional() });

// What a new repeat needs that its fields can't say one by one, with its text as it's saved; null: refused. A promise
// is what the card for a single one takes (promises/routes.ts).
function fitting(sent: z.infer<typeof NewRegular>) {
  const { makes, friendIds, text, countsAs, place, partOfDay, fromReminderId, fromBubbleId } = sent;
  if (makes === "reminder") {
    const what = What.safeParse(text);
    const promiseOnly = [countsAs, place, partOfDay, fromBubbleId].some((value) => value !== undefined);
    if (!what.success || friendIds.length > 1 || promiseOnly) return null;
    return { text: what.data, countsAs: null };
  }
  const title = Title.safeParse(text);
  if (!title.success || friendIds.length === 0 || hasDuplicates(friendIds)) return null;
  if (countsAs === undefined || !placeFits(countsAs, place ?? null) || fromReminderId !== undefined || setsBoth(sent)) return null;
  return { text: title.data, countsAs };
}
// past_day: it starts before today in your time zone.
const BadRequest = z.object({ error: z.enum(["bad_request", "past_day"]) });
const Invalid = z.object({ error: z.literal("bad_request") });
const TooLate = z.object({ error: z.enum(["too_late"]) });
const RegularId = z.object({ id: z.string() });
// The dates made so far, today to 7 days ahead.
const MadeRegular = z.object({ regular: RegularShape, dates: z.array(z.string()) });
// The skipped date's ids, for Undo.
const SkippedShape = z.object({ askToEnd: z.boolean(), bubbleId: z.string(), changeId: z.string() });

// Repeats (specs/016-repeats, plan.md "Routes"). Needs your account, for your time zone; anyone else's friend is 404,
// never 403.
export function regularRoutes(regulars: RegularStore, users: UserStore, clock: () => Date) {
  return (app: FastifyInstance): void => {
    const routes = app.withTypeProvider<ZodTypeProvider>();
    const answer = (regular: Regular, today: string): z.infer<typeof MadeRegular> => ({
      regular: present(regular, today),
      dates: regular.dates.map((date) => date.day),
    });
    routes.get(
      "/v1/regulars",
      {
        schema: {
          operationId: "listRegulars",
          summary: "A friend's repeating promises and reminders",
          description:
            "The ones for this friend that still have a date to come, soonest first. recent is how a reminder's last 7 " +
            "dates went, counting only dates whose day has ended and today's once it's done; null for a promise. 404 when the friend isn't yours or is " +
            "in Recently deleted.",
          security: [{ bearerAuth: [] }],
          querystring: z.object({ friendId: z.uuid() }),
          response: { 200: z.object({ regulars: z.array(RegularShape) }), 400: Invalid, 401: Unauthorized, 404: NotFound },
        },
      },
      async (request, reply) => {
        const account = await users.find(request.userId);
        if (account === null) return reply.code(404).send({ error: "not_found" });
        const today = todayFor(account, clock()).date;
        const found = await regulars.forFriend(account.id, request.query.friendId, today);
        if (found === null) return reply.code(404).send({ error: "not_found" });
        return { regulars: found.map((regular) => present(regular, today)) };
      },
    );

    routes.post(
      "/v1/regulars",
      {
        schema: {
          operationId: "makeRegular",
          summary: "Make a repeating promise or reminder",
          description:
            "Makes one promise or reminder for each date the repeat names, up to 7 days ahead; the nightly job makes the " +
            "later ones. A promise needs 1 to 5 friends, countsAs, and text of at most 40 characters; place only with help or " +
            "meet_up. It can start today, whatever its time. A reminder has at most one friend, and no countsAs, place or partOfDay. A promise has time or partOfDay, never both. " +
            "repeat needs weekdays with every week, and monthDay with every month. A ping is some days before the date at a " +
            "clock time; remind.pings left out is one ping at time, or none without a time. Each date of a promise has its own " +
            "reminder: remind.pings left out is a one-time promise's default (an hour before, its part's own time, or 9 AM), and " +
            "remind left out is on with a time or a part of the day and off with neither. A reminder saved after today's last ping starts on its next date, and " +
            "repeat.startsOn says which. A resend with the same actionId answers the repeat " +
            "already made (200). fromReminderId is a saved reminder that becomes the first date, with everything sent here in " +
            "place of its own; today's stays today's, also after its ping. fromBubbleId is the same for a saved promise: " +
            "today's stays on today with everyone on it, and moving to a later first date costs its Kept your word. 400 past_day " +
            "when it starts before today, bad_request when it ends before its first date, or the reminder or promise is done, " +
            "over or already repeats; 404 when a friend, the reminder or the promise isn't yours, or it's deleted, or the " +
            "reminder is a promise's.",
          security: [{ bearerAuth: [] }],
          body: NewRegular,
          response: { 200: MadeRegular, 201: MadeRegular, 400: BadRequest, 401: Unauthorized, 404: NotFound },
        },
      },
      async (request, reply) => {
        const account = await users.find(request.userId);
        if (account === null) return reply.code(404).send({ error: "not_found" });
        const { actionId, friendIds, details, place, time = null, partOfDay = null, remind, fromReminderId, fromBubbleId } = request.body;
        const repeat = repeatOf(request.body.repeat);
        const fits = fitting(request.body);
        if (repeat === null || fits === null) return reply.code(400).send({ error: "bad_request" });
        const now = clock();
        const made = await regulars.make(account, now, {
          actionId,
          ...fits,
          friendIds,
          details: details ?? "",
          place: place ?? null,
          repeat,
          partOfDay,
          remind: { time, on: remind?.on ?? (fits.countsAs === null || remindsByDefault({ time, partOfDay })), pings: remind?.pings ?? null },
          fromReminderId: fromReminderId ?? null,
          fromBubbleId: fromBubbleId ?? null,
        });
        if (made.status === "not_found") return reply.code(404).send({ error: "not_found" });
        if (made.status !== "made" && made.status !== "resent") return reply.code(400).send({ error: made.status });
        return reply.code(made.status === "made" ? 201 : 200).send(answer(made.regular, todayFor(account, now).date));
      },
    );

    routes.patch(
      "/v1/regulars/:id",
      {
        schema: {
          operationId: "changeRegular",
          summary: "Change a repeating promise or reminder from now on",
          description:
            "Only the fields sent change. The rule changes, and with it today's promise or reminder if it's still open and " +
            "every later one; answered ones keep what they said. An empty friendIds is Just me, for a reminder; remove empties " +
            "the time, or a promise's partOfDay or place, and sending one and removing it at once is 400. A time and a part of the day " +
            "replace each other: sending one clears the other, on every open date too, and both is 400. repeat and remind each replace " +
            "the whole one: a repeat without endsOn never ends, a remind without pings has the default ones. A new repeat makes the open dates again; one moved by hand " +
            "keeps its day, unless the repeat now ends before it. A promise's today stays as it is, with everyone on it, and its " +
            "new repeat starts tomorrow, or today when startsOn says so. Its remind is for every open date: off stops their " +
            "pings, on again brings them back, and left out its pings move with the time or part of the day (the default goes on with one and off " +
            "without), keeping a date you switched by itself as it is. Sending the same change again changes nothing more. 400 past_day when repeat.startsOn moves to before today, bad_request when the repeat has no " +
            "date from today on, or for what a promise or a reminder can't have, as in POST; 404 when it or a friend isn't " +
            "yours, everyone on it is in Recently deleted, or it has stopped.",
          security: [{ bearerAuth: [] }],
          params: RegularId,
          body: ChangeRegular,
          response: { 200: MadeRegular, 400: BadRequest, 401: Unauthorized, 404: NotFound },
        },
      },
      async (request, reply) => {
        const account = await users.find(request.userId);
        if (account === null) return reply.code(404).send({ error: "not_found" });
        const { time, partOfDay, place, remind, remove = [], ...body } = request.body;
        const repeat = body.repeat === undefined ? undefined : repeatOf(body.repeat);
        const noTime = remove.includes("time");
        const noPart = remove.includes("partOfDay");
        const noPlace = remove.includes("place");
        const sentAndRemoved =
          (noTime && time !== undefined) || (noPart && partOfDay !== undefined) || (noPlace && place !== undefined);
        if (repeat === null || sentAndRemoved || setsBoth({ time, partOfDay })) return reply.code(400).send({ error: "bad_request" });
        const now = clock();
        const changed = await regulars.change(account, now, request.params.id, {
          ...body,
          time: noTime ? null : time,
          partOfDay: noPart ? null : partOfDay,
          place: noPlace ? null : place,
          repeat,
          remind: remind === undefined ? undefined : { on: remind.on, pings: remind.pings ?? null },
        });
        if (changed.status === "not_found") return reply.code(404).send({ error: "not_found" });
        if (changed.status !== "changed") return reply.code(400).send({ error: changed.status });
        return answer(changed.regular, todayFor(account, now).date);
      },
    );

    routes.post(
      "/v1/regulars/:id/end",
      {
        schema: {
          operationId: "endRegular",
          summary: "Stop repeating",
          description:
            "Ends the repeat and deletes its reminders still open, today's and every later one; finished ones stay. Today's " +
            "is in Recently deleted, where it comes back as a reminder that doesn't repeat. A promise's dates after today " +
            "go; today's and earlier stay and still count. A later one you've answered for only some of its friends stays, " +
            "called off for the rest. Already stopped: answered as it is. 404 when it isn't yours, or everyone on it is in " +
            "Recently deleted.",
          security: [{ bearerAuth: [] }],
          params: RegularId,
          response: { 200: MadeRegular, 401: Unauthorized, 404: NotFound },
        },
      },
      async (request, reply) => {
        const account = await users.find(request.userId);
        const now = clock();
        const ended = account === null ? null : await regulars.end(account, now, request.params.id);
        if (account === null || ended === null) return reply.code(404).send({ error: "not_found" });
        return answer(ended, todayFor(account, now).date);
      },
    );

    routes.post(
      "/v1/regulars/:id/undo",
      {
        schema: {
          operationId: "undoEndRegular",
          summary: "Undo Stop repeating, from the toast",
          description:
            "Repeats again, with every promise or reminder that stopping deleted back as it was. Within 10 seconds (409 " +
            "too_late). Not stopped, or undone already: answered as it is. 404 when it isn't yours, or everyone on it is " +
            "in Recently deleted.",
          security: [{ bearerAuth: [] }],
          params: RegularId,
          response: { 200: MadeRegular, 401: Unauthorized, 404: NotFound, 409: TooLate },
        },
      },
      async (request, reply) => {
        const account = await users.find(request.userId);
        if (account === null) return reply.code(404).send({ error: "not_found" });
        const now = clock();
        const undone = await regulars.undoEnd(account, now, request.params.id);
        if (undone.status === "not_found") return reply.code(404).send({ error: "not_found" });
        if (undone.status !== "undone") return reply.code(409).send({ error: undone.status });
        return answer(undone.regular, todayFor(account, now).date);
      },
    );

    routes.post(
      "/v1/regulars/:id/skip",
      {
        schema: {
          operationId: "skipRegularDate",
          summary: "Skip one date of a repeating promise",
          description:
            "Calls off its promise on this day, free before its day, as POST /v1/bubbles/:id/call-off does; one not made yet, " +
            "such as next month's, is made as called off. askToEnd is true when this date and the one right before or after it " +
            "are both called off: ask \"Stop repeating Gym with June?\". bubbleId and changeId are what POST " +
            "/v1/bubbles/:id/undo needs. A resend with the same actionId changes nothing. 409 would_break on its day (calling it off then breaks it, which only the call-off route does), in_check_in for an " +
            "earlier day, not_open when nothing is open on it. 404 when the repeat isn't yours, is a reminder's or has " +
            "stopped, everyone on it is in Recently deleted, or it has no date on this day.",
          security: [{ bearerAuth: [] }],
          params: RegularId,
          body: z.object({ actionId: z.uuid(), day: Day }),
          response: { 200: SkippedShape, 400: Invalid, 401: Unauthorized, 404: NotFound, 409: NotNow },
        },
      },
      async (request, reply) => {
        const account = await users.find(request.userId);
        if (account === null) return reply.code(404).send({ error: "not_found" });
        const { actionId, day } = request.body;
        const skipped = await regulars.skip(account, clock(), request.params.id, actionId, day);
        if (skipped.status === "not_found") return reply.code(404).send({ error: "not_found" });
        if (skipped.status === "bad_request") return reply.code(400).send({ error: "bad_request" });
        if (skipped.status !== "skipped") return reply.code(409).send({ error: skipped.status });
        const { askToEnd, bubbleId, changeId } = skipped;
        return { askToEnd, bubbleId, changeId };
      },
    );
  };
}
