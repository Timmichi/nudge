import type { FastifyInstance } from "fastify";
import type { ZodTypeProvider } from "fastify-type-provider-zod";
import { z } from "zod";
import { Unauthorized } from "../auth/plugin.js";
import type { Account, UserStore } from "../me/users.js";
import {
  onBreakOn,
  friendHopeChoices,
  pronounChoices,
  type Birthday,
  type FriendChanges,
  type FriendStore,
  type NewFriend,
  type StoredFriend,
} from "./friends.js";
import { dayAt, todayFor, type Today } from "../../rules/day.js";
import { MAX_NUDGES_A_DAY } from "../../rules/nudges.js";
import { changeRhythm, stretchOf } from "../../rules/rhythm.js";
import { byStanding, pipsOf, TAGS } from "../../rules/tag.js";
import type { FriendCount, StandingReads } from "../streak/standings.js";
import { groupOf, groups, standingNow, statusOf } from "./standing.js";

const BirthdayShape = z.object({
  month: z.int().min(1).max(12),
  day: z.int().min(1).max(31),
  year: z.int().min(1900).nullable(),
});
// A friend's pronouns, only for counting (specs/003-friends, "Pronouns").
const Pronouns = z.enum(pronounChoices);
// "What would you like with Leo?" in the first setup (specs/019-first-setup).
const FriendHopes = z.array(z.enum(friendHopeChoices)).max(friendHopeChoices.length);
// One shared "Friend" in openapi.json, so the app has one Friend type for every route.
export const FriendShape = z.object({
  id: z.string(),
  firstName: z.string(),
  middleName: z.string().nullable(),
  lastName: z.string().nullable(),
  // What the app shows nearly everywhere: the first name, or "Sam K." when another friend is also called Sam.
  shortName: z.string(),
  // The phone's Contacts identifier, for the photo, which never leaves the phone. null when not linked.
  contactId: z.string().nullable(),
  rhythmDays: z.int().nullable(),
  birthday: BirthdayShape.nullable(),
  // null when not set.
  pronouns: Pronouns.nullable(),
  // Empty when never asked. Always sent; optional so an app that expects it can still read an older server's answer.
  hopes: FriendHopes.optional(),
  // Going: worked out from standing's tag, for the TestFlight app that still draws pips.
  pips: z.int(),
  lastCaughtUpOn: z.string().nullable(),
  // A break going on today, or null. until is the day they're back; null is "Until I'm ready".
  onBreak: z.object({ since: z.string(), until: z.string().nullable() }).nullable(),
  // The row's one line, in your time zone: "Rhythm 3 days overdue", "Rhythm due Fri", "Caught up Dec 3".
  status: z.string(),
  // "Nudges about Noah a day" and the birthday nudges switch (specs/006-nudges, 7).
  nudgesADay: z.int().min(1).max(MAX_NUDGES_A_DAY),
  birthdayNudges: z.boolean(),
  // The due day of the rhythm running today; null with no rhythm or on a break (specs/006-nudges, 5a).
  rhythmDueOn: z.string().nullable(),
  // A "less often" rhythm waiting for the next catch-up ("Weekly · monthly after your next catch-up"), or null.
  nextRhythm: z.int().nullable(),
  // How they stand today (specs/008-stars-streak "The tag"): the days you're late (0 while nobody waits), and the due
  // day, null with no rhythm or on a break. It and the two below are left out for a friend in Recently deleted, and
  // optional so the app's fixtures keep building.
  standing: z.object({ tag: z.enum(TAGS), daysLate: z.int(), dueOn: z.string().nullable() }).optional(),
  // For their page: "13 of 16" over the last 90 days, and every star they've brought you.
  onTime: z.object({ good: z.int(), of: z.int() }).optional(),
  stars: z.int().optional(),
}).meta({ id: "Friend" });
// What Save on the rhythm sheet would do for each choice, worked out here so the app never computes a due day (7c):
// every rhythm from 1 to 365 days, then null for No rhythm.
const RhythmChoices = z.object({
  choices: z.array(z.object({ rhythm: z.int().nullable(), dueOn: z.string().nullable(), waitsForCatchUp: z.boolean() })),
});
const FriendList = z.object({
  // Always every group, in this order; read one after another they're the order of Friends (specs/008-stars-streak).
  groups: z.array(z.object({ group: z.enum(groups), friends: z.array(FriendShape) })),
});
// A birthday as the app sends it: no year is left out, never null (the generated Swift client can't send null).
export const BirthdayIn = z.object({
  month: z.int().min(1).max(12),
  day: z.int().min(1).max(31),
  year: z.int().min(1900).optional(),
});
// A name part: 1 to 60 characters once the spaces around it are gone, in one Unicode form (NFC), so an accent typed
// on the phone and one from Contacts are the same letter. A contact id is the phone's, kept as sent.
const NamePart = z.string().trim().normalize("NFC").min(1).max(60);
const ContactId = z.string().min(1).max(200);
// Fields the app leaves out are left out, never sent as null: the generated Swift client can't send null.
const AddFriend = z.object({
  firstName: NamePart,
  middleName: NamePart.optional(),
  lastName: NamePart.optional(),
  contactId: ContactId.optional(),
  // Left out is rhythm None. The app fills it in from "How close are you?" (7, 14, 30 or 90); any 1 to 365 is fine.
  rhythmDays: z.int().min(1).max(365).optional(),
  birthday: BirthdayIn.optional(),
  // Left out is none.
  pronouns: Pronouns.optional(),
  hopes: FriendHopes.optional(),
  // true after "Bring back your history with Sam?" → No: added as someone new, the one deleted left as they are.
  // A boolean (false is the same as leaving it out), as the generated Swift client sends one.
  startFresh: z.boolean().optional(),
});
// Only the fields sent change. Clearing is said with a value, never null (the generated Swift client can't send
// null): rhythm {} is rhythm None, rhythm { days } sets it; removeBirthday true removes the birthday; remove lists the
// optional name parts, the contact link and the pronouns to clear.
const Removable = z.enum(["middleName", "lastName", "contactId", "pronouns"]);
const ChangeFriend = z.object({
  firstName: NamePart.optional(),
  middleName: NamePart.optional(),
  lastName: NamePart.optional(),
  contactId: ContactId.optional(),
  rhythm: z.object({ days: z.int().min(1).max(365).optional() }).optional(),
  birthday: BirthdayIn.optional(),
  removeBirthday: z.literal(true).optional(),
  pronouns: Pronouns.optional(),
  // The whole list; [] clears it.
  hopes: FriendHopes.optional(),
  remove: z.array(Removable).optional(),
  // 1, 2 or 3: no "Any", more is too much (specs/006-nudges 3a).
  nudgesADay: z.int().min(1).max(MAX_NUDGES_A_DAY).optional(),
  birthdayNudges: z.boolean().optional(),
});
// A break until that day (a day after today); left out is "Until I'm ready".
const TakeBreak = z.object({ until: z.iso.date().optional() });
const FriendId = z.object({ id: z.string() });
const NotFound = z.object({ error: z.literal("not_found") });
// The same contact or name as a friend in Recently deleted: id is theirs, for "Bring back your history with Sam?" (yes:
// POST /v1/friends/:id/restore; no: send it again with startFresh).
const InRecentlyDeleted = z.object({ error: z.literal("in_recently_deleted"), id: z.string() });
// bad_birthday: a date that doesn't exist (Feb 30, or Feb 29 in a year that had none) or a year still to come.
// bad_break: a break that would end today or earlier.
const BadRequest = z.object({ error: z.enum(["bad_request", "bad_birthday", "bad_break"]) });

// A birthday that could happen: the day exists in that month (Feb 29 only in a leap year, or with no year) and the
// year, if given, isn't in the future.
export function realBirthday(birthday: Birthday, now: Date): boolean {
  const date = new Date(Date.UTC(birthday.year ?? 2000, birthday.month - 1, birthday.day));
  const exists = date.getUTCMonth() === birthday.month - 1 && date.getUTCDate() === birthday.day;
  return exists && (birthday.year === null || birthday.year <= now.getUTCFullYear());
}

// The same person as one in Recently deleted: the same contact, or the same whole name whatever the capitals unless
// both are linked to different contacts (two people called Sam Kim).
const lower = (part: string | null): string | null => part?.toLowerCase() ?? null;
const sameContact = (deleted: StoredFriend, added: NewFriend): boolean =>
  added.contactId !== null && deleted.contactId === added.contactId;
const sameName = (deleted: StoredFriend, added: NewFriend): boolean =>
  (deleted.contactId === null || added.contactId === null || deleted.contactId === added.contactId) &&
  (["firstName", "middleName", "lastName"] as const).every((part) => lower(deleted[part]) === lower(added[part]));

// The list's tie order: first name, then last name (none first).
const byName = (a: StoredFriend, b: StoredFriend): number =>
  a.firstName.localeCompare(b.firstName) || (a.lastName ?? "").localeCompare(b.lastName ?? "");

// What Save on the rhythm sheet would do with each choice (5a): the due day after it, and whether it waits for the
// next catch-up.
function rhythmChoices(friend: StoredFriend, today: string): z.infer<typeof RhythmChoices>["choices"] {
  return [...Array.from({ length: 365 }, (_, i) => i + 1), null].map((rhythm) => {
    const setting = changeRhythm(friend, today, rhythm);
    const dueOn = stretchOf({ ...friend, ...setting }, today)?.dueOn ?? null;
    return { rhythm, dueOn, waitsForCatchUp: setting.nextRhythmDays !== null };
  });
}

// What the app sees of a friend: everything but the date added, plus the status line for today and, once counted, how
// they stand. A friend in Recently deleted isn't counted.
export function present(friend: StoredFriend, today: Today, count?: FriendCount): z.infer<typeof FriendShape> {
  const { id, firstName, middleName, lastName, shortName, contactId, rhythmDays, birthday, pronouns, hopes } = friend;
  const { lastCaughtUpOn, breakStartedOn, breakUntil, nudgesADay, birthdayNudges } = friend;
  const onBreak =
    breakStartedOn !== null && onBreakOn(friend, today.date) ? { since: breakStartedOn, until: breakUntil } : null;
  const counted =
    count === undefined ? {} : { standing: standingNow(friend, count, today.date), onTime: count.onTime, stars: count.stars };
  return {
    id, firstName, middleName, lastName, shortName, contactId,
    rhythmDays, birthday, pronouns, hopes, pips: counted.standing === undefined ? friend.pips : pipsOf(counted.standing.tag),
    lastCaughtUpOn, onBreak, status: statusOf(friend, today), nudgesADay, birthdayNudges,
    rhythmDueOn: stretchOf(friend, today.date)?.dueOn ?? null,
    nextRhythm: friend.nextRhythmDays,
    ...counted,
  };
}

// Your friends (spec F2, specs/003-friends "The API"). Someone else's friend id is 404, never 403. Every route needs
// your account (PUT /v1/me), for your time zone: without it, 404. `readSoon` asks for Notes' job after a restore: lines
// about a friend in Recently deleted get no numbers for Notes search until then. `counts` counts the flame first, so how
// a friend stands is never behind what you did.
export function friendsRoutes(
  friends: FriendStore,
  users: UserStore,
  now: () => Date,
  readSoon: (userId: string) => void,
  counts: StandingReads,
) {
  return (app: FastifyInstance): void => {
    const routes = app.withTypeProvider<ZodTypeProvider>();
    const shown = async (friend: StoredFriend, account: Account, moment: Date): Promise<z.infer<typeof FriendShape>> =>
      present(friend, todayFor(account, moment), (await counts.standings(account, moment)).get(friend.id));

    routes.get(
      "/v1/friends",
      {
        schema: {
          operationId: "listFriends",
          summary: "Your friends: far away first, then drifting, then whoever is due soonest",
          description:
            "needs_you: far away, then drifting, then due today. this_week: due in the next 7 days, soonest first. " +
            "everyone_else: the rest, soonest due first, no rhythm last. taking_a_break: friends on a break, shown " +
            "folded. Ties go by first name, then last name.",
          security: [{ bearerAuth: [] }],
          response: { 200: FriendList, 401: Unauthorized, 404: NotFound },
        },
      },
      async (request, reply) => {
        const account = await users.find(request.userId);
        if (account === null) return reply.code(404).send({ error: "not_found" });
        const moment = now();
        const today = todayFor(account, moment);
        const counted = await counts.standings(account, moment);
        const list = (await friends.list(request.userId, account.timeZone)).flatMap((friend) => {
          const count = counted.get(friend.id);
          // Added while this was reading: they're in the next read.
          return count === undefined ? [] : [{ friend, count, standing: standingNow(friend, count, today.date) }];
        });
        return {
          groups: groups.map((group) => ({
            group,
            friends: list
              .filter(({ standing }) => groupOf(standing, today.date) === group)
              .sort((a, b) => byStanding(a.standing, b.standing) || byName(a.friend, b.friend))
              .map(({ friend, count }) => present(friend, today, count)),
          })),
        };
      },
    );

    routes.post(
      "/v1/friends",
      {
        schema: {
          operationId: "addFriend",
          summary: "Add a friend",
          description:
            "Only a first name is needed. A new friend starts caught up. 409 in_recently_deleted, with their id, for " +
            "the same contact or the same whole name as a friend in Recently deleted, unless startFresh is true. 404 " +
            "when you have no account yet (PUT /v1/me first).",
          security: [{ bearerAuth: [] }],
          body: AddFriend,
          response: { 201: FriendShape, 400: BadRequest, 401: Unauthorized, 404: NotFound, 409: InRecentlyDeleted },
        },
      },
      async (request, reply) => {
        const { firstName } = request.body;
        const middleName = request.body.middleName ?? null;
        const lastName = request.body.lastName ?? null;
        const contactId = request.body.contactId ?? null;
        const rhythmDays = request.body.rhythmDays ?? null;
        const pronouns = request.body.pronouns ?? null;
        const hopes = request.body.hopes ?? [];
        const sent = request.body.birthday;
        const birthday = sent === undefined ? null : { month: sent.month, day: sent.day, year: sent.year ?? null };
        if (birthday !== null && !realBirthday(birthday, now())) return reply.code(400).send({ error: "bad_birthday" });
        const account = await users.find(request.userId);
        if (account === null) return reply.code(404).send({ error: "not_found" });
        const added: NewFriend = { firstName, middleName, lastName, contactId, rhythmDays, birthday, pronouns, hopes };
        const moment = now();
        const today = todayFor(account, moment);
        if (request.body.startFresh !== true) {
          // Real days, as Recently deleted counts them.
          const deleted = await friends.recentlyDeleted(request.userId, account.timeZone, dayAt(account.timeZone, moment).date);
          // The same contact first, then the same name; each newest first, so the one deleted last is offered.
          const match =
            deleted.find(({ friend }) => sameContact(friend, added)) ?? deleted.find(({ friend }) => sameName(friend, added));
          if (match !== undefined) return reply.code(409).send({ error: "in_recently_deleted", id: match.friend.id });
        }
        const friend = await friends.add(request.userId, account.timeZone, today.date, added);
        if (friend === null) return reply.code(404).send({ error: "not_found" });
        return reply.code(201).send(await shown(friend, account, moment));
      },
    );

    routes.get(
      "/v1/friends/:id",
      {
        schema: {
          operationId: "getFriend",
          summary: "One of your friends",
          description: "404 for an id that isn't one of your friends.",
          security: [{ bearerAuth: [] }],
          params: FriendId,
          response: { 200: FriendShape, 401: Unauthorized, 404: NotFound },
        },
      },
      async (request, reply) => {
        const account = await users.find(request.userId);
        if (account === null) return reply.code(404).send({ error: "not_found" });
        const moment = now();
        const friend = await friends.find(request.userId, account.timeZone, request.params.id);
        if (friend === null) return reply.code(404).send({ error: "not_found" });
        return shown(friend, account, moment);
      },
    );

    routes.get(
      "/v1/friends/:id/rhythm-choices",
      {
        schema: {
          operationId: "getRhythmChoices",
          summary: "What each rhythm choice would do",
          description:
            "For the rhythm sheet's line above Save (specs/006-nudges 5a): for each rhythm from 1 to 365 days and " +
            "None, the due day after Save and whether it waits for the next catch-up. 404 for an id that isn't one " +
            "of your friends.",
          security: [{ bearerAuth: [] }],
          params: FriendId,
          response: { 200: RhythmChoices, 401: Unauthorized, 404: NotFound },
        },
      },
      async (request, reply) => {
        const account = await users.find(request.userId);
        if (account === null) return reply.code(404).send({ error: "not_found" });
        const friend = await friends.find(request.userId, account.timeZone, request.params.id);
        if (friend === null) return reply.code(404).send({ error: "not_found" });
        return { choices: rhythmChoices(friend, todayFor(account, now()).date) };
      },
    );

    routes.patch(
      "/v1/friends/:id",
      {
        schema: {
          operationId: "changeFriend",
          summary: "Change a friend's name, contact, rhythm, birthday, pronouns, hopes or nudges",
          description:
            "Only the fields sent change. rhythm { days } sets the rhythm and rhythm {} makes it None; a rhythm " +
            "change is kept in the friend's history. removeBirthday true removes the birthday. remove clears " +
            "middleName, lastName, contactId or pronouns; sending one and removing it at once is 400. nudgesADay (1 to 3) " +
            "counts from the next night. birthdayNudges false hides their open birthday nudges (still open, needing " +
            "no answer); true brings them back, ending any whose birthday has passed. A birthday change moves " +
            "that year's birthday nudges, or ends one whose new day has passed; a birthday that is today makes its " +
            "nudge at once. 404 for an id that " +
            "isn't one of your friends.",
          security: [{ bearerAuth: [] }],
          params: FriendId,
          body: ChangeFriend,
          response: { 200: FriendShape, 400: BadRequest, 401: Unauthorized, 404: NotFound },
        },
      },
      async (request, reply) => {
        const { firstName, rhythm, birthday: sent, removeBirthday } = request.body;
        const remove = new Set(request.body.remove);
        // Setting and removing the same thing at once can't both happen.
        const both = Removable.options.some((part) => remove.has(part) && request.body[part] !== undefined);
        if (both || (sent !== undefined && removeBirthday === true)) return reply.code(400).send({ error: "bad_request" });
        const changes: FriendChanges = {};
        if (firstName !== undefined) changes.firstName = firstName;
        for (const part of ["middleName", "lastName", "contactId"] as const) {
          const value = request.body[part];
          if (remove.has(part)) changes[part] = null;
          else if (value !== undefined) changes[part] = value;
        }
        if (remove.has("pronouns")) changes.pronouns = null;
        else if (request.body.pronouns !== undefined) changes.pronouns = request.body.pronouns;
        if (request.body.hopes !== undefined) changes.hopes = request.body.hopes;
        if (rhythm !== undefined) changes.rhythmDays = rhythm.days ?? null;
        if (request.body.nudgesADay !== undefined) changes.nudgesADay = request.body.nudgesADay;
        if (request.body.birthdayNudges !== undefined) changes.birthdayNudges = request.body.birthdayNudges;
        if (removeBirthday === true) changes.birthday = null;
        if (sent !== undefined) {
          changes.birthday = { month: sent.month, day: sent.day, year: sent.year ?? null };
          if (!realBirthday(changes.birthday, now())) return reply.code(400).send({ error: "bad_birthday" });
        }
        const account = await users.find(request.userId);
        if (account === null) return reply.code(404).send({ error: "not_found" });
        const moment = now();
        const today = todayFor(account, moment).date;
        const friend = await friends.change(request.userId, account.timeZone, today, request.params.id, changes);
        if (friend === null) return reply.code(404).send({ error: "not_found" });
        return shown(friend, account, moment);
      },
    );

    // Taking a break (specs/003-friends, "Taking a break from a friend"): its own resource, so PATCH stays the friend's
    // own fields. Both answer the friend.
    const breakChange = async (
      userId: string,
      id: string,
      onBreak: { until: string | null } | null,
    ): Promise<{ status: 200; friend: z.infer<typeof FriendShape> } | { status: 400 | 404 }> => {
      const account = await users.find(userId);
      if (account === null) return { status: 404 };
      const moment = now();
      const today = todayFor(account, moment).date;
      if (onBreak !== null && onBreak.until !== null && onBreak.until <= today) return { status: 400 };
      const friend = await friends.change(userId, account.timeZone, today, id, { onBreak });
      return friend === null ? { status: 404 } : { status: 200, friend: await shown(friend, account, moment) };
    };

    routes.put(
      "/v1/friends/:id/break",
      {
        schema: {
          operationId: "takeBreak",
          summary: "Take a break from a friend",
          description:
            "No nudges, the rhythm stops and they're never overdue, until the day given (after today). Leave until " +
            "out for \"Until I'm ready\". On a break already: moves its end. Kept in the friend's history. 400 " +
            "bad_break for an end today or earlier; 404 for an id that isn't one of your friends.",
          security: [{ bearerAuth: [] }],
          params: FriendId,
          body: TakeBreak,
          response: { 200: FriendShape, 400: BadRequest, 401: Unauthorized, 404: NotFound },
        },
      },
      async (request, reply) => {
        const result = await breakChange(request.userId, request.params.id, { until: request.body.until ?? null });
        if (result.status === 200) return result.friend;
        return result.status === 400
          ? reply.code(400).send({ error: "bad_break" })
          : reply.code(404).send({ error: "not_found" });
      },
    );

    routes.delete(
      "/v1/friends/:id/break",
      {
        schema: {
          operationId: "endBreak",
          summary: "End a break today",
          description:
            "The rhythm counts again from today. Kept in the friend's history. Not on a break: changes nothing. 404 " +
            "for an id that isn't one of your friends.",
          security: [{ bearerAuth: [] }],
          params: FriendId,
          response: { 200: FriendShape, 401: Unauthorized, 404: NotFound },
        },
      },
      async (request, reply) => {
        const result = await breakChange(request.userId, request.params.id, null);
        if (result.status === 200) return result.friend;
        return reply.code(404).send({ error: "not_found" });
      },
    );

    routes.delete(
      "/v1/friends/:id",
      {
        schema: {
          operationId: "deleteFriend",
          summary: "Delete a friend: they wait 30 days in Recently deleted",
          description:
            "Hidden everywhere with their promises, nudges and history (a promise also with Leo stays for Leo), until " +
            "restored, deleted now, or wiped 30 days on. Deleting never takes back stars. Already deleted: 204. 404 " +
            "for an id that isn't one of your friends.",
          security: [{ bearerAuth: [] }],
          params: FriendId,
          response: { 204: z.null(), 401: Unauthorized, 404: NotFound },
        },
      },
      async (request, reply) => {
        const account = await users.find(request.userId);
        if (account === null) return reply.code(404).send({ error: "not_found" });
        const moment = now();
        const result = await friends.remove(request.userId, todayFor(account, moment).date, moment, request.params.id);
        if (result === "not_found") return reply.code(404).send({ error: "not_found" });
        return reply.code(204).send(null);
      },
    );

    routes.post(
      "/v1/friends/:id/restore",
      {
        schema: {
          operationId: "restoreFriend",
          summary: "Bring a friend back from Recently deleted, with everything of theirs",
          description:
            "Their part of a promise whose day passed meanwhile comes back called off (cancelled), so restoring never " +
            "breaks a promise. Not deleted: answered as they are. 404 for an id that isn't one of your friends, or " +
            "once their wipe day has come.",
          security: [{ bearerAuth: [] }],
          params: FriendId,
          response: { 200: FriendShape, 401: Unauthorized, 404: NotFound },
        },
      },
      async (request, reply) => {
        const account = await users.find(request.userId);
        if (account === null) return reply.code(404).send({ error: "not_found" });
        const moment = now();
        const today = todayFor(account, moment);
        // Real days for the wipe day, as Recently deleted counts them; `today` for the promises' days.
        const real = dayAt(account.timeZone, moment).date;
        const friend = await friends.restore(request.userId, account.timeZone, today.date, real, moment, request.params.id);
        if (friend === null) return reply.code(404).send({ error: "not_found" });
        readSoon(account.id);
        return shown(friend, account, moment);
      },
    );
  };
}
