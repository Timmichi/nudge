import type { FastifyInstance } from "fastify";
import type { ZodTypeProvider } from "fastify-type-provider-zod";
import { z } from "zod";
import { oneOfEachRepeat } from "../../rules/repeats.js";
import { addDays, boardOrder } from "../../rules/today.js";
import { onDay } from "../../rules/words.js";
import type { YourBubble } from "./read.js";
import { Unauthorized } from "../auth/plugin.js";
import { todayFor } from "../../rules/day.js";
import type { UserStore } from "../me/users.js";
import type { BubbleStore } from "../today/bubbles.js";
import { NotFound } from "./routes.js";
import { BubbleShape, present } from "./shape.js";
import { ReminderShape } from "../reminders/shape.js";
import type { Reminder, ReminderStore } from "../reminders/store.js";
import { present as presentRepeat, RegularShape } from "../regulars/shape.js";
import type { RegularStore } from "../regulars/store.js";

// Coming up lists the next 14 days, starting tomorrow (Today has today), then one line per later month.
const DAYS = 14;

// One thing on a day: a promise or a reminder (specs/012-reminders, spec 6). `type` is a plain string, not a fixed
// list, so an app that doesn't know a later type skips that item instead of failing the whole read.
const Item = z.object({
  type: z.string().meta({ description: '"promise" or "reminder", with the field of that name; skip any other' }),
  promise: BubbleShape.optional(),
  reminder: ReminderShape.optional(),
});
const Day = z.object({ date: z.string(), name: z.string(), items: z.array(Item) });
const Month = z.object({
  // YYYY-MM; name is "January", with the year only when it's 12 months or more away.
  month: z.string(),
  name: z.string(),
  count: z.int(),
  days: z.array(Day),
});
const ComingUp = z.object({
  days: z.array(Day),
  months: z.array(Month),
  // Reminders with No day yet, newest first (specs/012-reminders, spec 6).
  noDayYet: z.array(ReminderShape),
  // Your repeating promises and reminders that still have a date to come, each once, soonest first (specs/016-repeats,
  // 9): as GET /regulars gives a friend's, so `next` is today's date while it's still to do. Always sent, but optional
  // here so the app's Coming up fixtures keep building until it reads it (A3).
  repeating: z.array(RegularShape).optional(),
});

// A month's name: "January", or "January 2028" when it's 12 months or more after today's month.
function monthName(month: string, today: string): string {
  const [year = 0, number = 0] = month.split("-").map(Number);
  const [thisYear = 0, thisMonth = 0] = today.split("-").map(Number);
  const ahead = (year - thisYear) * 12 + (number - thisMonth);
  return onDay(`${month}-01`, ahead >= 12 ? { month: "long", year: "numeric" } : { month: "long" });
}

// Coming up (specs/005-promises, "Coming up"; decision 5): everything ahead in one answer, so the app filters,
// searches and opens a month with no wait. Needs your account.
export function comingUpRoutes(
  bubbles: BubbleStore,
  users: UserStore,
  clock: () => Date,
  reminders: Pick<ReminderStore, "comingUp">,
  regulars?: Pick<RegularStore, "toCome">,
) {
  return (app: FastifyInstance): void => {
    app.withTypeProvider<ZodTypeProvider>().get(
      "/v1/coming-up",
      {
        schema: {
          operationId: "getComingUp",
          summary: "Coming up: your open promises and reminders after today",
          description:
            "The next 14 days from tomorrow, only days with something on them, then one line per later month with " +
            "something in it, holding its days. Within a day the promises come first: a time before none, earliest first (12 AM to 2:59 AM last: the day ends at 3 AM), then the one made " +
            "first; then the reminders, by next ping. One that repeats is there once, on its next date. Never nudges, " +
            "never anything deleted, kept, done or called off. " +
            "Reminders with No day yet come in their own list. repeating is every repeat that still has a date to come, " +
            "once, by its next date (today's while it's still to do), as GET /regulars gives a friend's.",
          security: [{ bearerAuth: [] }],
          response: { 200: ComingUp, 401: Unauthorized, 404: NotFound },
        },
      },
      async (request, reply) => {
        const account = await users.find(request.userId);
        if (account === null) return reply.code(404).send({ error: "not_found" });
        const now = todayFor(account, clock());
        // Each day's promises, grouped once: a repeating one only on its next date (specs/016-repeats, 9).
        const open = (await bubbles.ahead(request.userId, now.date))
          .flatMap((b) => (b.state === "open" && b.day !== null ? [{ ...b, day: b.day }] : []))
          .sort((a, b) => (a.day < b.day ? -1 : a.day > b.day ? 1 : 0));
        const byDay = new Map<string, YourBubble[]>();
        for (const b of oneOfEachRepeat(open, (promise) => promise.regular?.id)) byDay.set(b.day, [...(byDay.get(b.day) ?? []), b]);
        // Each day's reminders, in the order they come (by next ping).
        const { ahead, noDayYet } = await reminders.comingUp(request.userId, now.date);
        const remindersOn = new Map<string, Reminder[]>();
        for (const r of ahead) if (r.day !== null) remindersOn.set(r.day, [...(remindersOn.get(r.day) ?? []), r]);
        const dates = [...new Set([...byDay.keys(), ...remindersOn.keys()])].sort();
        const dayOf = (date: string) => ({
          date,
          name: onDay(date, { weekday: "short" }),
          items: [
            ...boardOrder(byDay.get(date) ?? [], date).map((b) => ({ type: "promise", promise: present(b, now) })),
            ...(remindersOn.get(date) ?? []).map((reminder) => ({ type: "reminder", reminder })),
          ],
        });
        const last = addDays(now.date, DAYS);
        const later = dates.filter((date) => date > last);
        const months = [...new Set(later.map((date) => date.slice(0, 7)))].map((month) => {
          const days = later.filter((date) => date.startsWith(month)).map(dayOf);
          // The count is promises only: the row says "January · 2" and the header says "2 promises ahead".
          const count = days.reduce((n, d) => n + d.items.filter((item) => item.type === "promise").length, 0);
          return { month, name: monthName(month, now.date), count, days };
        });
        const repeating = (await regulars?.toCome(request.userId, now.date))?.map((regular) => presentRepeat(regular, now.date));
        return { days: dates.filter((date) => date <= last).map(dayOf), months, noDayYet, repeating };
      },
    );
  };
}
