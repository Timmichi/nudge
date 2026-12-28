import type { FastifyInstance } from "fastify";
import type { ZodTypeProvider } from "fastify-type-provider-zod";
import { z } from "zod";
import { partsOfDay, setsBoth } from "../../rules/part-of-day.js";
import { defaultPromisePings, defaultReminderPings } from "../../rules/reminders.js";
import { Unauthorized } from "../auth/plugin.js";
import type { UserStore } from "../me/users.js";
import { NotFound } from "../promises/routes.js";
import { Clock, Ping } from "./shape.js";

const Asked = z
  .object({
    // Which card asks: a promise's Remind me row, or the reminder card.
    for: z.enum(["promise", "reminder"]),
    // A promise's day (required for one), or the day picked on the reminder card (today if left out).
    day: z.iso.date().optional(),
    // The promise's time, or the time of a ping on the reminder card.
    time: Clock.optional(),
    // Or the promise's part of the day.
    partOfDay: z.enum(partsOfDay).optional(),
    // WHEN IT HAPPENS, on the reminder card.
    happensOn: z.iso.date().optional(),
  })
  .refine((q) => (q.for === "reminder" ? q.partOfDay === undefined : q.day !== undefined && q.happensOn === undefined && !setsBoth(q)));
const Pings = z.object({ pings: z.array(Ping) });
const BadRequest = z.object({ error: z.literal("bad_request") });

// The server's default pings, so a card shows them before saving (specs/012-reminders, plan.md "Routes"); the rule
// stays on the server, in rules/reminders.ts. Needs your account, for your time zone.
export function defaultPingsRoute(users: UserStore, clock: () => Date) {
  return (app: FastifyInstance): void => {
    app.withTypeProvider<ZodTypeProvider>().get(
      "/v1/reminders/default-pings",
      {
        schema: {
          operationId: "defaultPings",
          summary: "The default pings for a promise's Remind me row or a reminder card",
          description:
            "for promise (day required, time or partOfDay optional, never both): an hour before its time; 9 AM, 1 PM or 5 PM " +
            "for the morning, afternoon or evening; or 9 AM on its day with neither " +
            "(the row starts off then, and these are its pings once switched on); " +
            "more than 7 days ahead, 7 days before at 9 AM and on the day (9 AM, an hour before its time if " +
            "earlier, or its part's own time). Once that has passed: an hour from now with no time (with a part of the day, " +
            "only while that part lasts), at its time with one, and [] (the row starts off) when that has passed too. for reminder: a reminder pings only when it has a time, so happensOn " +
            "alone is [] (it waits in the tray on that day); with a time, day (else happensOn, else today) at time; day " +
            "alone, or nothing, 9 AM; an hour from now once that has passed. Each ping is a calendar date and clock " +
            "time in your time zone.",
          security: [{ bearerAuth: [] }],
          querystring: Asked,
          response: { 200: Pings, 400: BadRequest, 401: Unauthorized, 404: NotFound },
        },
      },
      async (request, reply) => {
        const account = await users.find(request.userId);
        if (account === null) return reply.code(404).send({ error: "not_found" });
        const { for: card, day, time, happensOn, partOfDay } = request.query;
        const now = clock();
        if (card === "reminder") return { pings: defaultReminderPings(account.timeZone, now, { day, time, happensOn }) };
        if (day === undefined) return reply.code(400).send({ error: "bad_request" });
        return { pings: defaultPromisePings(account.timeZone, now, { day, time: time ?? null, partOfDay: partOfDay ?? null }) };
      },
    );
  };
}
