import type { FastifyInstance } from "fastify";
import type { ZodTypeProvider } from "fastify-type-provider-zod";
import { z } from "zod";
import { addDays, boardOrder, isOnBoard } from "../../rules/today.js";
import type { Now } from "../../rules/words.js";
import { Unauthorized } from "../auth/plugin.js";
import { onBreakOn } from "../friends/friends.js";
import { todayFor } from "../../rules/day.js";
import type { UserStore } from "../me/users.js";
import type { FriendOn, YourBubble } from "../promises/read.js";
import { BubbleShape, present } from "../promises/shape.js";
import type { BubbleStore } from "./bubbles.js";

// Today and the next 6 days, the days of the strip (spec F3, Q24), all in one answer so swiping between them needs no
// request (question E). Later days belong to Coming up.
const DAYS = 7;

// A friend as Today names them. contactId is their iPhone contact, so the phone can show its photo (read there, never
// uploaded); left out when they have none.
const Person = z.object({ id: z.string(), name: z.string(), contactId: z.string().optional() });
// A friend in the strip, with how many of that day's bubbles are theirs.
const Face = Person.extend({ count: z.int() });

// The shared bubble (src/modules/promises/shape.ts), plus F3's single friend: the first still on it, or null for a
// promise to yourself. Kept so the app builds unchanged until it reads `friends` (specs/005-promises/plan.md, step 8).
const TodayBubble = BubbleShape.extend({ friend: Person.nullable() });
const Day = z.object({
  date: z.string(),
  // "Wed": the same three letters everywhere (spec F7 words).
  name: z.string(),
  // The day's open bubbles in order, then what was done that day (today only): the open ones are placed as given and
  // never sorted (spec F3, "Order comes from the server"). One list, so the app has one bubble type.
  bubbles: z.array(TodayBubble),
  // Who's on that day, first on the board first, with how many bubbles each: the strip's faces.
  friends: z.array(Face),
  // The strip's "done / total".
  done: z.int(),
  total: z.int(),
});
const Today = z.object({
  // Whether you have any friends: with none, Today asks who you want to keep up with; with some and nothing on the
  // board, it's a quiet day.
  hasFriends: z.boolean(),
  // Today first, then the next 6 days.
  days: z.array(Day),
  // You're at the daily limit of calls to Nudge's AI (specs/006-nudges 7b): the dice say "More rerolls at 3 AM".
  rerollsPaused: z.boolean(),
});
const NotFound = z.object({ error: z.literal("not_found") });
const dayName = (date: string): string =>
  new Intl.DateTimeFormat("en-US", { weekday: "short", timeZone: "UTC" }).format(new Date(`${date}T00:00:00Z`));

// Who a bubble on the board is still with: an open one, those still open (not Sam, who cancelled); a done one, those
// it was done for.
const friendsOn = (b: YourBubble): FriendOn[] =>
  b.rows.flatMap((r) => ((b.state === "open" ? r.state === "open" : r.doneOn !== null) && r.friend !== null ? [r.friend] : []));
const firstFriend = (bubble: YourBubble): FriendOn | null => friendsOn(bubble)[0] ?? null;
const onBreak = (friend: FriendOn | null, today: string): boolean => friend !== null && onBreakOn(friend, today);

function presentToday(bubble: YourBubble, now: Now): z.infer<typeof TodayBubble> {
  const friend = firstFriend(bubble);
  return { ...present(bubble, now), friend: friend === null ? null : personOf(friend) };
}

// contactId only when they have one: the answer leaves it out rather than sending null.
function personOf({ id, shortName, contactId }: FriendOn): z.infer<typeof Person> {
  return contactId === null ? { id, name: shortName } : { id, name: shortName, contactId };
}

// Each friend once, in the order given, with how many of the bubbles are theirs. A promise to yourself adds no one.
function faces(bubbles: YourBubble[]): z.infer<typeof Face>[] {
  const byFriend = new Map<string, z.infer<typeof Face>>();
  for (const friend of bubbles.flatMap(friendsOn)) {
    const face = byFriend.get(friend.id);
    if (face === undefined) byFriend.set(friend.id, { ...personOf(friend), count: 1 });
    else face.count += 1;
  }
  return [...byFriend.values()];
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
            "other nudges; within each, a time before none, earliest time (12 AM to 2:59 AM last: the day ends at 3 AM), then longest waiting. A later day holds " +
            "its promises and any rhythm nudge sent there with Not today, which its friends and total leave out. Today also lists what you did today, after its open bubbles.",
          security: [{ bearerAuth: [] }],
          response: { 200: Today, 401: Unauthorized, 404: NotFound },
        },
      },
      async (request, reply) => {
        const account = await users.find(request.userId);
        if (account === null) return reply.code(404).send({ error: "not_found" });
        const moment = clock();
        const now = todayFor(account, moment);
        const last = addDays(now.date, DAYS - 1);
        const [mine, hasFriends, rerollsPaused] = await Promise.all([
          bubbles.forBoards(request.userId, now.date, last),
          bubbles.hasFriends(request.userId),
          // The caps count real days, never Next day's pretend ones.
          bubbles.rerollsPaused({ id: account.id, timeZone: account.timeZone }, moment),
        ]);
        // Done today, "I went anyway" included: a day it was done, and nobody's answer still open.
        const doneToday = boardOrder(
          mine.filter((b) => b.state !== "open" && b.doneOn === now.date),
          now.date,
        );
        const days = Array.from({ length: DAYS }, (_, i) => {
          const date = addDays(now.date, i);
          const open = boardOrder(
            mine.filter((b) => b.state === "open" && isOnBoard(b, date, now.date, onBreak(firstFriend(b), date))),
            date,
          );
          const done = i === 0 ? doneToday : [];
          // A later day's pill counts its promises only (specs/006-nudges): a rhythm nudge sent there with Not today
          // is on that day's board but not in the strip.
          const counted = i === 0 ? [...open, ...done] : open.filter((b) => b.kind === "promise");
          return {
            date,
            name: dayName(date),
            bubbles: [...open, ...done].map((b) => presentToday(b, now)),
            friends: faces(counted),
            done: done.length,
            total: counted.length,
          };
        });
        return { hasFriends, days, rerollsPaused };
      },
    );
  };
}
