import type { FastifyInstance } from "fastify";
import type { ZodTypeProvider } from "fastify-type-provider-zod";
import { z } from "zod";
import { countsAsKinds, starsFor } from "../../rules/stars.js";
import { titleFits } from "../../rules/title.js";
import { addDays, boardOrder, isOnBoard } from "../../rules/today.js";
import { wordsOf, type Now } from "../../rules/words.js";
import { Unauthorized } from "../auth/plugin.js";
import { onBreakOn } from "../friends/friends.js";
import { todayIn } from "../friends/standing.js";
import type { UserStore } from "../me/users.js";
import type { BubbleStore, PersonBubble } from "./bubbles.js";

// Today and the next 6 days, the days of the strip (spec F3, Q24), all in one answer so swiping between them needs no
// request (question E). Later days belong to Coming up.
const DAYS = 7;

const BubbleShape = z.object({
  id: z.string(),
  kind: z.enum(["nudge", "promise"]),
  nudgeType: z.enum(["rhythm", "just_in_time", "birthday"]).nullable(),
  // 1 to 40 characters as a person counts them (PR #127).
  text: z.string().refine(titleFits),
  details: z.string(),
  countsAs: z.enum(countsAsKinds),
  // The kind's stars (spec F7); limits and the Kept your word bonus come later.
  stars: z.int(),
  day: z.string().nullable(),
  // Clock time, HH:MM.
  time: z.string().nullable(),
  state: z.enum(["open", "done", "skipped", "missed", "friend_cancelled", "expired"]),
  // The words on the bubble, made here in your time zone: "Promise · 6 PM", "Rhythm · due Fri".
  label: z.string(),
  // The line under the title, or null: "This, or any catch-up by Fri".
  line: z.string().nullable(),
  friend: z.object({ id: z.string(), name: z.string() }),
});
const Day = z.object({
  date: z.string(),
  // "Wed": the same three letters everywhere (spec F7 words).
  name: z.string(),
  // The day's open bubbles in order, then what was done that day (today only): the open ones are placed as given and
  // never sorted (spec F3, "Order comes from the server"). One list, so the app has one bubble type.
  bubbles: z.array(BubbleShape),
});
const Today = z.object({
  // Today first, then the next 6 days.
  days: z.array(Day),
});
const NotFound = z.object({ error: z.literal("not_found") });
const dayName = (date: string): string =>
  new Intl.DateTimeFormat("en-US", { weekday: "short", timeZone: "UTC" }).format(new Date(`${date}T00:00:00Z`));

function present(bubble: PersonBubble, now: Now): z.infer<typeof BubbleShape> {
  const { id, kind, nudgeType, text, details, countsAs, day, time, state } = bubble;
  return {
    id,
    kind,
    nudgeType,
    text,
    details,
    countsAs,
    stars: starsFor(countsAs),
    day,
    time,
    state,
    ...wordsOf(bubble, now),
    friend: { id: bubble.friend.id, name: bubble.friend.name },
  };
}

// Today (spec F3, specs/004-today "The API"). Your time zone decides today; every route needs your account
// (PUT /v1/me), so without it, 404.
export function todayRoutes(bubbles: BubbleStore, users: UserStore, clock: () => Date) {
  return (app: FastifyInstance): void => {
    app.withTypeProvider<ZodTypeProvider>().get(
      "/v1/today",
      {
        schema: {
          operationId: "getToday",
          summary: "Today and the next 6 days, in your time zone",
          description:
            "Each day's open bubbles in order: your promises, birthdays, rhythm nudges due or overdue, then Nudge's " +
            "other nudges; within each, a time before none, earliest time, then longest waiting. A later day holds " +
            "only its promises. Today also lists what you did today, after its open bubbles.",
          security: [{ bearerAuth: [] }],
          response: { 200: Today, 401: Unauthorized, 404: NotFound },
        },
      },
      async (request, reply) => {
        const account = await users.find(request.userId);
        if (account === null) return reply.code(404).send({ error: "not_found" });
        const now = todayIn(account.timeZone, clock());
        const last = addDays(now.date, DAYS - 1);
        const mine = await bubbles.forBoards(request.userId, now.date, last);
        const doneToday = boardOrder(
          mine.filter((b) => b.state === "done"),
          now.date,
        );
        const days = Array.from({ length: DAYS }, (_, i) => {
          const date = addDays(now.date, i);
          const open = boardOrder(
            mine.filter((b) => b.state === "open" && isOnBoard(b, date, now.date, onBreakOn(b.friend, now.date))),
            date,
          );
          const done = i === 0 ? doneToday : [];
          return { date, name: dayName(date), bubbles: [...open, ...done].map((b) => present(b, now)) };
        });
        return { days };
      },
    );
  };
}
