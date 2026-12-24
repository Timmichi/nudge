import type { FastifyInstance } from "fastify";
import type { ZodTypeProvider } from "fastify-type-provider-zod";
import { z } from "zod";
import { todayFor } from "../../rules/day.js";
import { nextDate, previewLine, repeatWords, startingFrom } from "../../rules/repeats.js";
import { Unauthorized } from "../auth/plugin.js";
import type { UserStore } from "../me/users.js";
import { NotFound } from "../promises/routes.js";
import { Clock } from "../reminders/shape.js";
import { repeatOf, RepeatShape } from "./shape.js";

// A list in an address: one value is text, several are a list, and every number is text.
const listOf = <Item extends z.ZodType>(item: Item, most: number) =>
  z.preprocess((sent) => (typeof sent === "string" ? [sent] : sent), z.array(item).max(most)).optional();

const Asked = RepeatShape.omit({ endsOn: true }).extend({
  interval: z.coerce.number().int().min(1).max(2).optional(),
  weekdays: listOf(z.coerce.number().int().min(0).max(6), 7),
  monthDay: z.coerce.number().int().min(1).max(31).optional(),
  // The clock times it pings at on each date; left out when it doesn't ping.
  times: listOf(Clock, 20),
});
const Preview = z.object({ words: z.string(), firstDay: z.string(), line: z.string() });
const BadRequest = z.object({ error: z.literal("bad_request") });

// What the Repeats tray says under its choices, before saving (specs/016-repeats, plan.md "Routes"); the rules stay on
// the server, in rules/repeats.ts. Needs your account, for your time zone.
export function previewRoute(users: UserStore, clock: () => Date) {
  return (app: FastifyInstance): void => {
    app.withTypeProvider<ZodTypeProvider>().get(
      "/v1/repeats/preview",
      {
        schema: {
          operationId: "previewRepeat",
          summary: "What a repeat will do, in words, before it's saved",
          description:
            "words is how it reads on a card (Mon, Wed, Fri). firstDay is the first date from today on: the next one when " +
            "every time in times has passed today. line is the tray's footer (Pings at 9 AM on Mon, Wed and Fri, starting " +
            "Wed, Dec 23.), or Repeats every day, starting … with no times. weekdays is needed with every week, monthDay " +
            "with every month (else 400).",
          security: [{ bearerAuth: [] }],
          querystring: Asked,
          response: { 200: Preview, 400: BadRequest, 401: Unauthorized, 404: NotFound },
        },
      },
      async (request, reply) => {
        const account = await users.find(request.userId);
        if (account === null) return reply.code(404).send({ error: "not_found" });
        const { times = [], ...sent } = request.query;
        const asked = repeatOf(sent);
        const now = clock();
        const today = todayFor(account, now).date;
        const remind = { time: null, on: true, pings: times.map((time) => ({ daysBefore: 0, time })) };
        const repeat = asked && startingFrom(asked, remind, account.timeZone, today, now);
        const firstDay = repeat && nextDate(repeat, today);
        if (repeat === null || firstDay === null) return reply.code(400).send({ error: "bad_request" });
        return { words: repeatWords(repeat), firstDay, line: previewLine(repeat, times, firstDay) };
      },
    );
  };
}
