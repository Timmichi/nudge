import type { FastifyInstance } from "fastify";
import type { ZodTypeProvider } from "fastify-type-provider-zod";
import { z } from "zod";
import { Unauthorized } from "../auth/plugin.js";
import type { UserStore } from "../me/users.js";
import { Details, NotFound } from "../promises/routes.js";
import { Ping, ReminderShape } from "./shape.js";
import type { Reminder, ReminderStore } from "./store.js";

const ReminderId = z.object({ id: z.string() });
// WHAT: 1 to 140 characters after the spaces around it, no NUL (Postgres can't store it).
const What = z
  .string()
  .trim()
  .min(1)
  .max(140)
  .refine((s) => !s.includes("\u0000"));
const Pings = z.array(Ping).max(20);
const NewReminder = z.object({
  // The app's id for this reminder: a resend with it answers the reminder already made.
  actionId: z.uuid(),
  // Left out: Just me.
  friendId: z.uuid().optional(),
  what: What,
  details: Details.optional(),
  happensOn: z.iso.date().optional(),
  // Left out: the default. [] with no happensOn: No day yet.
  pings: Pings.optional(),
});
const ChangeReminder = z.object({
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
});
// past_ping: a ping not in the future; no_ping: WHEN IT HAPPENS with no ping.
const BadRequest = z.object({ error: z.enum(["bad_request", "past_ping", "no_ping"]) });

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
            "pings left out is the default (GET /v1/reminders/default-pings for=reminder); pings [] with no happensOn " +
            "is No day yet. Its day is happensOn, or with none its last ping's day. A resend with the same actionId " +
            "answers the reminder already made (200). 400 past_ping for a ping not in the future, no_ping for " +
            "happensOn with no ping; 404 when the friend isn't yours, or for a resend of one since deleted.",
          security: [{ bearerAuth: [] }],
          body: NewReminder,
          response: { 200: ReminderShape, 201: ReminderShape, 400: BadRequest, 401: Unauthorized, 404: NotFound },
        },
      },
      async (request, reply) => {
        const account = await users.find(request.userId);
        if (account === null) return reply.code(404).send({ error: "not_found" });
        const body = request.body;
        const made = await reminders.make(account.id, account.timeZone, clock(), {
          actionId: body.actionId,
          friendId: body.friendId?.toLowerCase() ?? null,
          what: body.what,
          details: body.details ?? "",
          happensOn: body.happensOn ?? null,
          pings: body.pings ?? null,
        });
        if (made.status === "made") return reply.code(201).send(present(made.reminder));
        if (made.status === "resent") return reply.code(200).send(present(made.reminder));
        if (made.status === "not_found") return reply.code(404).send({ error: "not_found" });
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
            "last ping's day. 400 past_ping, no_ping as when making one; 404 when it or the friend isn't yours, or " +
            "it's in Recently deleted. on switches a promise's Remind me row off (its pings are kept, none is " +
            "sent) or back on (400 no_ping with no ping still to come); on a reminder made by hand it's 400 bad_request.",
          security: [{ bearerAuth: [] }],
          params: ReminderId,
          body: ChangeReminder,
          response: { 200: ReminderShape, 400: BadRequest, 401: Unauthorized, 404: NotFound },
        },
      },
      async (request, reply) => {
        const account = await users.find(request.userId);
        if (account === null) return reply.code(404).send({ error: "not_found" });
        const { remove = [], friendId, happensOn, ...rest } = request.body;
        const removeFriend = remove.includes("friend");
        const removeDay = remove.includes("happensOn");
        if ((removeFriend && friendId !== undefined) || (removeDay && happensOn !== undefined)) {
          return reply.code(400).send({ error: "bad_request" });
        }
        const changed = await reminders.change(account.id, account.timeZone, clock(), request.params.id, {
          ...rest,
          friendId: removeFriend ? null : friendId?.toLowerCase(),
          happensOn: removeDay ? null : happensOn,
        });
        if (changed.status === "not_found") return reply.code(404).send({ error: "not_found" });
        if (changed.status === "not_a_promise") return reply.code(400).send({ error: "bad_request" });
        if (changed.status !== "changed") return reply.code(400).send({ error: changed.status });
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
        const reminder = await reminders.restore(request.userId, request.params.id);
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
