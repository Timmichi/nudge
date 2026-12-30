import type { FastifyInstance } from "fastify";
import type { ZodTypeProvider } from "fastify-type-provider-zod";
import { z } from "zod";
import { Unauthorized } from "../auth/plugin.js";
import type { FriendStore } from "../friends/friends.js";
import { FriendShape, present as presentFriend } from "../friends/routes.js";
import { dayAt, todayFor } from "../../rules/day.js";
import { tapOf } from "../../rules/late.js";
import type { UserStore } from "../me/users.js";
import type { NoteBin } from "../notes/deleted.js";
import type { BubbleStore } from "../today/bubbles.js";
import { present as presentReminder } from "../reminders/routes.js";
import { ReminderShape } from "../reminders/shape.js";
import type { ReminderStore } from "../reminders/store.js";
import { wipedOn } from "../../rules/recently-deleted.js";
import { madeAt, NotFound } from "./routes.js";
import { BubbleShape, present } from "./shape.js";

const BubbleId = z.object({ id: z.string() });
const CantDelete = z.object({ error: z.enum(["not_open", "on_its_day", "in_check_in"]) });
// A promise in Recently deleted: when it was deleted, and the day it's wiped for good (your local date).
const DeletedPromise = BubbleShape.extend({ deletedAt: z.iso.datetime(), wipedOn: z.string() });
// A friend in Recently deleted, the same way.
const DeletedFriend = FriendShape.extend({ deletedAt: z.iso.datetime(), wipedOn: z.string() });
// A reminder in Recently deleted, the same way (F11).
const DeletedReminder = ReminderShape.extend({ deletedAt: z.iso.datetime(), wipedOn: z.string() });
// A note in Recently deleted (specs/015-notes, item 9), the same way.
const DeletedNote = z.object({ id: z.string(), day: z.string(), firstWords: z.string(), deletedAt: z.iso.datetime(), wipedOn: z.string() });
const RecentlyDeleted = z.object({
  promises: z.array(DeletedPromise),
  friends: z.array(DeletedFriend),
  reminders: z.array(DeletedReminder),
  notes: z.array(DeletedNote),
});
const FriendId = z.object({ id: z.string() });

// Deleting and Recently deleted (specs/005-promises, "Deleting"; decisions 4 and 20), with deleted friends (F2
// follow-up). Needs your account; anyone else's bubble or friend is 404. Deleting never takes back stars, pips or
// streak days.
export function deletedRoutes(
  bubbles: BubbleStore,
  friends: FriendStore,
  reminders: ReminderStore,
  notes: NoteBin,
  users: UserStore,
  clock: () => Date,
) {
  return (app: FastifyInstance): void => {
    const routes = app.withTypeProvider<ZodTypeProvider>();

    routes.delete(
      "/v1/bubbles/:id",
      {
        schema: {
          operationId: "deletePromise",
          summary: "Delete a promise: it waits 30 days in Recently deleted",
          description:
            "Only an open promise, only before its day (409 on_its_day: on its day it's \"I can't make it\" or call " +
            "it off; 409 not_open; 409 in_check_in for one from an earlier day). Hidden everywhere until restored, " +
            "deleted now, or wiped 30 days on. Already " +
            "deleted: 204. madeAt: when it was tapped, for one sent later: its day is judged as of then, " +
            "and 409 not_open if any friend's part has its answer by the time it arrives, on its day or after.",
          security: [{ bearerAuth: [] }],
          params: BubbleId,
          querystring: z.object({ madeAt }),
          response: { 204: z.null(), 401: Unauthorized, 404: NotFound, 409: CantDelete },
        },
      },
      async (request, reply) => {
        const account = await users.find(request.userId);
        if (account === null) return reply.code(404).send({ error: "not_found" });
        const moment = clock();
        const tapped = tapOf(account, request.query.madeAt, moment).today;
        const result = await bubbles.remove(request.userId, tapped, todayFor(account, moment).date, moment, request.params.id);
        if (result.status === "deleted") return reply.code(204).send(null);
        if (result.status === "not_found") return reply.code(404).send({ error: "not_found" });
        return reply.code(409).send({ error: result.status });
      },
    );

    routes.post(
      "/v1/bubbles/:id/restore",
      {
        schema: {
          operationId: "restorePromise",
          summary: "Bring a promise back from Recently deleted",
          description:
            "One whose day has passed comes back called off (cancelled), so restoring never breaks a promise. Not " +
            "deleted: answered as it is.",
          security: [{ bearerAuth: [] }],
          params: BubbleId,
          response: { 200: BubbleShape, 401: Unauthorized, 404: NotFound },
        },
      },
      async (request, reply) => {
        const account = await users.find(request.userId);
        if (account === null) return reply.code(404).send({ error: "not_found" });
        const moment = clock();
        const now = todayFor(account, moment);
        // Recently deleted counts real days, so Next day never hides something early (specs/006-nudges).
        const real = dayAt(account.timeZone, moment).date;
        const bubble = await bubbles.restore(request.userId, account.timeZone, now.date, real, request.params.id);
        if (bubble === null) return reply.code(404).send({ error: "not_found" });
        return present(bubble, now);
      },
    );

    routes.get(
      "/v1/recently-deleted",
      {
        schema: {
          operationId: "getRecentlyDeleted",
          summary: "Settings → Recently deleted: what can still be restored",
          description:
            "Your deleted promises, friends, reminders and notes, each newest first, with when it was deleted and the day it's " +
            "wiped.",
          security: [{ bearerAuth: [] }],
          response: { 200: RecentlyDeleted, 401: Unauthorized, 404: NotFound },
        },
      },
      async (request, reply) => {
        const account = await users.find(request.userId);
        if (account === null) return reply.code(404).send({ error: "not_found" });
        const moment = clock();
        const now = todayFor(account, moment);
        // Real days, as restore and the wipe count them.
        const real = dayAt(account.timeZone, moment).date;
        const [deleted, deletedFriends, deletedReminders, deletedNotes] = await Promise.all([
          bubbles.recentlyDeleted(request.userId, account.timeZone, real),
          friends.recentlyDeleted(request.userId, account.timeZone, real),
          reminders.recentlyDeleted(request.userId, account.timeZone, real),
          notes.deletedNotes(account.id, account.timeZone, real),
        ]);
        return {
          promises: deleted.map(({ bubble, deletedAt, deletedOn }) => ({
            ...present(bubble, now),
            deletedAt: deletedAt.toISOString(),
            wipedOn: wipedOn(deletedOn),
          })),
          friends: deletedFriends.map(({ friend, deletedAt, deletedOn }) => ({
            ...presentFriend(friend, now),
            deletedAt: deletedAt.toISOString(),
            wipedOn: wipedOn(deletedOn),
          })),
          reminders: deletedReminders.map(({ reminder, deletedAt, deletedOn }) => ({
            ...presentReminder(reminder),
            deletedAt: deletedAt.toISOString(),
            wipedOn: wipedOn(deletedOn),
          })),
          notes: deletedNotes.map(({ deletedAt, deletedOn, ...note }) => ({ ...note, deletedAt: deletedAt.toISOString(), wipedOn: wipedOn(deletedOn) })),
        };
      },
    );

    routes.delete(
      "/v1/recently-deleted/bubbles/:id",
      {
        schema: {
          operationId: "deletePromiseNow",
          summary: "Delete now: a promise in Recently deleted, gone for good",
          description: "404 when it isn't yours or isn't in Recently deleted.",
          security: [{ bearerAuth: [] }],
          params: BubbleId,
          response: { 204: z.null(), 401: Unauthorized, 404: NotFound },
        },
      },
      async (request, reply) => {
        if (!(await bubbles.deleteNow(request.userId, request.params.id))) return reply.code(404).send({ error: "not_found" });
        return reply.code(204).send(null);
      },
    );

    routes.delete(
      "/v1/recently-deleted/friends/:id",
      {
        schema: {
          operationId: "deleteFriendNow",
          summary: "Delete now: a friend in Recently deleted, gone for good with your history together",
          description:
            "Their stars stay in your total. A promise also with Leo stays for Leo. 404 when they aren't yours or " +
            "aren't in Recently deleted.",
          security: [{ bearerAuth: [] }],
          params: FriendId,
          response: { 204: z.null(), 401: Unauthorized, 404: NotFound },
        },
      },
      async (request, reply) => {
        if (!(await friends.deleteNow(request.userId, request.params.id))) return reply.code(404).send({ error: "not_found" });
        return reply.code(204).send(null);
      },
    );
    routes.delete(
      "/v1/recently-deleted/notes/one/:id",
      {
        schema: {
          operationId: "deleteOneNoteNow",
          summary: "Delete now: a note in Recently deleted, gone for good with its lines",
          description: "404 when it isn't yours or isn't in Recently deleted.",
          security: [{ bearerAuth: [] }],
          params: z.object({ id: z.uuid() }),
          response: { 204: z.null(), 401: Unauthorized, 404: NotFound },
        },
      },
      async (request, reply) => {
        const account = await users.find(request.userId);
        if (account === null || !(await notes.wipeNote(account.id, request.params.id))) return reply.code(404).send({ error: "not_found" });
        return reply.code(204).send(null);
      },
    );
    routes.delete(
      "/v1/recently-deleted/notes/:day",
      {
        schema: {
          operationId: "deleteNoteNow",
          summary: "Delete now: a day's page in Recently deleted, gone for good with its lines",
          description: "404 when you have no page that day in Recently deleted.",
          security: [{ bearerAuth: [] }],
          params: z.object({ day: z.iso.date() }),
          response: { 204: z.null(), 401: Unauthorized, 404: NotFound },
        },
      },
      async (request, reply) => {
        const account = await users.find(request.userId);
        if (account === null) return reply.code(404).send({ error: "not_found" });
        if (!(await notes.deleteNoteNow(account.id, request.params.day))) return reply.code(404).send({ error: "not_found" });
        return reply.code(204).send(null);
      },
    );
  };
}
