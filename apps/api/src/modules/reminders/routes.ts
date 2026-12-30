import type { FastifyInstance } from "fastify";
import type { ZodTypeProvider } from "fastify-type-provider-zod";
import { z } from "zod";
import { Unauthorized } from "../auth/plugin.js";
import { todayFor } from "../../rules/day.js";
import { tapOf } from "../../rules/late.js";
import type { UserStore } from "../me/users.js";
import { Details, madeAt, NotFound } from "../promises/routes.js";
import { Ping, ReminderShape } from "./shape.js";
import type { Reminder, ReminderStore } from "./store.js";

const ReminderId = z.object({ id: z.string() });
// WHAT: 1 to 140 characters after the spaces around it, no NUL (Postgres can't store it).
export const What = z
  .string()
  .trim()
  .min(1)
  .max(140)
  .refine((s) => !s.includes("\u0000"));
const Pings = z.array(Ping).max(20);
const NewReminder = z.object({
  // The reminder's own id, made by the app so it can be changed before the server has it (specs/020-offline). Left out:
  // the server makes one.
  id: z.uuid().optional(),
  // The app's id for this request: a resend with it answers the reminder already made.
  actionId: z.uuid(),
  // Left out: Just me.
  friendId: z.uuid().optional(),
  what: What,
  details: Details.optional(),
  happensOn: z.iso.date().optional(),
  // Left out: the default. [] with no happensOn: No day yet; [] with happensOn: that day, no ping.
  pings: Pings.optional(),
  // "Remind me instead": the just-in-time or birthday nudge it answers, Skipped with it.
  fromBubbleId: z.uuid().optional(),
  madeAt,
});
const ChangeReminder = z.object({
  // The app's id for this change: a resend with it answers the reminder as it is, and Undo names it. Left out: no Undo.
  actionId: z.uuid().optional(),
  what: What.optional(),
  details: Details.optional(),
  friendId: z.uuid().optional(),
  happensOn: z.iso.date().optional(),
  // Replaces the pings not sent yet.
  pings: Pings.optional(),
  // A promise's Remind me row: false switches it off, keeping its pings; true turns it back on.
  on: z.boolean().optional(),
  // Fields to empty: friend (Just me), happensOn (no WHEN IT HAPPENS).
  remove: z.array(z.enum(["friend", "happensOn"])).max(2).optional(),
  madeAt,
});
// past_ping: a ping not in the future; no_ping: a promise's Remind me row switched on with no ping to come.
const BadRequest = z.object({ error: z.enum(["bad_request", "past_ping", "no_ping"]) });
// The nudge it answers can't be Skipped: answered already or not on today's board (not_open), or a rhythm nudge or a
// promise (not_skippable).
// id_taken: the id sent is another reminder's.
const NotMade = z.object({ error: z.enum(["not_open", "not_skippable", "id_taken"]) });

export const present = (reminder: Reminder): z.infer<typeof ReminderShape> => reminder;

// Reminders (specs/012-reminders, plan.md "Routes"). Needs your account, for your time zone; anyone else's reminder or
// friend is 404, never 403.
export function reminderRoutes(reminders: ReminderStore, users: UserStore, clock: () => Date) {
  return (app: FastifyInstance): void => {
    const routes = app.withTypeProvider<ZodTypeProvider>();

    routes.post(
      "/v1/reminders",
      {
        schema: {
          operationId: "makeReminder",
          summary: "Make a reminder, for a friend or Just me",
          description:
            "pings left out is the default (GET /v1/reminders/default-pings for=reminder: none for happensOn alone). " +
            "pings [] with no happensOn is No day yet; with happensOn, a reminder for that day that never pings and is in " +
            "the tray from that day. Its day is happensOn, or with none its last ping's day. A resend with the same " +
            "actionId answers the reminder already made (200). 400 past_ping for a ping not in the future, bad_request " +
            "for happensOn before today. madeAt: when it was tapped, for one sent later: both are judged as of then (the day " +
            "as of now once that was more than 6 days ago), and a ping whose time has passed since is left out; 404 when the " +
            "friend isn't yours, or for a resend of one since deleted. fromBubbleId " +
            "(Remind me instead) Skips that just-in-time or birthday nudge in the same transaction; 404 when it isn't " +
            "yours, 409 not_open or not_skippable when it can't be Skipped, and then nothing is made. id: the reminder's id, " +
            "made by the app; 409 id_taken when it's another reminder's.",
          security: [{ bearerAuth: [] }],
          body: NewReminder,
          response: { 200: ReminderShape, 201: ReminderShape, 400: BadRequest, 401: Unauthorized, 404: NotFound, 409: NotMade },
        },
      },
      async (request, reply) => {
        const account = await users.find(request.userId);
        if (account === null) return reply.code(404).send({ error: "not_found" });
        const body = request.body;
        const moment = clock();
        const fromBubble = body.fromBubbleId === undefined ? null : { id: body.fromBubbleId, today: tapOf(account, body.madeAt, moment).tappedOn };
        const made = await reminders.make(account.id, account.timeZone, moment, {
          id: body.id ?? null,
          actionId: body.actionId,
          friendId: body.friendId?.toLowerCase() ?? null,
          what: body.what,
          details: body.details ?? "",
          happensOn: body.happensOn ?? null,
          pings: body.pings ?? null,
          fromBubble,
        }, tapOf({ timeZone: account.timeZone }, body.madeAt, moment));
        if (made.status === "made") return reply.code(201).send(present(made.reminder));
        if (made.status === "resent") return reply.code(200).send(present(made.reminder));
        if (made.status === "not_found") return reply.code(404).send({ error: "not_found" });
        if (made.status === "not_open" || made.status === "not_skippable" || made.status === "id_taken") return reply.code(409).send({ error: made.status });
        return reply.code(400).send({ error: made.status });
      },
    );

    routes.patch(
      "/v1/reminders/:id",
      {
        schema: {
          operationId: "changeReminder",
          summary: "Change a reminder",
          description:
            "Only the fields sent change. pings replaces the pings not sent yet. remove empties friend (Just me) or " +
            "happensOn; sending one and removing it at once is 400. Its day is worked out again: happensOn, or its " +
            "last ping's day; a day needs no ping, and its pings stay where they are (the app sends them moved with " +
            "the day). 400 past_ping, and bad_request for happensOn before today, as when making one; 404 when it " +
            "or the friend isn't yours, or " +
            "it's in Recently deleted. One date of a repeat keeps its day whatever its pings, and happensOn is 400 " +
            "bad_request. on switches a promise's Remind me row off (its pings are kept, none is " +
            "sent) or back on (400 no_ping with no ping still to come); on a reminder made by hand it's 400 bad_request. " +
            "With actionId, POST /v1/reminders/:id/undo gives back its day, happensOn and pings not sent yet (no other " +
            "field) within 10 seconds, and a resend answers it as it is, unless another change came between; on a " +
            "promise's reminder it's 400 bad_request. Without it there is no Undo. Either way the last Undo is over. madeAt: as " +
            "when making one.",
          security: [{ bearerAuth: [] }],
          params: ReminderId,
          body: ChangeReminder,
          response: { 200: ReminderShape, 400: BadRequest, 401: Unauthorized, 404: NotFound },
        },
      },
      async (request, reply) => {
        const account = await users.find(request.userId);
        if (account === null) return reply.code(404).send({ error: "not_found" });
        const { remove = [], friendId, happensOn, madeAt: tapped, ...rest } = request.body;
        const removeFriend = remove.includes("friend");
        const removeDay = remove.includes("happensOn");
        if ((removeFriend && friendId !== undefined) || (removeDay && happensOn !== undefined)) {
          return reply.code(400).send({ error: "bad_request" });
        }
        const moment = clock();
        const changed = await reminders.change(account.id, account.timeZone, moment, request.params.id, {
          ...rest,
          friendId: removeFriend ? null : friendId?.toLowerCase(),
          happensOn: removeDay ? null : happensOn,
        }, tapOf({ timeZone: account.timeZone }, tapped, moment));
        if (changed.status === "not_found") return reply.code(404).send({ error: "not_found" });
        if (changed.status === "past_ping" || changed.status === "no_ping") return reply.code(400).send({ error: changed.status });
        if (changed.status !== "changed") return reply.code(400).send({ error: "bad_request" });
        return present(changed.reminder);
      },
    );

    routes.delete(
      "/v1/reminders/:id",
      {
        schema: {
          operationId: "deleteReminder",
          summary: "Delete a reminder: it waits 30 days in Recently deleted",
          description: "It never pings while deleted. Already deleted: 204.",
          security: [{ bearerAuth: [] }],
          params: ReminderId,
          response: { 204: z.null(), 401: Unauthorized, 404: NotFound },
        },
      },
      async (request, reply) => {
        if (!(await reminders.remove(request.userId, request.params.id, clock()))) {
          return reply.code(404).send({ error: "not_found" });
        }
        return reply.code(204).send(null);
      },
    );

    routes.post(
      "/v1/reminders/:id/restore",
      {
        schema: {
          operationId: "restoreReminder",
          summary: "Bring a reminder back from Recently deleted",
          description: "Pings that came due while it was deleted aren't sent. Not deleted: answered as it is.",
          security: [{ bearerAuth: [] }],
          params: ReminderId,
          response: { 200: ReminderShape, 401: Unauthorized, 404: NotFound },
        },
      },
      async (request, reply) => {
        const account = await users.find(request.userId);
        if (account === null) return reply.code(404).send({ error: "not_found" });
        const reminder = await reminders.restore(account.id, request.params.id, todayFor(account, clock()).date);
        if (reminder === null) return reply.code(404).send({ error: "not_found" });
        return present(reminder);
      },
    );

    routes.delete(
      "/v1/recently-deleted/reminders/:id",
      {
        schema: {
          operationId: "deleteReminderNow",
          summary: "Delete now: a reminder in Recently deleted, gone for good",
          description: "404 when it isn't yours or isn't in Recently deleted.",
          security: [{ bearerAuth: [] }],
          params: ReminderId,
          response: { 204: z.null(), 401: Unauthorized, 404: NotFound },
        },
      },
      async (request, reply) => {
        if (!(await reminders.deleteNow(request.userId, request.params.id))) {
          return reply.code(404).send({ error: "not_found" });
        }
        return reply.code(204).send(null);
      },
    );
  };
}
