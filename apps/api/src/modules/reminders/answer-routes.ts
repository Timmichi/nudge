import type { FastifyInstance } from "fastify";
import type { ZodTypeProvider } from "fastify-type-provider-zod";
import { z } from "zod";
import { todayFor } from "../../rules/day.js";
import { Unauthorized } from "../auth/plugin.js";
import type { UserStore } from "../me/users.js";
import { tapOf } from "../../rules/late.js";
import { madeAt, NotFound } from "../promises/routes.js";
import type { RegularStore } from "../regulars/store.js";
import type { ReminderAnswers } from "./answers.js";
import { present } from "./routes.js";
import { ReminderShape } from "./shape.js";

const ReminderId = z.object({ id: z.string() });
// The app's id for this answer: a resend answers it as it is, and Undo names it.
const Action = z.object({ actionId: z.uuid() });
const Done = Action.extend({
  // Done with its promise, from "Mark it done too" in app builds before a promise's pings stopped with it (Tim,
  // 2026-12-22); the app no longer sends it. A promise's reminder never lists in the tray anyway.
  withPromise: z.boolean().optional(),
});
const NewDay = Action.extend({
  // A date (Tomorrow, This weekend, Next week, worked out on the phone from the day Today shows), or left out (or null)
  // for No day yet.
  day: z.iso.date().nullish(),
  madeAt,
});
const BadRequest = z.object({ error: z.enum(["bad_request", "past_day", "past_ping", "same_rule_day"]) });
const CantUndo = z.object({ error: z.enum(["nothing_to_undo", "too_late"]) });

// The tray's answers (specs/012-reminders, spec 4 and 5): each acts at once, with Undo. Needs your account; anyone
// else's reminder is 404.
export function reminderAnswerRoutes(answers: ReminderAnswers, users: UserStore, clock: () => Date, regulars?: Pick<RegularStore, "next">) {
  return (app: FastifyInstance): void => {
    const routes = app.withTypeProvider<ZodTypeProvider>();

    routes.post(
      "/v1/reminders/:id/done",
      {
        schema: {
          operationId: "reminderDone",
          summary: "Tick a reminder: done, out of the tray, no more pings",
          description:
            "Also Done on \"Still need it?\". With a ping still to come, the app asks \"It still pings you Sat at 9 " +
            "AM\" first and sends this only for Mark it done (Keep the ping sends nothing). Undo within 10 seconds with " +
            "the same actionId. A resend: answered as it is. Already done: stays done, with its Undo. One date of a " +
            "repeat answers with `next`, the repeat's next date.",
          security: [{ bearerAuth: [] }],
          params: ReminderId,
          body: Done,
          response: { 200: ReminderShape, 400: BadRequest, 401: Unauthorized, 404: NotFound },
        },
      },
      async (request, reply) => {
        const { actionId, withPromise = false } = request.body;
        const result = await answersFor(request.userId, users, async (account) => {
          const done = await answers.done(account.id, clock(), request.params.id, actionId, withPromise);
          if (done.status === "not_found" || done.reminder.repeat === undefined) return done;
          const next = await regulars?.next(account.id, done.reminder.id, todayFor(account, clock()).date);
          return { ...done, next: next ?? undefined };
        });
        if (result.status === "not_found") return reply.code(404).send({ error: "not_found" });
        const next = "next" in result ? result.next : undefined;
        return { ...present(result.reminder), ...(next === undefined ? {} : { next }) };
      },
    );

    routes.post(
      "/v1/reminders/:id/not-done",
      {
        schema: {
          operationId: "reminderNotDone",
          summary: "Un-tick a reminder: back with the ones still to do",
          description:
            "A swipe right on a done reminder in the tray's Done section. Any time, not only within Undo's 10 seconds; " +
            "its pings still to come ring again. Undo within 10 seconds with the same actionId ticks it again. A " +
            "resend: answered as it is. Not done: stays not done.",
          security: [{ bearerAuth: [] }],
          params: ReminderId,
          body: Action,
          response: { 200: ReminderShape, 400: BadRequest, 401: Unauthorized, 404: NotFound },
        },
      },
      async (request, reply) => {
        const result = await answersFor(request.userId, users, (account) =>
          answers.notDone(account.id, clock(), request.params.id, request.body.actionId),
        );
        if (result.status === "not_found") return reply.code(404).send({ error: "not_found" });
        return present(result.reminder);
      },
    );

    routes.post(
      "/v1/reminders/:id/new-day",
      {
        schema: {
          operationId: "reminderNewDay",
          summary: "New day on \"Still need it?\": move a reminder to a day, or to No day yet",
          description:
            "With day: that day becomes its day and WHEN IT HAPPENS, and its pings, sent or not, move with it, as many " +
            "days before it as before the old day, in place of those not sent yet; one that would be in the past is " +
            "left off, and with none it waits in the tray on that day; it asks again 3 days after that day. With none: " +
            "No day yet, no pings, out of the tray, never asked again. Undo within 10 seconds with the same actionId; a " +
            "resend answers it as it is. 400 past_day for a day before today (before the day of madeAt, for one sent later). " +
            "One date of a repeat has no WHEN IT HAPPENS and " +
            "no No day yet (400 bad_request), and can't move onto another of its repeat's dates (400 same_rule_day).",
          security: [{ bearerAuth: [] }],
          params: ReminderId,
          body: NewDay,
          response: { 200: ReminderShape, 400: BadRequest, 401: Unauthorized, 404: NotFound },
        },
      },
      async (request, reply) => {
        const { actionId, day = null, madeAt: tapped } = request.body;
        const result = await answersFor(request.userId, users, (account) => {
          const now = clock();
          return answers.newDay(account.id, account.timeZone, now, request.params.id, actionId, day, tapOf({ timeZone: account.timeZone }, tapped, now).today);
        });
        if (result.status === "not_found") return reply.code(404).send({ error: "not_found" });
        if (result.status !== "answered") return reply.code(400).send({ error: result.status });
        return present(result.reminder);
      },
    );

    routes.post(
      "/v1/reminders/:id/undo",
      {
        schema: {
          operationId: "undoReminderAnswer",
          summary: "Undo a reminder's done, not done, New day or a change sent with an actionId, from the toast",
          description:
            "Puts it back as it was (done, its day, WHEN IT HAPPENS and the pings not sent yet). Within 10 seconds " +
            "(409 too_late), and only for the latest one, with no change since (409 nothing_to_undo). Already " +
            "undone: answered as it is. A delete's Undo is restore.",
          security: [{ bearerAuth: [] }],
          params: ReminderId,
          body: Action,
          response: { 200: ReminderShape, 400: BadRequest, 401: Unauthorized, 404: NotFound, 409: CantUndo },
        },
      },
      async (request, reply) => {
        const result = await answersFor(request.userId, users, (account) =>
          answers.undo(account.id, clock(), request.params.id, request.body.actionId),
        );
        if (result.status === "not_found") return reply.code(404).send({ error: "not_found" });
        if (result.status !== "answered") return reply.code(409).send({ error: result.status });
        return present(result.reminder);
      },
    );
  };
}

// Runs `answer` for your account; not found without one.
async function answersFor<T>(
  userId: string,
  users: UserStore,
  answer: (account: { id: string; timeZone: string; daysAhead?: number }) => Promise<T | { status: "not_found" }>,
): Promise<T | { status: "not_found" }> {
  const account = await users.find(userId);
  return account === null ? { status: "not_found" } : answer(account);
}
