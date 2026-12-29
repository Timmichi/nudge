import type { FastifyInstance, FastifyRequest } from "fastify";
import type { ZodTypeProvider } from "fastify-type-provider-zod";
import { z } from "zod";
import { Unauthorized } from "../auth/plugin.js";
import { clockFor } from "../../rules/checkin.js";
import { todayFor } from "../../rules/day.js";
import { tapDay, tapOf } from "../../rules/late.js";
import type { CheckInStore, Person } from "../checkin/store.js";
import type { UserStore } from "../me/users.js";
import type { BubbleStore } from "../today/bubbles.js";
import { partsOfDay, setsBoth } from "../../rules/part-of-day.js";
import { countsAsKinds } from "../../rules/stars.js";
import { BadRequest, Clock, Details, FriendIds, hasDuplicates, madeAt, NotFound, Title } from "./routes.js";
import { BubbleShape, present } from "./shape.js";
import { Day } from "../regulars/shape.js";
import { ReminderShape } from "../reminders/shape.js";

const BubbleId = z.object({ id: z.string() });
// What a catch-up renewed (specs/006-nudges).
const Renewal = {
  // Friends whose rhythm nudge it made unnecessary: it floats off, and once the done pill's Undo is gone a dark pill
  // says "Rhythm with Noah renewed · next due Dec 16". nextDueOn is null with no rhythm running (during a break).
  rhythmRenewed: z.array(z.object({ friendId: z.string(), shortName: z.string(), nextDueOn: z.string().nullable() })),
  // The first of those rhythm nudges in your own words, for "Still want to do this?"; Nudge's own just go.
  // friendId: whose rhythm nudge it was, so the app can promise it for them. Optional: an answer saved before it
  // existed is sent again as saved when a retry asks for it.
  stillWant: z.object({ bubbleId: z.string(), friendId: z.string().optional(), text: z.string() }).nullable(),
};
// What a keep paid in all, within the limits (specs/008-stars-streak "The API"): the kind's stars and the Kept your
// word bonus for every friend on it; why nothing was added when nothing was, for the pill's second line; and
// weekFull on the one that reached the week's 400. Those two are always sent, but optional here so the app's existing
// fixtures keep working until it reads them (iOS task 11).
export const PaidStars = z.object({
  kind: z.int(),
  keptYourWord: z.int(),
  noneBecause: z.enum(["friend_today", "week_full"]).nullable().optional(),
  weekFull: z.boolean().optional(),
});
// The flame after this answer when nobody is late (specs/008-stars-streak "The streak"), and wentUp when it's a number
// the app hasn't shown; null while it's paused or out (GET /v1/today says which). Always
// sent, but optional here so the app's existing fixtures keep working until it reads it (F7 iOS).
export const ClearedStreak = {
  streak: z
    .object({ days: z.int(), wentUp: z.object({ from: z.int(), to: z.int(), milestone: z.int().nullable() }).nullable() })
    .nullable()
    .optional(),
};
// The streak for an answer's reply. The answer is saved by then, so if reading the streak fails it's logged and the
// answer goes without it (null): GET /v1/today has it.
export async function streakAfter(checkIns: CheckInStore, request: FastifyRequest, person: Person, moment: Date) {
  try {
    return await checkIns.cleared(person, moment);
  } catch (error) {
    request.log.error({ err: error }, "reading the streak after an answer failed");
    return null;
  }
}

// What keeping it earned, your total now, the change, for Undo, and what it renewed.
const KeptShape = z.object({
  bubble: BubbleShape,
  stars: PaidStars,
  starTotal: z.int(),
  changeId: z.string(),
  ...Renewal,
  ...ClearedStreak,
});
// too_old: tapped more than 6 days ago (only with madeAt).
const Conflict = z.object({ error: z.enum(["not_open", "in_check_in", "too_old"]) });
// The app's id for this action (a resend with it changes nothing), and optionally only these friends' parts.
const Answer = z.object({ actionId: z.uuid(), friendIds: FriendIds.optional(), madeAt });
// day: "I did it earlier" on a late promise, today if left out.
const Done = Answer.extend({ day: z.iso.date().optional() });
const UndoIt = z.object({ changeId: z.string() });
// countsAsBroken: the app has said calling it off now breaks it (on its day).
const CallOff = Answer.extend({ countsAsBroken: z.boolean().optional() });
// askToEnd: true on the second skip in a row of a repeat, for "Stop repeating Gym with June?" (specs/016-repeats, 6);
// left out for a promise that doesn't repeat.
const CalledOffShape = z.object({ bubble: BubbleShape, changeId: z.string(), askToEnd: z.boolean().optional(), ...ClearedStreak });
export const NotNow = z.object({ error: z.enum(["not_open", "would_break", "in_check_in", "too_old"]) });
const MadeReminderShape = z.object({ bubble: BubbleShape, reminder: ReminderShape });
const TakenBackShape = z.object({ reminder: ReminderShape.nullable() });
const SomeoneCancelled = z.object({ friendId: z.string(), madeAt });
const NotThem = z.object({ error: z.enum(["not_open", "not_its_day", "no_friend", "too_old"]) });
// The new promise's own id (a resend makes one), its day and an optional time or part of the day (both is 400).
// friendIds: only those friends' parts (the check-in's Pick a new day is per friend); left out, every part.
const NewDay = z.object({
  id: z.uuid(),
  day: Day,
  time: Clock.optional(),
  partOfDay: z.enum(partsOfDay).optional(),
  friendIds: z.array(z.uuid().toLowerCase()).min(1).optional(),
  madeAt,
});
const NewDayRefused = z.object({ error: z.enum(["bad_request", "past_day", "not_missed"]) });
const NoNewDay = z.object({ error: z.enum(["nothing_to_make_up", "id_taken"]) });
const TooLate = z.object({ error: z.literal("too_late") });
// "We caught up": what you did (it sets the stars), optional words and "Anything to remember", and the day it happened
// (today if left out; up to 6 days back).
const CaughtUpBody = z.object({
  id: z.uuid(),
  countsAs: z.enum(countsAsKinds),
  text: Title.optional(),
  details: Details.optional(),
  day: z.iso.date().optional(),
  madeAt,
});
// What it earned, your total, and the change, for the done pill's Undo.
const CaughtUpShape = z.object({
  bubble: BubbleShape,
  stars: PaidStars,
  starTotal: z.int(),
  changeId: z.string(),
  ...Renewal,
  ...ClearedStreak,
});
const CaughtUpConflict = z.object({ error: z.enum(["id_taken", "too_old"]) });

// Answering a bubble (specs/005-promises, "The rules", state table). Needs your account; anyone else's bubble is 404.
// Every call is safe to repeat: a resend (the same actionId) answers what the first one did.
export function answerRoutes(bubbles: BubbleStore, users: UserStore, clock: () => Date, checkIns: CheckInStore) {
  return (app: FastifyInstance): void => {
    const routes = app.withTypeProvider<ZodTypeProvider>();

    routes.post(
      "/v1/bubbles/:id/done",
      {
        schema: {
          operationId: "keepBubble",
          summary: "Keep it: done today, on its day or early",
          description:
            "Your open answers on it (or only friendIds') become done today, each earning its stars, and each of " +
            "those friends is caught up today. A friend in friendIds who cancelled is \"I went anyway\": stars as if " +
            "for them, no catch-up. day is for a late promise you kept earlier: it's done on that day, today or up to 6 " +
            "days back and never before you made it (400 otherwise), with that day's stars, and the streak is counted again. A resend with the same " +
            "actionId changes nothing and answers the same. stars is " +
            "what this keep paid within the limits (once per friend a day, 400 a week), with " +
            "noneBecause when it added nothing and weekFull on the one that reached 400; starTotal is your total. 409 not_open when there's nothing open to keep; 409 " +
            "in_check_in for a birthday or just-in-time nudge from an earlier day. A late promise or rhythm nudge can be done. " +
            "madeAt, on every answer: when it was tapped, for one sent later. It counts for that moment's day (now when left " +
            "out or still to come); 409 too_old when that was more than 6 days ago.",
          security: [{ bearerAuth: [] }],
          params: BubbleId,
          body: Done,
          response: { 200: KeptShape, 400: BadRequest, 401: Unauthorized, 404: NotFound, 409: Conflict },
        },
      },
      async (request, reply) => {
        const account = await users.find(request.userId);
        if (account === null) return reply.code(404).send({ error: "not_found" });
        const moment = clock();
        const now = todayFor(account, moment);
        const { actionId, friendIds, day } = request.body;
        if (friendIds !== undefined && hasDuplicates(friendIds)) return reply.code(400).send({ error: "bad_request" });
        const tapped = tapDay(account, request.body.madeAt, moment);
        const result = await bubbles.done(request.userId, tapped, moment, request.params.id, actionId, friendIds, day, now.date);
        if (result.status === "not_found") return reply.code(404).send({ error: "not_found" });
        if (result.status === "bad_request" || result.status === "bad_day") return reply.code(400).send({ error: "bad_request" });
        if (result.status !== "done") return reply.code(409).send({ error: result.status });
        const { stars, starTotal, changeId, rhythmRenewed, stillWant } = result;
        const streak = await streakAfter(checkIns, request, account, moment);
        return { bubble: present(result.bubble, now), stars, starTotal, changeId, rhythmRenewed, stillWant, streak };
      },
    );

    routes.post(
      "/v1/bubbles/:id/call-off",
      {
        schema: {
          operationId: "callOffPromise",
          summary: "Call it off: free before its day, broken on it",
          description:
            "Your open answers on it: before its day cancelled, at no cost; on its day missed, a broken " +
            "promise, and only with countsAsBroken true, else 409 would_break (so a free call-off sent at 2:59 AM " +
            "that arrives after 3 AM, when its day starts, asks first). " +
            "friendIds calls off only those parts. changeId is for Undo; a resend with the same actionId changes " +
            "nothing. askToEnd, on one date of a repeat, is true when this date and the one right before or after it are " +
            "both called off before their day, and false on its day. 409 not_open when there's nothing open (kept, every friend on it cancelled) or it isn't a " +
            "promise; 409 in_check_in for a promise from an earlier day (F7).",
          security: [{ bearerAuth: [] }],
          params: BubbleId,
          body: CallOff,
          response: { 200: CalledOffShape, 400: BadRequest, 401: Unauthorized, 404: NotFound, 409: NotNow },
        },
      },
      async (request, reply) => {
        const account = await users.find(request.userId);
        if (account === null) return reply.code(404).send({ error: "not_found" });
        const moment = clock();
        const now = todayFor(account, moment);
        const { actionId, friendIds, countsAsBroken } = request.body;
        if (friendIds !== undefined && hasDuplicates(friendIds)) return reply.code(400).send({ error: "bad_request" });
        const tapped = tapDay(account, request.body.madeAt, moment);
        const result = await bubbles.callOff(
          request.userId, tapped, moment, request.params.id, actionId, countsAsBroken === true, friendIds,
        );
        if (result.status === "not_found") return reply.code(404).send({ error: "not_found" });
        if (result.status === "bad_request") return reply.code(400).send({ error: "bad_request" });
        if (result.status !== "called_off") return reply.code(409).send({ error: result.status });
        return {
          bubble: present(result.bubble, now),
          changeId: result.changeId,
          ...(result.askToEnd === null ? {} : { askToEnd: result.askToEnd }),
          streak: await streakAfter(checkIns, request, account, moment),
        };
      },
    );

    routes.post(
      "/v1/bubbles/:id/make-reminder",
      {
        schema: {
          operationId: "makeReminderInstead",
          summary: "Make it a reminder instead: called off before its day, and a reminder for the same day",
          description:
            "Before its day only: the promise is called off at no cost, and a reminder for its first friend (or Just " +
            "me) is made for its day, with its title and details, keeping its pings still to come (none with Remind " +
            "me off; then it has no ping) (specs/012-reminders, spec 8). One transaction. A resend with the same actionId answers what " +
            "the first made. 409 would_break on its day, in_check_in for an earlier day, not_open when nothing is open.",
          security: [{ bearerAuth: [] }],
          params: BubbleId,
          body: z.object({ actionId: z.uuid(), madeAt }),
          response: { 200: MadeReminderShape, 400: BadRequest, 401: Unauthorized, 404: NotFound, 409: NotNow },
        },
      },
      async (request, reply) => {
        const account = await users.find(request.userId);
        if (account === null) return reply.code(404).send({ error: "not_found" });
        const moment = clock();
        const now = todayFor(account, moment);
        const tapped = tapDay(account, request.body.madeAt, moment);
        const result = await bubbles.makeReminder(request.userId, tapped, moment, request.params.id, request.body.actionId);
        if (result.status === "not_found") return reply.code(404).send({ error: "not_found" });
        if (result.status === "bad_request") return reply.code(400).send({ error: "bad_request" });
        if (result.status !== "made") return reply.code(409).send({ error: result.status });
        return { bubble: present(result.bubble, now), reminder: result.reminder };
      },
    );

    routes.post(
      "/v1/bubbles/:id/friend-cancelled",
      {
        schema: {
          operationId: "friendCancelled",
          summary: "\"Sam cancelled\": on its day, that friend's part is off at no cost",
          description:
            "That friend's answer becomes friend_cancelled: no pip, and the bubble counts as answered. Then the app " +
            "offers \"I went anyway\" (done) or \"Pick a new day\" (new-day). Already so: answered as it is. 409 " +
            "not_its_day except on its day; 409 no_friend when that friend isn't on it or already answered; 409 " +
            "not_open on a nudge.",
          security: [{ bearerAuth: [] }],
          params: BubbleId,
          body: SomeoneCancelled,
          response: { 200: BubbleShape, 400: BadRequest, 401: Unauthorized, 404: NotFound, 409: NotThem },
        },
      },
      async (request, reply) => {
        const account = await users.find(request.userId);
        if (account === null) return reply.code(404).send({ error: "not_found" });
        const moment = clock();
        const now = todayFor(account, moment);
        const tapped = tapDay(account, request.body.madeAt, moment);
        const { friendId } = request.body;
        const result = await bubbles.friendCancelled(request.userId, tapped, moment, request.params.id, friendId, now.date);
        if (result.status === "not_found") return reply.code(404).send({ error: "not_found" });
        if (result.status !== "cancelled") return reply.code(409).send({ error: result.status });
        return present(result.bubble, now);
      },
    );

    routes.post(
      "/v1/bubbles/:id/new-day",
      {
        schema: {
          operationId: "pickNewDay",
          summary: "Pick a new day: a new promise that makes this broken or cancelled one up",
          description:
            "For the friends whose part was missed, cancelled by them or called off and isn't made up yet (each " +
            "part once), with the same words, details, kind and place; it counts as moved, so no Kept your word " +
            "bonus. Kept within 7 days, the pip comes back (F7). With friendIds, only those friends' parts; 400 " +
            "not_missed when one of them isn't such a part. The same id again: the promise already made (200). " +
            "400 past_day, or bad_request for a day with another date of its repeat or for both a time and a partOfDay; 409 nothing_to_make_up, id_taken. " +
            "madeAt: when it was tapped, for one sent later: past_day is judged as of then.",
          security: [{ bearerAuth: [] }],
          params: BubbleId,
          body: NewDay,
          response: { 200: BubbleShape, 201: BubbleShape, 400: NewDayRefused, 401: Unauthorized, 404: NotFound, 409: NoNewDay },
        },
      },
      async (request, reply) => {
        const account = await users.find(request.userId);
        if (account === null) return reply.code(404).send({ error: "not_found" });
        const moment = clock();
        const now = todayFor(account, moment);
        const { id, day, time = null, partOfDay = null } = request.body;
        if (setsBoth({ time, partOfDay })) return reply.code(400).send({ error: "bad_request" });
        const made = { id, day, time, partOfDay };
        const friends = request.body.friendIds ?? null;
        const { today } = tapOf(account, request.body.madeAt, moment);
        const result = await bubbles.newDay(request.userId, today, clockFor(account, moment), request.params.id, made, friends, moment);
        if (result.status === "new" || result.status === "again") {
          return reply.code(result.status === "new" ? 201 : 200).send(present(result.bubble, now));
        }
        if (result.status === "not_found") return reply.code(404).send({ error: "not_found" });
        if (result.status === "past_day" || result.status === "not_missed" || result.status === "bad_request") {
          return reply.code(400).send({ error: result.status });
        }
        return reply.code(409).send({ error: result.status });
      },
    );

    routes.post(
      "/v1/friends/:id/caught-up",
      {
        schema: {
          operationId: "caughtUp",
          summary: "We caught up: something you did with a friend, already done",
          description:
            "A bubble of kind caught_up, done on its day (today if day is left out, else up to 6 days back; 400 " +
            "otherwise), titled \"Caught up\" unless text is sent. It earns countsAs's stars, within the limits of the day it happened, and makes the friend's " +
            "last catch-up the later of what it was and that day. For an earlier day the streak is counted again from that " +
            "day, as if you had told Nudge then. The same id again: the one already made (200). " +
            "404 for an id that isn't one of your friends; 409 id_taken.",
          security: [{ bearerAuth: [] }],
          params: BubbleId,
          body: CaughtUpBody,
          response: { 200: CaughtUpShape, 201: CaughtUpShape, 400: BadRequest, 401: Unauthorized, 404: NotFound, 409: CaughtUpConflict },
        },
      },
      async (request, reply) => {
        const account = await users.find(request.userId);
        if (account === null) return reply.code(404).send({ error: "not_found" });
        const moment = clock();
        const now = todayFor(account, moment);
        const tapped = tapDay(account, request.body.madeAt, moment);
        const { id, countsAs, text = "Caught up", details = "", day } = request.body;
        const made = { id, countsAs, text, details, day };
        const result = await bubbles.caughtUp(request.userId, request.params.id, tapped, moment, made, now.date);
        if (result.status === "not_found") return reply.code(404).send({ error: "not_found" });
        if (result.status === "bad_day") return reply.code(400).send({ error: "bad_request" });
        if (result.status !== "new" && result.status !== "again") return reply.code(409).send({ error: result.status });
        const { stars, starTotal, changeId, rhythmRenewed, stillWant } = result;
        const streak = await streakAfter(checkIns, request, account, moment);
        const answer = { bubble: present(result.bubble, now), stars, starTotal, changeId, rhythmRenewed, stillWant, streak };
        return reply.code(result.status === "new" ? 201 : 200).send(answer);
      },
    );

    routes.post(
      "/v1/bubbles/:id/undo",
      {
        schema: {
          operationId: "undoChange",
          summary: "Undo a move, call-off, done, Skip or a nudge's promise, from the toast",
          description:
            "Puts it back as it was: a move's day (and with it the Kept your word bonus), a call-off's, done's or Skip's " +
            "answers and catch-ups, a promised nudge back to the same nudge. Works for about 10 s and only " +
            "on the bubble's latest change (409 too_late). Already undone: answered as it is.",
          security: [{ bearerAuth: [] }],
          params: BubbleId,
          body: UndoIt,
          response: { 200: BubbleShape, 400: BadRequest, 401: Unauthorized, 404: NotFound, 409: TooLate },
        },
      },
      async (request, reply) => {
        const account = await users.find(request.userId);
        if (account === null) return reply.code(404).send({ error: "not_found" });
        const moment = clock();
        const result = await bubbles.undo(request.userId, moment, request.params.id, request.body.changeId);
        if (result.status === "not_found") return reply.code(404).send({ error: "not_found" });
        if (result.status === "too_late") return reply.code(409).send({ error: "too_late" });
        // The Undo is saved by then, so this failing costs a celebration too many, never the answer.
        await checkIns.fellWithUndo(account, moment).catch((error: unknown) => {
          request.log.error({ err: error }, "reading the streak after an Undo failed");
        });
        return present(result.bubble, todayFor(account, moment));
      },
    );

    routes.post(
      "/v1/bubbles/:id/take-back",
      {
        schema: {
          operationId: "takeBackPromise",
          summary: "Take back a promise just made, and bring back the reminder it replaced",
          description:
            "The promise goes to Recently deleted, on its day too, and leaves nothing in stars or the streak. reminder: the " +
            "one it was made from with fromReminderId, back as it was; null when there was none. Works for about 10 s, " +
            "and only while nothing has changed the promise (409 too_late, and nothing changes). Already taken back: " +
            "the same answer.",
          security: [{ bearerAuth: [] }],
          params: BubbleId,
          response: { 200: TakenBackShape, 401: Unauthorized, 404: NotFound, 409: TooLate },
        },
      },
      async (request, reply) => {
        const result = await bubbles.takeBack(request.userId, clock(), request.params.id);
        if (result.status === "not_found") return reply.code(404).send({ error: "not_found" });
        if (result.status === "too_late") return reply.code(409).send({ error: "too_late" });
        return { reminder: result.reminder };
      },
    );
  };
}
