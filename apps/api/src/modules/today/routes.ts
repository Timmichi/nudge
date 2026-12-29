import type { FastifyInstance } from "fastify";
import type { ZodTypeProvider } from "fastify-type-provider-zod";
import { z } from "zod";
import { doneFrom } from "../../rules/late.js";
import { renewsRhythm, standsIn, stretchOf, type RhythmFriend } from "../../rules/rhythm.js";
import { addDays, boardOrder, daysLateOf, isOnBoard } from "../../rules/today.js";
import { birthdayWords, type Now } from "../../rules/words.js";
import { Unauthorized } from "../auth/plugin.js";
import { isIdea, openToday } from "../nudges/due-bubble.js";
import { dayAt, todayFor } from "../../rules/day.js";
import type { UserStore } from "../me/users.js";
import type { FriendOn, YourBubble } from "../promises/read.js";
import { BubbleShape, FriendOnShape, present } from "../promises/shape.js";
import type { Stored } from "../promises/star-events.js";
import type { CheckInStore } from "../checkin/store.js";
import type { BubbleStore } from "./bubbles.js";
import { ReminderShape } from "../reminders/shape.js";
import type { ReminderStore } from "../reminders/store.js";

// Today and the next 6 days, the days of the strip (spec F3, Q24), all in one answer so swiping between them needs no
// request (question E). Later days belong to Coming up.
const DAYS = 7;

// A friend as Today names them. contactId is their iPhone contact, so the phone can show its photo (read there, never
// uploaded); left out when they have none.
const Person = z.object({ id: z.string(), name: z.string(), contactId: z.string().optional() });
// A friend in the strip, with how many of that day's bubbles are theirs.
const Face = Person.extend({ count: z.int() });

// The shared bubble (src/modules/promises/shape.ts), plus F3's single friend: the first still on it. Kept so the app builds unchanged until it reads `friends` (specs/005-promises/plan.md, step 8).
// F5 adds (specs/006-nudges "A bubble reads"): whose words the title is, and a rhythm nudge's rerolls left. Left out
// where they don't apply. writtenBy is always sent, but optional here so the app's existing Today fixtures and readers
// keep working until it reads it (iOS task 12).
const TodayBubble = BubbleShape.extend({
  friend: Person.nullable(),
  writtenBy: z.enum(["nudge", "you"]).optional(),
  rerollsLeft: z.int().optional(),
  // Going: always locked_due_today on a rhythm nudge, since Not today is gone (specs/008-stars-streak "The bubbles").
  notToday: z.enum(["allowed", "locked_due_today"]).optional(),
  // True on a birthday's own nudge: the rainbow look, and no label (the server still sends "Birthday · today").
  birthdayToday: z.boolean().optional(),
  // Whose rhythm doing it renews ("↻ Renews rhythm"), with the next due day if it's done on its day; left out when none.
  renewsRhythmFor: z.array(z.object({ friendId: z.string(), nextDueOn: z.string() })).optional(),
  // Going: never sent.
  backLine: z.string().optional(),
  // On an open promise from an earlier day, or a rhythm nudge past its due day: "1 day late".
  daysLate: z.int().optional(),
  // On a promise that's late: the first day "I did it earlier" takes, up to 6 days back and never before you made it.
  doneFrom: z.string().optional(),
  // On an open rhythm nudge, the small line under "Catch up with Leo": Nudge's idea for them, or your own words. The same
  // as its text.
  suggestion: z.string().optional(),
  // On a promise that stands in for a friend's "Catch up with Leo" (rules/rhythm.ts standsIn), that friend's due day,
  // so the app warns before a move past it. Left out when another open promise with them stands in too. Going:
  // rhythmOverdue, always false.
  friends: z.array(FriendOnShape.extend({ rhythmDueOn: z.string().optional(), rhythmOverdue: z.boolean().optional() })),
});
type Rhythms = Map<string, RhythmFriend>;
const Day = z.object({
  date: z.string(),
  // "Wed": the same three letters everywhere (spec F7 words).
  name: z.string(),
  // The day's open bubbles in order, then what was done that day (today only): the open ones are placed as given and
  // never sorted (spec F3, "Order comes from the server"). One list, so the app has one bubble type.
  bubbles: z.array(TodayBubble),
  // Who's on that day, first on the board first, with how many bubbles each: the strip's faces.
  friends: z.array(Face),
  // The strip's "done / total". An open just-in-time nudge is in neither, since you can leave it; done, it's in both.
  done: z.int(),
  total: z.int(),
  // A later day's own reminders, soonest first, for a phone with no connection that day (specs/020-offline). Left out
  // for today, whose tray is `reminders` below.
  reminders: z.array(ReminderShape).optional(),
});
// A row in the reminders tray (specs/012-reminders, spec 4 and 5): the reminder, and from the 3rd day after its day how
// many days late it is, for "Still need it?"; null before that.
const TrayReminder = ReminderShape.extend({ daysLate: z.int().nullable() }).meta({ id: "TrayReminder" });
const Today = z.object({
  // Whether you have any friends: with none, Today asks who you want to keep up with; with some and nothing on the
  // board, it's a quiet day.
  hasFriends: z.boolean(),
  // Today first, then the next 6 days.
  days: z.array(Day),
  // You're at the daily limit of calls to Nudge's AI (specs/006-nudges 7b): the dice say "More ideas at 3 AM".
  rerollsPaused: z.boolean(),
  // F7 (specs/008-stars-streak "The API"): the header's streak chip and stars chip, and the check-in's "to settle" pill.
  // Always sent, but optional here so the app's existing Today fixtures keep building until it reads them (F7 iOS).
  streak: z.object({
    // Days in a row nobody was late, today counted as soon as nobody is.
    days: z.int(),
    // paused while someone is 1 or 2 days late, or 3 and it can be or was saved; out from the third day, or a let go, until
    // nobody is; none before your first catch-up. Always sent (optional so the app's fixtures keep building), like outOn
    // and late.
    flame: z.enum(["going", "paused", "out", "none"]).optional(),
    // The day it went out, while it's out.
    outOn: z.string().nullable().optional(),
    // The number it got to before it went out, while it's out ("It got to 22 days"). Always sent, like save.
    gotTo: z.int().nullable().optional(),
    // Once a calendar month you can save it. open: today's the last day, and it's kept once everyone in late who is 3
    // days late is caught up with, or has their missed promise answered. nextOn: this month's is used, so the first of next month.
    save: z.object({ open: z.boolean(), savedToday: z.boolean(), nextOn: z.string().nullable() }).optional(),
    // Who is late, longest first, and what for: a missed due_day ends with any catch-up, a missed promise with its own
    // answer (kept, cancelled or let go) while it can still be answered. Always sent.
    late: z.array(z.object({ friendId: z.string(), daysLate: z.int(), reason: z.enum(["due_day", "promise"]).optional() })).optional(),
    // Going: flame in the TestFlight app's words. at_risk is paused, none is out; on_hold is no longer sent.
    state: z.enum(["going", "at_risk", "on_hold", "none"]),
    // Going: always false.
    monthRing: z.boolean(),
    // The number went up since the app last showed it (POST /v1/streak/seen).
    wentUp: z.object({ from: z.int(), to: z.int(), milestone: z.int().nullable() }).nullable(),
    // Going: always null.
    lost: z.object({ on: z.string(), from: z.int(), best: z.int() }).nullable(),
  }).optional(),
  // All your stars, and this week's (Monday to Sunday) against weekLimit; the chip shows "370 / 400" within 50 of it.
  // weekLimit is always sent, but optional here so the app's Today fixtures keep building.
  stars: z.object({ total: z.int(), week: z.int(), weekLimit: z.int().optional() }).optional(),
  // How many questions the check-in still asks ("2 to answer"). Always sent, but optional here so the app's Today
  // fixtures keep building.
  toAnswer: z.object({ count: z.int() }).optional(),
  // Going: toAnswer in the TestFlight app's words, null with nothing to answer. closesAt is always null.
  toSettle: z.object({ count: z.int(), closesAt: z.string().nullable() }).nullable().optional(),
  // Going: always null, since days are no longer cleared (specs/008-stars-streak). App builds that read it show nothing.
  finished: z
    .object({
      day: z.string(),
      cleared: z.boolean(),
      streak: z.object({ from: z.int(), to: z.int() }),
      pips: z.array(z.object({ friendId: z.string(), from: z.int(), to: z.int() })),
    })
    .nullable()
    .optional(),
  // Today's reminders tray, soonest first (specs/012-reminders): each from its day (or first ping's day) until ticked
  // or deleted, with No day yet ones after them every day; then those ticked today, done, soonest first, until the day ends at 3 AM. Never on the board or in its
  // counts. Always sent, but optional here so the app's existing Today fixtures
  // keep building until the tray reads it (I4).
  reminders: z.array(TrayReminder).optional(),
});
const NotFound = z.object({ error: z.literal("not_found") });
const dayName = (date: string): string =>
  new Intl.DateTimeFormat("en-US", { weekday: "short", timeZone: "UTC" }).format(new Date(`${date}T00:00:00Z`));

// Who a bubble on the board is still with: an open one, those still open (not Sam, who cancelled); a done one, those
// it was done for.
const friendsOn = (b: YourBubble): FriendOn[] =>
  b.rows.flatMap((r) => ((b.state === "open" ? r.state === "open" : r.doneOn !== null) && r.friend !== null ? [r.friend] : []));
const firstFriend = (bubble: YourBubble): FriendOn | null => friendsOn(bubble)[0] ?? null;

function presentToday(
  bubble: YourBubble,
  now: Now,
  rhythms: Rhythms,
  coverers: Map<string, number>,
  stars: Stored[],
): z.infer<typeof TodayBubble> {
  const friend = firstFriend(bubble);
  const rhythm = bubble.kind === "nudge" && bubble.nudgeType === "rhythm" && bubble.state === "open";
  // A promise made from a birthday nudge keeps its nudge type, but reads as a promise.
  const birthday = bubble.kind === "nudge" && bubble.nudgeType === "birthday" ? (friend?.birthday ?? null) : null;
  const shown = present(bubble, now, stars);
  const late = bubble.state === "open" ? daysLateOf(bubble, now.date) : null;
  // Only an open bubble still has something to renew.
  const renews = (bubble.state === "open" ? friendsOn(bubble) : []).flatMap((f) => {
    const rhythm = rhythms.get(f.id);
    const next = rhythm === undefined ? null : renewsRhythm(rhythm, bubble, now.date);
    return next === null ? [] : [{ friendId: f.id, nextDueOn: next.nextDueOn }];
  });
  // Only while this promise alone stands in: with another, moving this one loses nothing.
  const due = (friendId: string): { rhythmDueOn: string; rhythmOverdue: boolean } | undefined => {
    const rhythm = rhythms.get(friendId);
    const stretch = rhythm === undefined ? null : stretchOf(rhythm, now.date);
    if (bubble.kind !== "promise" || bubble.day === null || stretch === null || !standsIn(stretch.dueOn, bubble.day, now.date)) return undefined;
    if ((coverers.get(friendId) ?? 0) > 1) return undefined;
    return { rhythmDueOn: stretch.dueOn, rhythmOverdue: false };
  };
  return {
    ...shown,
    friends: shown.friends.map((f) => {
      const warning = f.state === "open" ? due(f.id) : undefined;
      return warning === undefined ? f : { ...f, ...warning };
    }),
    ...(renews.length === 0 ? {} : { renewsRhythmFor: renews }),
    ...(birthday === null || bubble.day === null ? {} : birthdayWords(birthday, bubble.day, now.date)),
    ...(late === null ? {} : { daysLate: late }),
    ...(late === null || bubble.kind !== "promise" || bubble.day === null
      ? {}
      : { doneFrom: doneFrom({ day: bubble.day, promisedOn: bubble.rows.flatMap((r) => (r.state === "open" ? [r.promisedOn] : [])) }, now.date) }),
    friend: friend === null ? null : personOf(friend),
    writtenBy: bubble.writtenBy,
    ...(bubble.rerollsLeft === null ? {} : { rerollsLeft: bubble.rerollsLeft }),
    ...(rhythm ? { suggestion: bubble.text, notToday: "locked_due_today" as const } : {}),
  };
}

// How many of your open promises stand in for each friend's "Catch up with Leo".
function coverersOf(mine: YourBubble[], rhythms: Rhythms, today: string): Map<string, number> {
  const counts = new Map<string, number>();
  for (const promise of mine) {
    if (promise.kind !== "promise" || promise.state !== "open" || promise.day === null) continue;
    // Each friend once per promise, however many rows name them.
    const friendIds = new Set(promise.rows.flatMap((r) => (r.state === "open" && r.friend !== null ? [r.friend.id] : [])));
    for (const friendId of friendIds) {
      const rhythm = rhythms.get(friendId);
      const stretch = rhythm === undefined ? null : stretchOf(rhythm, today);
      if (stretch === null || !standsIn(stretch.dueOn, promise.day, today)) continue;
      counts.set(friendId, (counts.get(friendId) ?? 0) + 1);
    }
  }
  return counts;
}

// contactId only when they have one: the answer leaves it out rather than sending null.
function personOf({ id, shortName, contactId }: FriendOn): z.infer<typeof Person> {
  return contactId === null ? { id, name: shortName } : { id, name: shortName, contactId };
}

// Each friend once, in the order given, with how many of the bubbles are theirs.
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
export function todayRoutes(
  bubbles: BubbleStore,
  users: UserStore,
  clock: () => Date,
  checkIns: CheckInStore,
  reminders: Pick<ReminderStore, "tray" | "trayAhead">,
) {
  return (app: FastifyInstance): void => {
    app.withTypeProvider<ZodTypeProvider>().get(
      "/v1/today",
      {
        schema: {
          operationId: "getToday",
          summary: "Today and the next 6 days, in your time zone",
          description:
            "Each day's open bubbles in order: your promises, birthdays, rhythm nudges, then Nudge's " +
            "other nudges; within each, a time before none, earliest time (12 AM to 2:59 AM last: the day ends at 3 AM), then longest waiting. A later day holds " +
            "its promises. A rhythm nudge comes on its due day, unless a promise with that friend for that day " +
            "stands in for it, and stays until something is done for them; what Nudge says about them is its suggestion. Today also lists what you did today, after its open bubbles.",
          security: [{ bearerAuth: [] }],
          response: { 200: Today, 401: Unauthorized, 404: NotFound },
        },
      },
      async (request, reply) => {
        const account = await users.find(request.userId);
        if (account === null) return reply.code(404).send({ error: "not_found" });
        const moment = clock();
        const now = todayFor(account, moment);
        // First, so the board reads after the days that have passed have settled.
        const summary = await checkIns.summary(account, moment);
        const last = addDays(now.date, DAYS - 1);
        const [mine, hasFriends, rerollsPaused, stars, tray, ahead] = await Promise.all([
          bubbles.forBoards(request.userId, now.date, last),
          bubbles.hasFriends(request.userId),
          // The caps count real days, never Next day's pretend ones.
          bubbles.rerollsPaused({ id: account.id, timeZone: account.timeZone }, moment),
          bubbles.starsToday(request.userId, now.date),
          // On Today's day, pretend days included, as the board is: on staging, Next day is how a reminder is let go
          // 3 days late to try "Still need it?" (tasks.md, step 9). Production has no pretend days.
          // Those ticked today by your real clock: Next day's pretend days move the tray's day, not when you ticked.
          reminders.tray(request.userId, now.date, { timeZone: account.timeZone, today: dayAt(account.timeZone, moment).date }),
          reminders.trayAhead(request.userId, Array.from({ length: DAYS - 1 }, (_, i) => addDays(now.date, i + 1))),
        ]);
        // Done today, "I went anyway" included: a day it was done, and nobody's answer still open.
        const doneToday = boardOrder(
          mine.filter((b) => b.state !== "open" && b.doneOn === now.date),
          now.date,
        );
        const friendIds = new Set(mine.flatMap((b) => b.rows.flatMap((r) => (r.friend === null ? [] : [r.friend.id]))));
        const rhythms = await bubbles.rhythms(request.userId, [...friendIds]);
        const coverers = coverersOf(mine, rhythms, now.date);
        const days = Array.from({ length: DAYS }, (_, i) => {
          const date = addDays(now.date, i);
          const open = boardOrder(
            i === 0 ? openToday(mine, now.date) : mine.filter((b) => b.state === "open" && isOnBoard(b, date, now.date, false)),
            date,
          );
          const done = i === 0 ? doneToday : [];
          const shown = [...open, ...done];
          // A just-in-time nudge is optional, so it joins the count only once it's done or promised (specs/004-today, flow 2).
          const optional = open.filter(isIdea);
          return {
            date,
            name: dayName(date),
            bubbles: shown.map((b) => presentToday(b, now, rhythms, coverers, stars)),
            friends: faces(shown),
            done: done.length,
            total: shown.length - optional.length,
            ...(i === 0 ? {} : { reminders: ahead[i - 1] }),
          };
        });
        const { toAnswer } = summary;
        return {
          hasFriends,
          days,
          rerollsPaused,
          streak: summary.streak,
          stars: summary.stars,
          finished: null,
          toAnswer,
          toSettle: toAnswer.count === 0 ? null : { ...toAnswer, closesAt: null },
          reminders: tray,
        };
      },
    );
  };
}
