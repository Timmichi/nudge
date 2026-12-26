import type { FastifyInstance } from "fastify";
import type { ZodTypeProvider } from "fastify-type-provider-zod";
import { z } from "zod";
import { todayFor } from "../../rules/day.js";
import { countsAsKinds } from "../../rules/stars.js";
import { Unauthorized } from "../auth/plugin.js";
import type { UserStore } from "../me/users.js";
import { NotFound } from "../promises/routes.js";
import type { CheckInStore } from "./store.js";

const Day = z.iso.date();
const BadRequest = z.object({ error: z.literal("bad_request") });
const StarsSheet = z.object({
  total: z.int(),
  // This week's, Monday to Sunday, against weekLimit (400).
  week: z.int(),
  weekLimit: z.int(),
  // What each kind earns for a friend.
  values: z.object(Object.fromEntries(countsAsKinds.map((k) => [k, z.int()])) as Record<(typeof countsAsKinds)[number], z.ZodInt>),
  // Always 10: read by app builds from before every promise was for a friend; goes once none is in use.
  yourself: z.int(),
});
const StreakSheet = z.object({
  // Today counts once it's cleared, as on GET /v1/today.
  days: z.int(),
  best: z.int(),
  daysShowedUp: z.int(),
  nextMilestone: z.int(),
  month: z.array(
    z.object({
      day: Day,
      result: z.enum(["showed_up", "quiet", "missed"]),
      // On a missed day, what was left unanswered or broke.
      leftOpen: z.array(z.object({ title: z.string(), how: z.enum(["unanswered", "broken"]) })),
    }),
  ),
});
const FinishedSeen = z.object({ day: Day });
const Seen = z.object({
  days: z.int().min(0),
  // The day of the loss whose sheet the app showed, if it showed one.
  lostOn: Day.nullable(),
});

// The streak and stars sheets (specs/008-stars-streak "The API"), and what the app has shown of the streak.
export function streakRoutes(checkIns: CheckInStore, users: UserStore, clock: () => Date) {
  return (app: FastifyInstance): void => {
    const routes = app.withTypeProvider<ZodTypeProvider>();

    routes.get(
      "/v1/stars",
      {
        schema: {
          operationId: "getStars",
          summary: "Your stars this week against 400, and what each kind earns",
          security: [{ bearerAuth: [] }],
          response: { 200: StarsSheet, 401: Unauthorized, 404: NotFound },
        },
      },
      async (request, reply) => {
        const account = await users.find(request.userId);
        if (account === null) return reply.code(404).send({ error: "not_found" });
        return checkIns.stars(account, clock());
      },
    );

    routes.get(
      "/v1/streak",
      {
        schema: {
          operationId: "getStreak",
          summary: "Your streak, best, days showed up, the next milestone, and a month's settled days",
          description: "month is YYYY-MM, this month when left out. A quiet day has its own row; so has today once it counts (showed_up, " +
            "provisional like days: an Undo takes it back). A day with no row isn't settled or doesn't count yet: today, a day " +
            "still waiting in the check-in, or before you joined.",
          security: [{ bearerAuth: [] }],
          querystring: z.object({ month: z.string().regex(/^\d{4}-(0[1-9]|1[0-2])$/).optional() }),
          response: { 200: StreakSheet, 400: BadRequest, 401: Unauthorized, 404: NotFound },
        },
      },
      async (request, reply) => {
        const account = await users.find(request.userId);
        if (account === null) return reply.code(404).send({ error: "not_found" });
        const now = clock();
        const month = request.query.month ?? todayFor(account, now).date.slice(0, 7);
        return checkIns.streak(account, now, month);
      },
    );

    routes.post(
      "/v1/check-in/finished/seen",
      {
        schema: {
          operationId: "checkInFinishedSeen",
          summary: "The app has shown the finishing moment for day",
          description:
            "Ends finished on GET /v1/today for day and every earlier settled day, so a late call never hides a newer one.",
          security: [{ bearerAuth: [] }],
          body: FinishedSeen,
          response: { 204: z.null(), 400: BadRequest, 401: Unauthorized, 404: NotFound },
        },
      },
      async (request, reply) => {
        const account = await users.find(request.userId);
        if (account === null) return reply.code(404).send({ error: "not_found" });
        await checkIns.finishedSeen(account, request.body.day, clock());
        return reply.code(204).send(null);
      },
    );

    routes.post(
      "/v1/streak/seen",
      {
        schema: {
          operationId: "streakSeen",
          summary: "The app has shown this streak, and the lost sheet for lostOn",
          description:
            "Ends wentUp on GET /v1/today until the streak changes again, and clears lost only when its day is lostOn, " +
            "so a late call never clears a newer loss.",
          security: [{ bearerAuth: [] }],
          body: Seen,
          response: { 204: z.null(), 400: BadRequest, 401: Unauthorized, 404: NotFound },
        },
      },
      async (request, reply) => {
        const account = await users.find(request.userId);
        if (account === null) return reply.code(404).send({ error: "not_found" });
        await checkIns.seen(account, request.body.days, request.body.lostOn);
        return reply.code(204).send(null);
      },
    );
  };
}
