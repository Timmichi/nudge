import type { FastifyInstance } from "fastify";
import type { ZodTypeProvider } from "fastify-type-provider-zod";
import { z } from "zod";
import { covers, notToday, promiseDays, renewsRhythm, stretchOf, type RhythmFriend } from "../../rules/rhythm.js";
import { addDays, boardOrder, daysLateOf, isOnBoard } from "../../rules/today.js";
import { backLine, birthdayWords, type Now, type PromiseChange } from "../../rules/words.js";
import { Unauthorized } from "../auth/plugin.js";
import { nudgeHidden } from "../../rules/nudges.js";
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
// F5 adds (specs/006-nudges "A bubble reads"): whose words the title is, a rhythm nudge's rerolls left, and whether
// Not today is on offer (locked on its due day). Left out where they don't apply. writtenBy is always sent, but
// optional here so the app's existing Today fixtures and readers keep working until it reads it (iOS task 12).
const TodayBubble = BubbleShape.extend({
  friend: Person.nullable(),
  writtenBy: z.enum(["nudge", "you"]).optional(),
  rerollsLeft: z.int().optional(),
  notToday: z.enum(["allowed", "locked_due_today"]).optional(),
  // True on a birthday's own nudge: the rainbow look, and no label (the server still sends "Birthday · today").
  birthdayToday: z.boolean().optional(),
  // Whose rhythm doing it renews ("↻ Renews rhythm"), with the next due day if it's done on its day; left out when none.
  renewsRhythmFor: z.array(z.object({ friendId: z.string(), nextDueOn: z.string() })).optional(),
  // On a rhythm nudge back today because a promise stopped covering it: "Back: dinner moved to Sat".
  backLine: z.string().optional(),
  // On an open promise from an earlier day, or a rhythm nudge past its due day: "1 day late".
  daysLate: z.int().optional(),
  // On a promise that covers a friend's rhythm, that friend's (open) last day it can move to and still renew it: the
  // due day, or once overdue today + 7 (rules/rhythm.ts promiseDays), so the app warns before a move past it, and
  // whether they're overdue, which picks the warning's words. Left out when another open promise with them covers too.
  friends: z.array(FriendOnShape.extend({ rhythmDueOn: z.string().optional(), rhythmOverdue: z.boolean().optional() })),
});
type Rhythms = Map<string, RhythmFriend>;
type Changes = (PromiseChange & { friendId: string })[];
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
// A row in the reminders tray (specs/012-reminders, spec 4 and 5): the reminder, and from the 3rd day after its day how
// many days late it is, for "Still need it?"; null before that.
const TrayReminder = ReminderShape.extend({ daysLate: z.int().nullable() }).meta({ id: "TrayReminder" });
const Today = z.object({
  // Whether you have any friends: with none, Today asks who you want to keep up with; with some and nothing on the
  // board, it's a quiet day.
  hasFriends: z.boolean(),
  // Today first, then the next 6 days.
  days: z.array(Day),
  // You're at the daily limit of calls to Nudge's AI (specs/006-nudges 7b): the dice say "More rerolls at 3 AM".
  rerollsPaused: z.boolean(),
  // F7 (specs/008-stars-streak "The API"): the header's streak chip and stars chip, and the check-in's "to settle" pill.
  // Always sent, but optional here so the app's existing Today fixtures keep building until it reads them (F7 iOS).
  streak: z.object({
    // Days in a row nobody was late, today counted as soon as nobody is.
    days: z.int(),
    // paused while someone is 1 or 2 days late; out from the third day, or a let go, until nobody is; none before your
    // first catch-up. Always sent (optional so the app's fixtures keep building), like outOn and late.
    flame: z.enum(["going", "paused", "out", "none"]).optional(),
    // The day it went out, while it's out.
    outOn: z.string().nullable().optional(),
    // Who is late, longest first.
    late: z.array(z.object({ friendId: z.string(), daysLate: z.int() })).optional(),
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
  // The rows waiting in the check-in, and when the soonest closes (null until the check-in has shown it).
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
const hiddenOn = (bubble: YourBubble, date: string): boolean => {
  const friend = firstFriend(bubble);
  return friend !== null && nudgeHidden(friend, bubble.nudgeType, date);
};

function presentToday(
  bubble: YourBubble,
  now: Now,
  rhythms: Rhythms,
  changes: Changes,
  coverers: Map<string, number>,
  stars: Stored[],
): z.infer<typeof TodayBubble> {
  const friend = firstFriend(bubble);
  const rhythm = bubble.kind === "nudge" && bubble.nudgeType === "rhythm" && bubble.state === "open" && bubble.dueOn != null;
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
  // Only while this promise alone keeps the rhythm: with another covering too, moving this one loses nothing.
  const due = (friendId: string): { rhythmDueOn: string; rhythmOverdue: boolean } | undefined => {
    const rhythm = rhythms.get(friendId);
    const stretch = rhythm === undefined ? null : stretchOf(rhythm, now.date);
    if (bubble.kind !== "promise" || bubble.day === null || stretch === null || !covers(stretch, bubble.day, now.date)) return undefined;
    if ((coverers.get(friendId) ?? 0) > 1) return undefined;
    return { rhythmDueOn: promiseDays(stretch, now.date).last, rhythmOverdue: now.date > stretch.dueOn };
  };
  return {
    ...shown,
    friends: shown.friends.map((f) => {
      const warning = f.state === "open" ? due(f.id) : undefined;
      return warning === undefined ? f : { ...f, ...warning };
    }),
    ...(renews.length === 0 ? {} : { renewsRhythmFor: renews }),
    ...(rhythm && bubble.dueOn != null && friend !== null
      ? backLineOf(rhythmStart(rhythms, friend.id, now.date), bubble.dueOn, now.date, changes.filter((c) => c.friendId === friend.id))
      : {}),
    ...(birthday === null || bubble.day === null ? {} : birthdayWords(birthday, bubble.day, now.date)),
    ...(late === null ? {} : { daysLate: late }),
    friend: friend === null ? null : personOf(friend),
    writtenBy: bubble.writtenBy,
    ...(bubble.rerollsLeft === null ? {} : { rerollsLeft: bubble.rerollsLeft }),
    ...(rhythm && bubble.dueOn != null
      ? { notToday: notToday(bubble.dueOn, now.date) === null ? ("locked_due_today" as const) : ("allowed" as const) }
      : {}),
  };
}

// When a friend's running stretch started, or null with no rhythm running (rhythm None, a break): then there's
// nothing for a promise to cover.
function rhythmStart(rhythms: Rhythms, friendId: string, today: string): string | null {
  const rhythm = rhythms.get(friendId);
  return rhythm === undefined ? null : (stretchOf(rhythm, today)?.start ?? null);
}

const backLineOf = (start: string | null, dueOn: string, today: string, changes: Changes): { backLine?: string } => {
  const line = start === null ? null : backLine({ start, dueOn }, today, changes);
  return line === null ? {} : { backLine: line };
};

// The rhythm nudges an open promise covers (specs/006-nudges "Covering"): one with that friend dated after the day their
// clock started and on or before the due day hides it (one from an earlier day too, until it's answered);
// once overdue, one dated today to 7 days ahead. Hidden, it stays open and needs no answer, so it never stops a day
// clearing; it comes back the moment nothing covers it.
const openPromises = (mine: YourBubble[]): YourBubble[] =>
  mine.filter((b) => b.kind === "promise" && b.state === "open" && b.day !== null);

function covered(mine: YourBubble[], rhythms: Rhythms, today: string): Set<string> {
  const promises = openPromises(mine);
  const hidden = new Set<string>();
  for (const nudge of mine) {
    const friend = firstFriend(nudge);
    const dueOn = nudge.dueOn;
    if (nudge.nudgeType !== "rhythm" || nudge.kind !== "nudge" || nudge.state !== "open" || friend === null || dueOn == null) continue;
    const start = rhythmStart(rhythms, friend.id, today);
    if (start === null) continue;
    const withThem = (p: YourBubble) => p.rows.some((r) => r.state === "open" && r.friend?.id === friend.id);
    if (promises.some((p) => p.day !== null && withThem(p) && covers({ start, dueOn }, p.day, today))) hidden.add(nudge.id);
  }
  return hidden;
}

// How many of your open promises cover each friend's rhythm (the same rule as above, from each friend's own stretch).
function coverersOf(mine: YourBubble[], rhythms: Rhythms, today: string): Map<string, number> {
  const counts = new Map<string, number>();
  for (const promise of openPromises(mine)) {
    // Each friend once per promise, however many rows name them.
    const friendIds = new Set(promise.rows.flatMap((r) => (r.state === "open" && r.friend !== null ? [r.friend.id] : [])));
    for (const friendId of friendIds) {
      const rhythm = rhythms.get(friendId);
      const stretch = rhythm === undefined ? null : stretchOf(rhythm, today);
      if (stretch === null || promise.day === null || !covers(stretch, promise.day, today)) continue;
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
  reminders: Pick<ReminderStore, "tray">,
) {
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
            "its promises and any rhythm nudge sent there with Not today, and its friends and total count both. Today also lists what you did today, after its open bubbles.",
          security: [{ bearerAuth: [] }],
          response: { 200: Today, 401: Unauthorized, 404: NotFound },
        },
      },
      async (request, reply) => {
        const account = await users.find(request.userId);
        if (account === null) return reply.code(404).send({ error: "not_found" });
        const moment = clock();
        const now = todayFor(account, moment);
        // First, so the board reads after anything due has settled (earlier days' rows leave it then).
        const summary = await checkIns.summary(account, moment);
        // One day past the strip: a promise 7 days ahead can cover an overdue rhythm nudge.
        const last = addDays(now.date, DAYS);
        const [mine, changes, hasFriends, rerollsPaused, stars, tray] = await Promise.all([
          bubbles.forBoards(request.userId, now.date, last),
          bubbles.changedToday(request.userId, now.date),
          bubbles.hasFriends(request.userId),
          // The caps count real days, never Next day's pretend ones.
          bubbles.rerollsPaused({ id: account.id, timeZone: account.timeZone }, moment),
          bubbles.starsToday(request.userId, now.date),
          // On Today's day, pretend days included, as the board is: on staging, Next day is how a reminder is let go
          // 3 days late to try "Still need it?" (tasks.md, step 9). Production has no pretend days.
          // Those ticked today by your real clock: Next day's pretend days move the tray's day, not when you ticked.
          reminders.tray(request.userId, now.date, { timeZone: account.timeZone, today: dayAt(account.timeZone, moment).date }),
        ]);
        // Done today, "I went anyway" included: a day it was done, and nobody's answer still open.
        const doneToday = boardOrder(
          mine.filter((b) => b.state !== "open" && b.doneOn === now.date),
          now.date,
        );
        const friendIds = new Set(mine.flatMap((b) => b.rows.flatMap((r) => (r.friend === null ? [] : [r.friend.id]))));
        const rhythms = await bubbles.rhythms(request.userId, [...friendIds]);
        const hidden = covered(mine, rhythms, now.date);
        const coverers = coverersOf(mine, rhythms, now.date);
        const days = Array.from({ length: DAYS }, (_, i) => {
          const date = addDays(now.date, i);
          const open = boardOrder(
            mine.filter(
              (b) => b.state === "open" && !hidden.has(b.id) && isOnBoard(b, date, now.date, hiddenOn(b, date)),
            ),
            date,
          );
          const done = i === 0 ? doneToday : [];
          // A later day's pill counts everything on its board: its promises, and a rhythm nudge you sent there with
          // Not today, the only nudge a later day's board holds (forBoards). You picked that day, so its friend's
          // photo shows there (specs/006-nudges, Tim 2026-12-22).
          const counted = i === 0 ? [...open, ...done] : open;
          return {
            date,
            name: dayName(date),
            bubbles: [...open, ...done].map((b) => presentToday(b, now, rhythms, changes, coverers, stars)),
            friends: faces(counted),
            done: done.length,
            total: counted.length,
          };
        });
        const { toSettle } = summary;
        return {
          hasFriends,
          days,
          rerollsPaused,
          streak: summary.streak,
          stars: summary.stars,
          finished: null,
          toSettle:
            toSettle === null
              ? null
              : {
                  count: toSettle.count,
                  // On the real clock: Next day's pretend days run the check-in's clock ahead (rules/checkin.ts clockFor).
                  closesAt: toSettle.closesAt === null ? null : new Date(toSettle.closesAt.getTime() - account.daysAhead * 86_400_000).toISOString(),
                },
          reminders: tray,
        };
      },
    );
  };
}
