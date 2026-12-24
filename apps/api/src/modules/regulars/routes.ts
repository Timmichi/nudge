import type { FastifyInstance } from "fastify";
import type { ZodTypeProvider } from "fastify-type-provider-zod";
import { z } from "zod";
import { todayFor } from "../../rules/day.js";
import { Unauthorized } from "../auth/plugin.js";
import type { UserStore } from "../me/users.js";
import { Details, NotFound } from "../promises/routes.js";
import { What } from "../reminders/routes.js";
import { Clock } from "../reminders/shape.js";
import { present, RegularShape, repeatOf, RepeatShape, RulePingShape } from "./shape.js";
import type { RegularStore } from "./store.js";

const NewRegular = z.object({
  // The app's id for this repeat: a resend with it answers the one already made.
  actionId: z.uuid(),
  // Reminders only, until repeating promises (specs/016-repeats, tasks S4).
  makes: z.literal("reminder"),
  // Nobody (Just me) or one friend.
  friendIds: z.array(z.uuid().toLowerCase()).max(1),
  text: What,
  details: Details.optional(),
  time: Clock.optional(),
  repeat: RepeatShape,
  // Left out: on, with the default pings.
  remind: z.object({ on: z.boolean(), pings: z.array(RulePingShape).max(20).optional() }).optional(),
});
// past_day: it starts before today in your time zone.
const BadRequest = z.object({ error: z.enum(["bad_request", "past_day"]) });
// The dates made so far, today to 7 days ahead.
const MadeRegular = z.object({ regular: RegularShape, dates: z.array(z.string()) });

// Repeats (specs/016-repeats, plan.md "Routes"). Needs your account, for your time zone; anyone else's friend is 404,
// never 403.
export function regularRoutes(regulars: RegularStore, users: UserStore, clock: () => Date) {
  return (app: FastifyInstance): void => {
    app.withTypeProvider<ZodTypeProvider>().post(
      "/v1/regulars",
      {
        schema: {
          operationId: "makeRegular",
          summary: "Make a repeating reminder",
          description:
            "Makes one reminder for each date the repeat names, up to 7 days ahead; the nightly job makes the later ones. " +
            "repeat needs weekdays with every week, and monthDay with every month. A ping is some days before the date at a " +
            "clock time; remind.pings left out is one ping at time, or none without a time. Saved after today's last ping, it " +
            "starts on its next date, and repeat.startsOn says which. A resend with the same actionId answers the repeat " +
            "already made (200). 400 past_day when it starts before today, bad_request when it ends before its first date; " +
            "404 when the friend isn't yours.",
          security: [{ bearerAuth: [] }],
          body: NewRegular,
          response: { 200: MadeRegular, 201: MadeRegular, 400: BadRequest, 401: Unauthorized, 404: NotFound },
        },
      },
      async (request, reply) => {
        const account = await users.find(request.userId);
        if (account === null) return reply.code(404).send({ error: "not_found" });
        const { actionId, friendIds, text, details, time, remind, ...body } = request.body;
        const repeat = repeatOf(body.repeat);
        if (repeat === null) return reply.code(400).send({ error: "bad_request" });
        const now = clock();
        const made = await regulars.make(account, now, {
          actionId,
          friendId: friendIds[0] ?? null,
          text,
          details: details ?? "",
          repeat,
          remind: { time: time ?? null, on: remind?.on ?? true, pings: remind?.pings ?? null },
        });
        if (made.status === "not_found") return reply.code(404).send({ error: "not_found" });
        if (made.status !== "made" && made.status !== "resent") return reply.code(400).send({ error: made.status });
        const answer = { regular: present(made.regular, todayFor(account, now).date), dates: made.regular.dates.map((date) => date.day) };
        return reply.code(made.status === "made" ? 201 : 200).send(answer);
      },
    );
  };
}
