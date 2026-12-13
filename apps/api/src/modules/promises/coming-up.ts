import type { FastifyInstance } from "fastify";
import type { ZodTypeProvider } from "fastify-type-provider-zod";
import { z } from "zod";
import { addDays, boardOrder } from "../../rules/today.js";
import { onDay } from "../../rules/words.js";
import type { YourBubble } from "./read.js";
import { Unauthorized } from "../auth/plugin.js";
import { todayFor } from "../../rules/day.js";
import type { UserStore } from "../me/users.js";
import type { BubbleStore } from "../today/bubbles.js";
import { NotFound } from "./routes.js";
import { BubbleShape, present } from "./shape.js";

// Coming up lists the next 14 days, starting tomorrow (Today has today), then one line per later month.
const DAYS = 14;

// One thing on a day; reminders join as another type in F11.
const Item = z.object({ type: z.literal("promise"), promise: BubbleShape });
const Day = z.object({ date: z.string(), name: z.string(), items: z.array(Item) });
const Month = z.object({
  // YYYY-MM; name is "January", with the year only when it's 12 months or more away.
  month: z.string(),
  name: z.string(),
  count: z.int(),
  days: z.array(Day),
});
const ComingUp = z.object({ days: z.array(Day), months: z.array(Month) });

// A month's name: "January", or "January 2028" when it's 12 months or more after today's month.
function monthName(month: string, today: string): string {
  const [year = 0, number = 0] = month.split("-").map(Number);
  const [thisYear = 0, thisMonth = 0] = today.split("-").map(Number);
  const ahead = (year - thisYear) * 12 + (number - thisMonth);
  return onDay(`${month}-01`, ahead >= 12 ? { month: "long", year: "numeric" } : { month: "long" });
}

// Coming up (specs/005-promises, "Coming up"; decision 5): everything ahead in one answer, so the app filters,
// searches and opens a month with no wait. Needs your account.
export function comingUpRoutes(bubbles: BubbleStore, users: UserStore, clock: () => Date) {
  return (app: FastifyInstance): void => {
    app.withTypeProvider<ZodTypeProvider>().get(
      "/v1/coming-up",
      {
        schema: {
          operationId: "getComingUp",
          summary: "Coming up: your open promises after today",
          description:
            "The next 14 days from tomorrow, only days with something on them, then one line per later month with " +
            "something in it, holding its days. Within a day: a time before none, earliest first (12 AM to 2:59 AM last: the day ends at 3 AM), then the one made " +
            "first. Never nudges, never anything deleted, kept or called off.",
          security: [{ bearerAuth: [] }],
          response: { 200: ComingUp, 401: Unauthorized, 404: NotFound },
        },
      },
      async (request, reply) => {
        const account = await users.find(request.userId);
        if (account === null) return reply.code(404).send({ error: "not_found" });
        const now = todayFor(account, clock());
        // Each day's promises, grouped once.
        const byDay = new Map<string, YourBubble[]>();
        for (const b of await bubbles.ahead(request.userId, now.date)) {
          if (b.state === "open" && b.day !== null) byDay.set(b.day, [...(byDay.get(b.day) ?? []), b]);
        }
        const dates = [...byDay.keys()].sort();
        const dayOf = (date: string) => ({
          date,
          name: onDay(date, { weekday: "short" }),
          items: boardOrder(byDay.get(date) ?? [], date).map((b) => ({ type: "promise" as const, promise: present(b, now) })),
        });
        const last = addDays(now.date, DAYS);
        const later = dates.filter((date) => date > last);
        const months = [...new Set(later.map((date) => date.slice(0, 7)))].map((month) => {
          const days = later.filter((date) => date.startsWith(month)).map(dayOf);
          return { month, name: monthName(month, now.date), count: days.reduce((n, d) => n + d.items.length, 0), days };
        });
        return { days: dates.filter((date) => date <= last).map(dayOf), months };
      },
    );
  };
}
