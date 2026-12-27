import type { FastifyInstance } from "fastify";
import type { ZodTypeProvider } from "fastify-type-provider-zod";
import { z } from "zod";
import { Unauthorized } from "../auth/plugin.js";
import type { UserStore } from "../me/users.js";
import { NotFound } from "../promises/routes.js";
import { PaidStars } from "../promises/answer-routes.js";
import { countsAsKinds } from "../../rules/stars.js";
import type { Reply } from "./answer-question.js";
import { QuestionShape, shownQuestion } from "./question-shape.js";
import { checkInRowOf, type CheckInRow, type CheckInStore } from "./store.js";

const AnswerWord = z.enum(["yes", "no", "move_to_today", "skip"]);
// The new check-in's words beside the old: an answer to one of its questions.
const ReplyWord = z.enum([...AnswerWord.options, "not_yet", "cancelled", "let_go"]);
const Row = z.object({
  bubbleId: z.string(),
  // Who the row is for, as on a bubble. contactId is left out when they have none.
  friendId: z.string().nullable(),
  shortName: z.string().nullable(),
  contactId: z.string().optional(),
  title: z.string(),
  // The row's line with its friend ("Hotpot with Ingrid"; docs/copy.md, "Names in sentences"), and the question under a
  // No on a promise ("Still want to text Jeun?", "Still want hotpot with Ingrid?"). Always sent, but optional here so
  // the app's existing fixtures keep decoding.
  sentence: z.string().optional(),
  shortSentence: z.string().optional(),
  stillWant: z.string().optional(),
  kind: z.enum(["promise", "rhythm", "just_in_time", "birthday"]),
  // The day it was left open on (the day it's grouped under).
  day: z.string(),
  // False when it may be left blank: a nudge Nudge made after the day started.
  required: z.boolean(),
  // The row's two answers, in the order shown: Yes first.
  answers: z.array(AnswerWord),
});
// streakAtRisk: settling the day as missed would end the streak (never miss twice), for "Settle by 8:40 PM to keep
// your 12-day streak" rather than "Monday counts as missed at 8:40 PM"; streak is the streak's length now.
const Then = z.enum(["another_day", "friend_cancelled", "new_day", "remind_me"]);
// A row answered by tap whose day hasn't settled (specs/008-stars-streak "Each tap counts"): the sheet opened again
// shows it answered, and another tap still changes it.
const AnsweredRow = Row.extend({
  answer: AnswerWord,
  after: Then.nullable(),
  doneOn: z.string().nullable(),
  newDay: z.string().nullable(),
  changeId: z.string(),
  stars: PaidStars,
});
// What a day comes to as it stands, if nothing more is answered (specs/008-stars-streak "Finishing the check-in"): open
// while a row that needs an answer waits, else the result settling it would write (showed_up, quiet or missed), worked
// out by the settling code, so it counts what happened on Today that day too.
const Standing = z.enum(["showed_up", "quiet", "missed", "open"]);
const Day = z.object({
  day: z.string(),
  closesAt: z.iso.datetime(),
  streakAtRisk: z.boolean(),
  standing: Standing,
  streak: z.int(),
  rows: z.array(Row),
  // Its rows answered by tap; a day all answered has rows empty until it settles.
  answered: z.array(AnsweredRow),
});
// questions: what the check-in asks, oldest day first, with no closing time. Optional so the app's existing fixtures keep
// decoding. days: going once no app in use reads it.
const Waiting = z.object({ days: z.array(Day), questions: z.array(QuestionShape).optional() });
const Submit = z.object({
  // The app's id for this Submit. A resend finds the days already settled and changes nothing.
  actionId: z.uuid(),
  answers: z
    .array(
      z.object({
        bubbleId: z.string(),
        // Always sent: every row is for a friend. Optional as the installed app's client has it.
        friendId: z.string().nullish(),
        answer: AnswerWord,
        // After a No on a promise with a friend: "Did it another day" (with doneOn, one of the last 7 days, today
        // included) or "Priya cancelled" (takes the No back: no pip, the day not missed for it, her rhythm renewed).
        // Pick a new day and Remind me are their own routes, after Submit.
        after: z.enum(["another_day", "friend_cancelled"]).optional(),
        doneOn: z.iso.date().optional(),
      }),
    )
    // Every waiting row can be answered at once: 7 days of many promises with several friends each.
    .max(5000),
});
const PipLine = z.object({
  friendId: z.string(),
  from: z.int(),
  to: z.int(),
  reason: z.enum(["broken_promise", "rhythm_ran_out", "overdue", "earned", "made_up"]),
});
// Per day settled: its result, the pips that moved and the stars this Submit paid on it (a Yes counts on its row's
// day); then the streak after it.
const Settled = z.object({
  days: z.array(
    z.object({
      day: z.string(),
      // null on a day that had settled before this Submit paid stars on it (its result stands).
      result: z.enum(["showed_up", "quiet", "missed"]).nullable(),
      pips: z.array(PipLine),
      stars: PaidStars,
    }),
  ),
  streak: z.object({ days: z.int(), best: z.int(), atRisk: z.boolean() }),
});
const RowKey = z.object({ bubbleId: z.string(), friendId: z.string().nullable(), day: z.iso.date() });
// An answer to a question: yes (with countsAs for a due day, and doneOn when you did it on another of the last 6 days or
// today), not_yet, cancelled or let_go.
// Going, once no app in use sends it: one tap (specs/008-stars-streak "Each tap counts"): a row's answer, on the day it waits on. After a No on a promise:
// Did it another day (doneOn, one of the last 7 days, today included; a friend's part only), "Priya cancelled" (a
// friend's part only), Pick a new day (newDay, one of the next 7 days) or Remind me (a reminder for today).
const Tap = z.object({
  actionId: z.uuid(),
  bubbleId: z.string(),
  friendId: z.string().nullish(),
  day: z.iso.date(),
  answer: ReplyWord,
  // What you did, with a Yes to a due day.
  countsAs: z.enum(countsAsKinds).optional(),
  after: Then.optional(),
  doneOn: z.iso.date().optional(),
  newDay: z.iso.date().optional(),
});
const Tapped = z.object({
  // This answer's change.
  changeId: z.string(),
  row: RowKey.extend({ answer: ReplyWord, after: Then.nullable(), doneOn: z.string().nullable(), newDay: z.string().nullable() }),
  // What this answer paid (a Yes on its row's day; Did it another day on that day).
  stars: PaidStars,
  // Your stars now, for the stars chip.
  starsNow: z.object({ total: z.int(), week: z.int() }),
  // Other waiting rows this answer took away, such as a rhythm nudge a kept promise floated off.
  closed: z.array(RowKey),
  // Every row on its day that needs an answer has one.
  dayAnswered: z.boolean(),
  // What its day comes to as it stands now (as on GET /v1/check-in).
  standing: Standing,
});
// The body as an answer to a question, or null for one of the old check-in's words. A Yes with nothing beside it means
// the same in both.
function replyOf({ answer, after, newDay, friendId, ...rest }: z.infer<typeof Tap>): Reply | null {
  if (answer === "no" || answer === "move_to_today" || answer === "skip") return null;
  if (after !== undefined || newDay !== undefined || friendId == null) return null;
  if (answer === "yes" && rest.countsAs === undefined && rest.doneOn === undefined) return null;
  return { ...rest, friendId, answer };
}
const BadRequest = z.object({ error: z.literal("bad_request") });
const NotWaiting = z.object({ error: z.literal("not_waiting") });

const DAY_MS = 86_400_000;

// The check-in (spec F7 "Settling a day"; specs/008-stars-streak "The API"). Needs your account (PUT /v1/me).
export function checkInRoutes(checkIns: CheckInStore, users: UserStore, clock: () => Date) {
  return (app: FastifyInstance): void => {
    const routes = app.withTypeProvider<ZodTypeProvider>();

    routes.get(
      "/v1/check-in",
      {
        schema: {
          operationId: "getCheckIn",
          summary: "The days waiting for your answers, oldest first",
          description:
            "Every earlier day with something still open: its rows (one per friend on a bubble), each with its two " +
            "answers. Reading a day for the first time starts its 12 hours (never past 7 days after it ended); " +
            "closesAt is when it settles as it stands. Days whose time is up are settled before this answers.",
          security: [{ bearerAuth: [] }],
          response: { 200: Waiting, 401: Unauthorized, 404: NotFound },
        },
      },
      async (request, reply) => {
        const account = await users.find(request.userId);
        if (account === null) return reply.code(404).send({ error: "not_found" });
        const { days, streak, questions } = await checkIns.read(account, clock());
        const rowOf = (r: CheckInRow, day: string) => ({
          bubbleId: r.bubbleId,
          friendId: r.friend?.id ?? null,
          shortName: r.friend?.shortName ?? null,
          ...(r.friend?.contactId == null ? {} : { contactId: r.friend.contactId }),
          title: r.title,
          sentence: r.sentence,
          shortSentence: r.shortSentence,
          stillWant: r.stillWant,
          kind: r.kind,
          day,
          required: r.required,
          answers: r.answers,
        });
        return {
          days: days.map((d) => ({
            day: d.day,
            streakAtRisk: d.streakAtRisk,
            standing: d.standing,
            streak,
            // On the real clock: Next day's pretend days run the check-in's clock ahead (rules/checkin.ts clockFor).
            closesAt: new Date(d.closesAt.getTime() - account.daysAhead * DAY_MS).toISOString(),
            rows: d.rows.map((r) => rowOf(r, d.day)),
            answered: d.answered.map((a) => ({
              ...rowOf(checkInRowOf(a), d.day),
              answer: a.answer,
              after: a.after,
              doneOn: a.doneOn,
              newDay: a.newDay,
              changeId: a.changeId,
              stars: a.stars,
            })),
          })),
          questions: questions.map(shownQuestion),
        };
      },
    );

    routes.post(
      "/v1/check-in/answers",
      {
        schema: {
          operationId: "answerCheckIn",
          summary: "Answer one row of the check-in; it counts at once",
          description:
            "A question (questions on GET /v1/check-in) takes yes, with countsAs for a due day and doneOn when you did " +
            "it on another of the last 6 days or today; not_yet, which leaves it on Today; and for a promise cancelled, " +
            "which costs nothing, or let_go, which puts the flame out. Another answer replaces it for 6 days. The older " +
            "words, going once no app in use sends them: Yes keeps it on the row's day (stars, rhythm); No breaks a promise; Move to today puts a rhythm nudge on " +
            "today's board; Skip lets a nudge go. after follows a No on a promise: another_day with doneOn (on or " +
            "before its day it was kept; later, broken and made up by a promise kept that day), friend_cancelled, " +
            "new_day with newDay (a make-up promise that day) or remind_me (a reminder for today). Another answer for " +
            "the same row replaces this one, taking away what it made first, until its day settles. The same actionId " +
            "again answers what it did. 400 when the answer isn't one of the row's two or after doesn't fit, also a newDay " +
            "with another date of its repeat; 409 " +
            "not_waiting when its day has settled or closed, or the row isn't waiting any more: read the check-in again.",
          security: [{ bearerAuth: [] }],
          body: Tap,
          response: { 200: Tapped, 400: BadRequest, 401: Unauthorized, 404: NotFound, 409: NotWaiting },
        },
      },
      async (request, reply) => {
        const account = await users.find(request.userId);
        if (account === null) return reply.code(404).send({ error: "not_found" });
        const { answer, countsAs, ...tap } = request.body;
        const answered = replyOf(request.body);
        if (answered !== null) {
          const replied = await checkIns.reply(account, clock(), answered);
          if (replied.status === "bad_request") return reply.code(400).send({ error: "bad_request" });
          if (replied.status === "not_waiting") return reply.code(409).send({ error: "not_waiting" });
          return {
            changeId: replied.changeId,
            row: { ...replied.row, after: null, newDay: null },
            stars: replied.stars,
            starsNow: replied.starsNow,
            closed: replied.closed,
            dayAnswered: replied.dayAnswered,
            standing: replied.dayAnswered ? ("quiet" as const) : ("open" as const),
          };
        }
        if (answer === "not_yet" || answer === "cancelled" || answer === "let_go" || countsAs !== undefined) {
          return reply.code(400).send({ error: "bad_request" });
        }
        const result = await checkIns.answer(account, clock(), { ...tap, answer, friendId: tap.friendId ?? null });
        if (result.status === "bad_request") return reply.code(400).send({ error: "bad_request" });
        if (result.status === "not_waiting") return reply.code(409).send({ error: "not_waiting" });
        return {
          changeId: result.changeId,
          row: result.row,
          stars: result.stars,
          starsNow: result.starsNow,
          closed: result.closed,
          dayAnswered: result.dayAnswered,
          standing: result.standing,
        };
      },
    );

    routes.post(
      "/v1/check-in",
      {
        schema: {
          operationId: "submitCheckIn",
          summary: "Answer the waiting days and settle them (Submit; builds from before each tap counted)",
          description:
            "Every row that's required needs one of its two answers; the others may be left out and settle as they " +
            "stand. Yes counts on the row's own day (stars, rhythm); No breaks a promise; Skip lets a nudge go; Move " +
            "to today puts a rhythm nudge on today's board. A No on a promise with a friend may add after: another_day " +
            "with doneOn (on or before its day it was kept; later, broken but made up, so no pip) or friend_cancelled. " +
            "Then each day settles in date order, and the answer says what each did: its result for the streak, each " +
            "pip that moved and the stars paid; then the streak. 400 when a required row is left out, an answer isn't " +
            "one of the row's two, after doesn't fit, or a row isn't waiting. 409 not_waiting when none of it waits " +
            "any more (sent again, or its check-in closed by itself): nothing changes; read the check-in again.",
          security: [{ bearerAuth: [] }],
          body: Submit,
          response: { 200: Settled, 400: BadRequest, 401: Unauthorized, 404: NotFound, 409: NotWaiting },
        },
      },
      async (request, reply) => {
        const account = await users.find(request.userId);
        if (account === null) return reply.code(404).send({ error: "not_found" });
        const given = request.body.answers.map((g) => ({ ...g, friendId: g.friendId ?? null }));
        const result = await checkIns.submit(account, clock(), given);
        if (result.status === "bad_request") return reply.code(400).send({ error: "bad_request" });
        if (result.status === "not_waiting") return reply.code(409).send({ error: "not_waiting" });
        return {
          days: result.days.map((d) => ({
            day: d.day,
            result: d.result,
            pips: d.pips.map((p) => ({ friendId: p.friendId, from: p.from, to: p.to, reason: p.reason })),
            stars: d.stars,
          })),
          streak: { days: result.streak.days, best: result.streak.best, atRisk: result.streak.atRisk },
        };
      },
    );
  };
}
