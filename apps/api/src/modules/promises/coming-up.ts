import type { FastifyInstance } from "fastify";
import type { ZodTypeProvider } from "fastify-type-provider-zod";
import { z } from "zod";
import type { Ping } from "../../rules/reminders.js";
import { oneOfEachRepeat, pingsOn } from "../../rules/repeats.js";
import { addDays, boardOrder, type BoardBubble } from "../../rules/today.js";
import { onDay } from "../../rules/words.js";
import { Unauthorized } from "../auth/plugin.js";
import { todayFor } from "../../rules/day.js";
import type { UserStore } from "../me/users.js";
import type { BubbleStore } from "../today/bubbles.js";
import { NotFound } from "./routes.js";
import { BubbleShape, present } from "./shape.js";
import { ReminderShape } from "../reminders/shape.js";
import type { ReminderStore } from "../reminders/store.js";
import { nextNotMade, present as presentRepeat, RegularShape } from "../regulars/shape.js";
import type { RegularStore } from "../regulars/store.js";

// Coming up lists the next 14 days, starting tomorrow (Today has today), then one line per later month.
const DAYS = 14;

// When a promise not made yet counts as made, so it's after the day's others with its time.
const LAST = new Date("9999-12-31");

// When the first of these pings rings, to sort by; none is after any.
const soonest = (pings: Ping[]): string => pings.map(({ day, time }) => `${day} ${time}`).sort()[0] ?? "~";

// One thing on a day: a promise or a reminder (specs/012-reminders, spec 6). `type` is a plain string, not a fixed
// list, so an app that doesn't know a later type skips that item instead of failing the whole read.
const Item = z.object({
  type: z.string().meta({ description: '"promise", "reminder" or "repeat", with the field of that name; skip any other' }),
  promise: BubbleShape.optional(),
  reminder: ReminderShape.optional(),
  // A repeat whose next date isn't made yet (they're made 7 days ahead). `next` is the day it's on here.
  repeat: RegularShape.optional(),
});
type Item = z.infer<typeof Item>;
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
            "first; then the reminders, by next ping. One that repeats is there on its next date after today, " +
            "as a repeat while that date's promise or reminder isn't made yet, and on any later date you moved by itself. Never nudges, " +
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
        // The promises by day: a repeating one only on its next date, and on any you moved by itself (specs/016-repeats, 9).
        const open = (await bubbles.ahead(request.userId, now.date))
          .flatMap((b) => {
            if (b.state !== "open" || b.day === null) return [];
            return [{ ...b, day: b.day, moved: b.regular !== null && b.day !== b.regularDay }];
          })
          .sort((a, b) => (a.day < b.day ? -1 : a.day > b.day ? 1 : 0));
        const repeats = (await regulars?.toCome(request.userId, now.date)) ?? [];
        // Dates are made 7 days ahead, so a repeat's next one may not be made yet. Then the repeat itself is on that day,
        // and any date of it already made is a later one, so it's shown only if you moved it.
        const tomorrow = addDays(now.date, 1);
        const notMade = repeats.flatMap((regular) => {
          const day = nextNotMade(regular, tomorrow);
          return day === null ? [] : [{ day, regular, item: { type: "repeat", repeat: presentRepeat(regular, tomorrow) } }];
        });
        const isMade = (regularId?: string) => !notMade.some(({ regular }) => regular.id === regularId);
        const promises: (BoardBubble & { day: string; item: Item })[] = [
          ...oneOfEachRepeat(open, (promise) => promise.regular?.id, ({ moved }) => moved)
            .filter((b) => b.moved || isMade(b.regular?.id))
            .map((b) => ({ ...b, item: { type: "promise", promise: present(b, now) } })),
          ...notMade.flatMap(({ day, regular: { id, countsAs, time, partOfDay }, item }) =>
            countsAs === null ? [] : [{ id, kind: "promise" as const, nudgeType: null, day, time, partOfDay, createdAt: LAST, item }],
          ),
        ];
        // The reminders, by next ping.
        const { ahead, noDayYet } = await reminders.comingUp(request.userId, now.date);
        const rest: { day: string; ping: string; item: Item }[] = [
          ...ahead.flatMap(({ reminder, moved }) => {
            if (reminder.day === null || !(moved || isMade(reminder.repeat?.regularId))) return [];
            return [{ day: reminder.day, ping: soonest(reminder.pings.filter((p) => !p.sent)), item: { type: "reminder", reminder } }];
          }),
          ...notMade.flatMap(({ day, regular, item }) =>
            regular.countsAs === null ? [{ day, ping: soonest(pingsOn(day, regular.remind)), item }] : [],
          ),
        ].sort((a, b) => (a.ping < b.ping ? -1 : a.ping > b.ping ? 1 : 0));
        const dates = [...new Set([...promises, ...rest].map(({ day }) => day))].sort();
        const dayOf = (date: string) => {
          const here = ({ day }: { day: string }) => day === date;
          const items = [...boardOrder(promises.filter(here), date), ...rest.filter(here)].map(({ item }) => item);
          return { date, name: onDay(date, { weekday: "short" }), items };
        };
        const last = addDays(now.date, DAYS);
        const later = dates.filter((date) => date > last);
        const months = [...new Set(later.map((date) => date.slice(0, 7)))].map((month) => {
          const days = later.filter((date) => date.startsWith(month)).map(dayOf);
          // The count is promises only: the row says "January · 2" and the header says "2 promises ahead".
          const count = promises.filter(({ day }) => day > last && day.startsWith(month)).length;
          return { month, name: monthName(month, now.date), count, days };
        });
        const repeating = repeats.map((regular) => presentRepeat(regular, now.date));
        return { days: dates.filter((date) => date <= last).map(dayOf), months, noDayYet, repeating };
      },
    );
  };
}
