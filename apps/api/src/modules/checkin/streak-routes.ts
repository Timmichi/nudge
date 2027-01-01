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
  // What each kind earns for a friend. pray_for_them is always sent; optional so an app that expects it can still read
  // an answer from a server older than it.
  values: z
    .object(Object.fromEntries(countsAsKinds.map((k) => [k, z.int()])) as Record<(typeof countsAsKinds)[number], z.ZodInt>)
    .partial({ pray_for_them: true }),
  // Always 10: read by app builds from before every promise was for a friend; goes once none is in use.
  yourself: z.int(),
});
const StreakSheet = z.object({
  // As on GET /v1/today.
  days: z.int(),
  best: z.int(),
  // Every day the flame grew, ever.
  daysShowedUp: z.int(),
  nextMilestone: z.int(),
  month: z.array(
    z.object({
      day: Day,
      // grew: nobody was late. paused: someone was 1 or 2 days late. out: from the third day, or a let go, until nobody
      // was. Always sent (optional so the app's fixtures keep building), like late and outBy.
      change: z.enum(["grew", "paused", "out"]).optional(),
      // Who was late that day, longest first.
      late: z.array(z.object({ friendId: z.string(), daysLate: z.int() })).optional(),
      // On an out day, whose lateness put it out and why; friendId is null once they're deleted for good.
      outBy: z
        .object({ friendId: z.string().nullable(), why: z.enum(["far_away", "let_go", "break", "removed"]) })
        .nullable()
        .optional(),
      // Going: change in the TestFlight app's words.
      result: z.enum(["showed_up", "quiet", "missed"]),
      // Going: always empty.
      leftOpen: z.array(z.object({ title: z.string(), how: z.enum(["unanswered", "broken"]) })),
    }),
  ),
});
const FinishedSeen = z.object({ day: Day });
const Seen = z.object({
  days: z.int().min(0),
  // The day of the loss whose sheet the app showed, if it showed one; the app leaves an empty one out.
  lostOn: Day.nullish(),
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
          summary: "Your streak, best, days showed up, the next milestone, and a month of its days",
          description: "month is YYYY-MM, this month when left out. Every day from your first catch-up to today has a row. The last " +
            "6 days can still change: logging an earlier day, or an Undo, counts them again.",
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
          summary: "Going: does nothing since days stopped being cleared",
          security: [{ bearerAuth: [] }],
          body: FinishedSeen,
          response: { 204: z.null(), 400: BadRequest, 401: Unauthorized, 404: NotFound },
        },
      },
      async (request, reply) => {
        const account = await users.find(request.userId);
        if (account === null) return reply.code(404).send({ error: "not_found" });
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
        await checkIns.seen(account, request.body.days, request.body.lostOn ?? null);
        return reply.code(204).send(null);
      },
    );
  };
}
