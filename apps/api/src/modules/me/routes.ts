import type { FastifyBaseLogger, FastifyInstance } from "fastify";
import type { ZodTypeProvider } from "fastify-type-provider-zod";
import { z } from "zod";
import { hideableKinds } from "../../rules/stars.js";
import { Unauthorized } from "../auth/plugin.js";
import { Clock } from "../reminders/shape.js";
import { canonicalTimeZone } from "./time-zone.js";
import type { AppleSignIn } from "./apple.js";
import type { AppleIdOf, DeleteSignIn } from "./supabase-admin.js";
import { hopeChoices, type Account, type UserStore } from "./users.js";

// Settings › Notifications (specs/012-reminders, spec 10): the evening review (review*, 8 PM) and Due today (stillOpen*,
// 6 PM), each with its switch and time, and Last day for your flame (checkInWarningOn), the switch for the flame's two.
// Two keep their names from before, which the TestFlight app sends. Times are HH:MM on your clock.
const Notifications = z.object({
  reviewOn: z.boolean(),
  reviewAt: Clock,
  stillOpenOn: z.boolean(),
  stillOpenAt: Clock,
  checkInWarningOn: z.boolean(),
});

// "What are you hoping for?" in the first setup (specs/019-first-setup).
const Hopes = z.array(z.enum(hopeChoices)).max(hopeChoices.length);

// Settings › Ways to catch up (specs/022-ways-to-catch-up): the ones you turned off.
const HiddenKinds = z.array(z.enum(hideableKinds)).max(hideableKinds.length);

export const Me = z.object({
  id: z.string(),
  timeZone: z.string(),
  // Empty when never asked. Always sent; optional for the same reason as searchConsent.
  hopes: Hopes.optional(),
  // Allow tapped on the consent sheet's current words: Nudge's AI may be used (specs/010-nudge-agent, decision 8).
  agentConsent: z.boolean(),
  // Allow tapped on words that name Voyage AI (version 3): Notes search may find notes by meaning (specs/015-notes).
  // Always sent; optional so an app that expects it can still read an answer from a server older than it.
  searchConsent: z.boolean().optional(),
  // Nudge paused for you until then (decision 9); left out when it never was.
  agentPausedUntil: z.iso.datetime().optional(),
  notifications: Notifications,
  // Always sent; optional for the same reason as searchConsent.
  hiddenKinds: HiddenKinds.optional(),
});
const present = ({ id, timeZone, hopes, agentConsent, searchConsent, agentPausedUntil, notifications, hiddenKinds }: Account): z.infer<typeof Me> => ({
  id,
  timeZone,
  hopes,
  agentConsent,
  searchConsent,
  notifications,
  hiddenKinds,
  ...(agentPausedUntil === null ? {} : { agentPausedUntil: agentPausedUntil.toISOString() }),
});
const NotFound = z.object({ error: z.literal("not_found") });
// bad_time_zone: a name that isn't a real time zone; bad_request: a body that isn't { timeZone: "…" } at all.
const BadRequest = z.object({ error: z.enum(["bad_time_zone", "bad_request"]) });
// Left out, the hopes saved stay: the app sends only the time zone each time it opens.
const SaveMe = z.object({ timeZone: z.string().min(1).max(64), hopes: Hopes.optional() });
// Only the settings sent change.
const ChangeMe = z
  .object({ notifications: Notifications.partial().optional(), hiddenKinds: HiddenKinds.optional() })
  .refine((c) => c.notifications !== undefined || c.hiddenKinds !== undefined);
const TryAgain = z.object({ error: z.literal("try_again") });
// apple_code_needed: no code sent; apple_code_refused: Apple said no to it (expired or already used): confirm again.
const DeleteRefused = z.object({ error: z.enum(["bad_request", "apple_code_needed", "apple_code_refused"]) });
const NotYou = z.object({ error: z.literal("not_you") });
// The one-time code from confirming with Apple on the phone. Optional in the schema so a missing one is our own 400.
const DeleteMe = z.object({ appleAuthorizationCode: z.string().min(1).max(4096).optional() }).nullish();

// What deleting an account needs beyond our own rows. null when the server lacks SUPABASE_SECRET_KEY: then DELETE
// refuses before touching anything, so no account is left half-deleted. apple is null without the Sign in with Apple
// key: then deleting an Apple account refuses the same way.
export interface AccountDeletion {
  deleteSignIn: DeleteSignIn;
  appleIdOf: AppleIdOf;
  apple: AppleSignIn | null;
  // Alerts us (Sentry) about a problem that doesn't fail the request: a revoke Apple refused.
  report: (message: string, reason: string) => void;
}

// Your account (spec F1). PUT makes it the first time and updates your time zone after that; GET reads it;
// DELETE removes it with everything of yours, your Supabase sign-in and Nudge's place in your Apple ID.
export function meRoutes(users: UserStore, deletion: AccountDeletion | null, clock: () => Date) {
  return (app: FastifyInstance): void => {
    const routes = app.withTypeProvider<ZodTypeProvider>();
    routes.get(
      "/v1/me",
      {
        schema: {
          operationId: "getMe",
          summary: "Your account",
          description: "404 until the first PUT /v1/me makes it.",
          security: [{ bearerAuth: [] }],
          response: { 200: Me, 401: Unauthorized, 404: NotFound },
        },
      },
      async (request, reply) => {
        const account = await users.find(request.userId);
        if (account === null) return reply.code(404).send({ error: "not_found" });
        return present(account);
      },
    );

    routes.put(
      "/v1/me",
      {
        schema: {
          operationId: "putMe",
          summary: "Make your account, or update its time zone and what you hope for",
          description: "hopes left out keeps the ones saved. Sent on every open: it also notes when the app last opened (the evening review goes quiet after 3 days without one).",
          security: [{ bearerAuth: [] }],
          body: SaveMe,
          response: { 200: Me, 400: BadRequest, 401: Unauthorized },
        },
      },
      async (request, reply) => {
        const timeZone = canonicalTimeZone(request.body.timeZone);
        if (timeZone === null) return reply.code(400).send({ error: "bad_time_zone" });
        return present(await users.saveTimeZone(request.userId, timeZone, clock(), request.body.hopes));
      },
    );

    routes.patch(
      "/v1/me",
      {
        schema: {
          operationId: "patchMe",
          summary: "Change your notification settings, or the ways to catch up you turned off",
          description: "Changes only the settings sent; hiddenKinds replaces the whole list. 404 until the first PUT /v1/me makes your account.",
          security: [{ bearerAuth: [] }],
          body: ChangeMe,
          response: { 200: Me, 400: BadRequest, 401: Unauthorized, 404: NotFound },
        },
      },
      async (request, reply) => {
        const account = await users.saveSettings(request.userId, request.body);
        if (account === null) return reply.code(404).send({ error: "not_found" });
        return present(account);
      },
    );

    routes.delete(
      "/v1/me",
      {
        schema: {
          operationId: "deleteMe",
          summary: "Delete your account and everything in it",
          description:
            "Send a fresh authorization code from confirming with Apple; each code works once, so every try, Try " +
            "again included, confirms with Apple first. 204 once your account and your sign-in are both gone; Nudge " +
            "is also removed from your Apple ID if Apple's revoke call succeeds (a failure is logged, and Nudge can " +
            "then stay listed there). 400 apple_code_refused: confirm with Apple again. 403 not_you: " +
            "the code is from a different Apple ID. 503 means try again. Nothing is deleted on a 400 or 403.",
          security: [{ bearerAuth: [] }],
          body: DeleteMe,
          response: { 204: z.null(), 400: DeleteRefused, 401: Unauthorized, 403: NotYou, 503: TryAgain },
        },
      },
      async (request, reply) => {
        if (deletion === null) {
          request.log.error("DELETE /v1/me refused: SUPABASE_SECRET_KEY is missing or not an sb_secret_ key");
          return reply.code(503).send({ error: "try_again" });
        }
        const owner = await deletion.appleIdOf(request.userId);
        if ("error" in owner) {
          request.log.error({ reason: owner.error }, "DELETE /v1/me: couldn't read the sign-in from Supabase");
          return reply.code(503).send({ error: "try_again" });
        }

        // Confirm with Apple, unless the sign-in is already gone (an earlier try got that far) or has no Apple account
        // behind it (a test user, Mac only). The code must be from the same Apple account as the sign-in.
        let appleRefreshToken: string | null = null;
        const appleUserId = owner.found ? owner.appleUserId : null;
        const code = request.body?.appleAuthorizationCode;
        // The sign-in is already gone (an earlier try's 204 was lost), so there's no Apple ID to compare with. Confirming
        // again still gave Apple a new grant: take it back out, then finish.
        if (!owner.found && code !== undefined && deletion.apple !== null) {
          const redeemed = await deletion.apple.redeem(code);
          if (redeemed.ok) await revokeAtApple(deletion, redeemed.refreshToken, request.log);
        }
        if (appleUserId !== null) {
          if (deletion.apple === null) {
            request.log.error("DELETE /v1/me refused: the Sign in with Apple key (APPLE_*) is missing");
            return reply.code(503).send({ error: "try_again" });
          }
          if (code === undefined) return reply.code(400).send({ error: "apple_code_needed" });
          const redeemed = await deletion.apple.redeem(code);
          if (!redeemed.ok && redeemed.reason === "refused") {
            request.log.warn({ reason: redeemed.detail }, "DELETE /v1/me: Apple refused the code");
            return reply.code(400).send({ error: "apple_code_refused" });
          }
          if (!redeemed.ok) {
            request.log.error({ reason: redeemed.detail }, "DELETE /v1/me: couldn't reach Apple");
            return reply.code(503).send({ error: "try_again" });
          }
          if (redeemed.appleUserId !== appleUserId) {
            request.log.warn("DELETE /v1/me: the Apple code is from a different Apple account");
            // Redeeming it put Nudge in that other Apple ID; take it back out.
            await revokeAtApple(deletion, redeemed.refreshToken, request.log);
            return reply.code(403).send({ error: "not_you" });
          }
          appleRefreshToken = redeemed.refreshToken;
        }

        // Your rows first: if the sign-in delete then fails, a retry with the same token finishes it.
        await users.remove(request.userId);
        // Then out of your Apple ID, before the sign-in goes: once Supabase has deleted it (even if its answer is
        // lost), a retry can no longer tell which Apple ID it was. Your data is gone either way, so a failure here is
        // logged, not answered.
        if (appleRefreshToken !== null && deletion.apple !== null) {
          await revokeAtApple(deletion, appleRefreshToken, request.log);
        }
        const result = await deletion.deleteSignIn(request.userId);
        if (!result.deleted) {
          request.log.error(
            { reason: result.reason },
            "DELETE /v1/me: the account rows are gone but Supabase didn't delete the sign-in",
          );
          return reply.code(503).send({ error: "try_again" });
        }
        // Again, in case the phone made the account again (PUT /v1/me on opening) while Supabase was deleting the sign-in.
        await users.remove(request.userId);

        return reply.code(204).send(null);
      },
    );
  };
}

async function revokeAtApple(deletion: AccountDeletion, refreshToken: string, log: FastifyBaseLogger): Promise<void> {
  if (deletion.apple === null) return;
  const revoked = await deletion.apple.revoke(refreshToken);
  if (revoked.revoked) return;
  log.error({ reason: revoked.detail }, "DELETE /v1/me: Apple didn't revoke the sign-in");
  // The person may still see Nudge in their Apple ID: worth an alert (spec F1 flow 4).
  deletion.report("Apple didn't revoke a deleted account's Sign in with Apple", revoked.detail);
}
