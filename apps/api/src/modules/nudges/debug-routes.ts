import type { FastifyInstance } from "fastify";
import type { ZodTypeProvider } from "fastify-type-provider-zod";
import { z } from "zod";
import { todayFor } from "../../rules/day.js";
import { countsAsKinds } from "../../rules/stars.js";
import { Unauthorized } from "../auth/plugin.js";
import type { UserStore } from "../me/users.js";
import type { MadeNudge, NudgeMaker } from "./night.js";
import type { PretendDays } from "./pretend-days.js";
import type { CheckInStore } from "../checkin/store.js";

// Staging and the Mac only (specs/006-nudges "The API"): run tonight's job now, step a day ahead, start over.
// Registered only when APP_ENV says staging or local, so production answers 404: the server's own setting, never
// anything the app sends.

const Made = z.object({
  bubbleId: z.string(),
  friendId: z.string(),
  nudgeType: z.enum(["rhythm", "birthday", "just_in_time"]),
  text: z.string(),
  countsAs: z.enum(countsAsKinds),
  day: z.iso.date(),
  // A rhythm nudge's due day; absent on a birthday nudge.
  dueOn: z.iso.date().optional(),
});
const RunNudges = z.object({ made: z.array(Made) });
const NewToday = z.object({ today: z.iso.date() });
const NotFound = z.object({ error: z.literal("not_found") });
const SharesBubbles = z.object({ error: z.literal("shares_bubbles") });

const present = (made: MadeNudge[]): z.infer<typeof RunNudges> => ({
  made: made.map(({ dueOn, ...nudge }) => (dueOn === null ? nudge : { ...nudge, dueOn })),
});

// checkIns settles on Next day; tests of the job alone leave it out.
export function nudgeDebugRoutes(
  maker: NudgeMaker,
  days: PretendDays,
  users: UserStore,
  clock: () => Date,
  checkIns: CheckInStore | undefined,
) {
  return (app: FastifyInstance): void => {
    const routes = app.withTypeProvider<ZodTypeProvider>();

    routes.post(
      "/v1/debug/run-nudges",
      {
        schema: {
          operationId: "runNudges",
          summary: "Staging only: run tonight's nudge job for you now",
          description:
            "Makes today's nudges, as the nightly job would have; running it again makes nothing twice. 404 on " +
            "production, where the route doesn't exist.",
          security: [{ bearerAuth: [] }],
          response: { 200: RunNudges, 401: Unauthorized, 404: NotFound },
        },
      },
      async (request, reply) => {
        const account = await users.find(request.userId);
        if (account === null) return reply.code(404).send({ error: "not_found" });
        const now = clock();
        return present(await maker.prepare(account, todayFor(account, now).date, now));
      },
    );

    routes.post(
      "/v1/debug/next-day",
      {
        schema: {
          operationId: "nextDay",
          summary: "Staging only: move your Nudge a day ahead and run that night's job",
          description:
            "`days` (1 to 7, 1 if left out) steps that many days, one night at a time, exactly as that many Next " +
            "days in a row would; each settles what a day passing settles (F7), then runs the job. There's no going back a day: Start over clears your test data instead. 409 " +
            "shares_bubbles while you share a bubble with another account. 404 on production, where the route " +
            "doesn't exist.",
          querystring: z.object({ days: z.coerce.number().int().min(1).max(7).default(1) }),
          security: [{ bearerAuth: [] }],
          response: { 200: NewToday, 401: Unauthorized, 404: NotFound, 409: SharesBubbles },
        },
      },
      async (request, reply) => {
        const account = await users.find(request.userId);
        if (account === null) return reply.code(404).send({ error: "not_found" });
        if (await days.sharesBubbles(request.userId)) return reply.code(409).send({ error: "shares_bubbles" });
        // One night at a time, so +7 is seven Next days: each step is where anything a night does goes.
        let today = "";
        for (let night = 0; night < request.query.days; night++) {
          const now = clock();
          const daysAhead = await days.nextDay(request.userId, now);
          if (daysAhead === null) return reply.code(404).send({ error: "not_found" });
          today = todayFor({ ...account, daysAhead }, now).date;
          // A pretend day is 24 hours passing: the day just ended settles if nothing waits on it, and a check-in shown
          // the day before closes (F7). Before the job, so it sees the rhythm nudges settling moved to today.
          await checkIns?.settleDue({ ...account, daysAhead }, now);
          await maker.prepare({ ...account, daysAhead }, today, now);
        }
        return { today };
      },
    );

    routes.post(
      "/v1/debug/start-over",
      {
        schema: {
          operationId: "startOver",
          summary: "Staging only: clear your test data and go back to today",
          description:
            "Deletes your bubbles and their changes, clears each friend's catch-ups, rhythm changes and any break " +
            "started on a pretend day, and starts every friend's rhythm clock again today, as if you added them " +
            "today; then runs today's job. Friends, rhythms, birthdays and other breaks stay. 409 " +
            "shares_bubbles while you share a bubble with another account. 404 on production, where the route " +
            "doesn't exist.",
          security: [{ bearerAuth: [] }],
          response: { 200: NewToday, 401: Unauthorized, 404: NotFound, 409: SharesBubbles },
        },
      },
      async (request, reply) => {
        const account = await users.find(request.userId);
        if (account === null) return reply.code(404).send({ error: "not_found" });
        if (await days.sharesBubbles(request.userId)) return reply.code(409).send({ error: "shares_bubbles" });
        const now = clock();
        const real = { ...account, daysAhead: 0 };
        const today = todayFor(real, now).date;
        if (!(await days.startOver(request.userId, today))) return reply.code(404).send({ error: "not_found" });
        await maker.prepare(real, today, now);
        return { today };
      },
    );
  };
}
