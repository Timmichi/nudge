import { fileURLToPath } from "node:url";
import { buildApp, logRedaction, logSerializers } from "./app.js";
import { createDatabasePool } from "./db.js";
import { secureSupabaseUrl } from "./modules/auth/supabase-url.js";
import { testSignInAllowed } from "./modules/auth/verify.js";
import { stagingRoutesAllowed } from "./modules/debug/routes.js";
import { databaseReadiness } from "./modules/health/readiness.js";
import { startJobs, type Jobs } from "./modules/jobs/boss.js";
import { appleKeyFrom, appleSignIn } from "./modules/me/apple.js";
import { supabaseAppleIdOf, supabaseSignInDeleter, usableSecretKey } from "./modules/me/supabase-admin.js";
import { createUserStore } from "./modules/me/users.js";
import { createFriendStore } from "./modules/friends/friends.js";
import { createBubbleStore } from "./modules/today/bubbles.js";
import { createNoteBin } from "./modules/notes/deleted.js";
import { createLineFinder } from "./modules/notes/find.js";
import { createCloseFinder } from "./modules/notes/find-close.js";
import { createKnowsStore } from "./modules/notes/knows.js";
import { createLineChanger } from "./modules/notes/line-change.js";
import { createNoteStore } from "./modules/notes/lines.js";
import { createNoteList } from "./modules/notes/list.js";
import { createPageStore } from "./modules/notes/pages.js";
import { createPageSaver } from "./modules/notes/save-page.js";
import { createReminderStore } from "./modules/reminders/store.js";
import { createReminderAnswers } from "./modules/reminders/answers.js";
import { createDeviceStore } from "./modules/reminders/devices.js";
import { apns, apnsKeyFrom } from "./modules/reminders/apns.js";
import { sendPings } from "./modules/reminders/pings.js";
import { sendOwnNotes } from "./modules/reminders/own-notes.js";
import { wipeRecentlyDeleted } from "./modules/promises/wipe.js";
import { anthropicFrom } from "./modules/ai/nudges.js";
import { createAgent, jobEnabled, tracesFor } from "./modules/agent/agent.js";
import { forgetOldWords } from "./modules/ai/calls.js";
import { fillVectors } from "./modules/ai/note-vectors.js";
import { readLines } from "./modules/ai/read-lines.js";
import { voyageFrom } from "./modules/ai/voyage.js";
import { createNudgeMaker } from "./modules/nudges/night.js";
import { pretendDays } from "./modules/nudges/pretend-days.js";
import { checkInStore } from "./modules/checkin/store.js";
import { buildCommit } from "./release.js";
import { flushSentry, initSentry, reportProblem } from "./sentry.js";

// First, so Sentry's Fastify integration hooks into the app created below.
const sentry = initSentry(process.env);

function required(name: string, example: string): string {
  const value = process.env[name];
  if (value === undefined || value === "") throw new Error(`${name} is not set. ${example}`);
  return value;
}

// HTTPS only: the secret key and the sign-in keys travel there.
const supabaseUrl = secureSupabaseUrl(
  required("SUPABASE_URL", "It is the Supabase project's URL, e.g. https://abcd.supabase.co."),
);
const databaseUrl = required("DATABASE_URL", "It is the Postgres connection string Railway provides.");
const port = Number(process.env.PORT ?? 3000);
// Optional, so a server without them still starts; deleting an account then answers 503 (logged) until they're set.
const supabaseSecretKey = usableSecretKey(process.env.SUPABASE_SECRET_KEY);
const appleKey = appleKeyFrom(process.env);

const pool = createDatabasePool(databaseUrl);
const stagingRoutes = stagingRoutesAllowed(process.env);
// Without ANTHROPIC_API_KEY every rhythm nudge comes from the hand-written list.
const ai = anthropicFrom(process.env, reportProblem);
// Without VOYAGE_API_KEY nothing goes to Voyage AI, and Notes search goes by words alone.
const voyage = voyageFrom(process.env);
const nudges = createNudgeMaker(pool, ai, { pretendDays: stagingRoutes });
const checkIns = checkInStore(pool, { pretendDays: stagingRoutes });
// The migrations folder ships next to the code: apps/api/prisma/migrations from src/ or dist/.
const migrationsDir = fileURLToPath(new URL("../prisma/migrations", import.meta.url));
const databaseReady = databaseReadiness(pool, migrationsDir, (error) => {
  app.log.warn({ err: error }, "readiness check failed");
});

// Never the search's words, only what went wrong.
const closeFailed = (message: string, reason: string): void => {
  app.log.error({ reason }, message);
  reportProblem(message, reason);
};
// Filled in once the job queue has started, below; until then /health/ready reports jobs_not_running.
const queue: { jobs?: Jobs } = {};
const allowTestUsers = testSignInAllowed(process.env);
const friends = createFriendStore(pool);
const users = createUserStore(pool, { pretendDays: stagingRoutes });
// The chat inspector's traces: on the Mac and staging only (APP_ENV local or staging), never on production.
const traces = tracesFor(process.env);
const app = buildApp(
  {
    auth: { supabaseUrl, allowTestUsers },
    users,
    friends,
    bubbles: createBubbleStore(pool, ai),
    notes: { ...createNoteStore(pool), ...createPageStore(pool), ...createPageSaver(pool), ...createNoteBin(pool), ...createNoteList(pool), ...createLineChanger(pool), ...createLineFinder(pool), ...createCloseFinder(pool, voyage, closeFailed), ...createKnowsStore(pool) },
    reminders: { ...createReminderStore(pool), ...createReminderAnswers(pool), ...createDeviceStore(pool) },
    agent: createAgent(pool, ai, {
      on: { tell: jobEnabled(process.env, "tell"), tidy: jobEnabled(process.env, "tidy") },
      friends,
      users,
      traces,
    }),
    traces,
    draftsOn: jobEnabled(process.env, "draft"),
    // Never waited on: a save answers at once, and a failed ask is reported (the next save asks again).
    readSoon: (userId) => {
      queue.jobs?.readSoon(userId).catch((error: unknown) => {
        app.log.error({ err: error, userId }, "asking for the reading call failed");
        reportProblem("asking for Notes' reading call failed", error instanceof Error ? error.message : String(error));
      });
    },
    now: () => new Date(),
    deletion:
      supabaseSecretKey === null
        ? null
        : {
            deleteSignIn: supabaseSignInDeleter(supabaseUrl, supabaseSecretKey),
            appleIdOf: supabaseAppleIdOf(supabaseUrl, supabaseSecretKey),
            apple: appleKey === null ? null : appleSignIn(appleKey),
            report: reportProblem,
          },
    commit: buildCommit(process.env),
    stagingRoutes,
    nudges: { maker: nudges, days: pretendDays(pool) },
    checkIns,
    ready: async () => {
      const missing = await databaseReady();
      if (queue.jobs?.running() !== true) missing.push("jobs_not_running");
      return missing;
    },
  },
  { logger: { redact: logRedaction, serializers: logSerializers } },
);

// An idle connection the database drops (restart, failover) must not crash the server: log it, and
// /health/ready reports database_unreachable until the database answers again.
pool.on("error", (error) => {
  app.log.warn({ err: error }, "database connection dropped");
});
// Apple's push service, with the APNs key (APNS_KEY_ID, APNS_PRIVATE_KEY, APPLE_TEAM_ID, APPLE_CLIENT_ID); without all
// of them, pings aren't sent (warned below) and wait in the tray.
const apnsKey = apnsKeyFrom(process.env);
const push = apnsKey === null ? null : apns(apnsKey);
app.addHook("onClose", async () => {
  try {
    push?.close();
    await queue.jobs?.stop();
    await pool.end();
  } finally {
    // Even if closing failed: the errors still queued are often the ones that explain it.
    await flushSentry();
  }
});

// Start the job queue before taking traffic; if it can't start, the process exits and the deploy fails.
queue.jobs = await startJobs(
  databaseUrl,
  (error) => {
    app.log.error({ err: error }, "job queue error");
  },
  async () => {
    try {
      const { promises, friends, reminders, notes, skipped } = await wipeRecentlyDeleted(pool, new Date());
      app.log.info({ promises, friends, reminders, notes }, "wiped promises, friends, reminders and notes 30 days in Recently deleted");
      // The agent's words, 14 days on (specs/010-nudge-agent, decision 10).
      const calls = await forgetOldWords(pool, new Date());
      app.log.info({ calls }, "emptied the words of AI calls 14 days old");
      // Someone's time zone that Postgres doesn't know: their Recently deleted is never wiped until it's fixed.
      if (skipped > 0) {
        reportProblem("Recently deleted not wiped: unknown time zones", `${String(skipped)} promises and friends skipped`);
      }
    } catch (error) {
      // pg-boss keeps a failed job's error to itself: say so here, then let it retry.
      app.log.error({ err: error }, "the hourly wipe (Recently deleted, old AI words) failed");
      reportProblem("the hourly wipe (Recently deleted, old AI words) failed", error instanceof Error ? error.message : String(error));
      throw error;
    }
  },
  async () => {
    // Waits a minute before trying Claude again for those whose call failed. One person's error is reported and the
    // others go on; theirs is tried next hour. Its message and stack only: a database error's other fields (its
    // detail) can hold the row, with someone's titles.
    await nudges.runNight(
      () => new Date(),
      (ms) => new Promise((resolve) => setTimeout(resolve, ms)),
      (error, userId) => {
        const reason = error instanceof Error ? `${error.name}: ${error.message}` : "unknown error";
        app.log.error({ userId, reason, stack: error instanceof Error ? error.stack : undefined }, "making nudges failed");
        reportProblem("making one person's nudges failed", `${reason} (account ${userId})`);
      },
    );
  },
  // One person's error is reported and the others go on; theirs is tried next hour. Message and stack only, as above.
  () =>
    checkIns.settleEveryone(new Date(), (error, userId) => {
      const reason = error instanceof Error ? `${error.name}: ${error.message}` : "unknown error";
      app.log.error({ userId, reason, stack: error instanceof Error ? error.stack : undefined }, "settling failed");
      reportProblem("settling one person's days failed", `${reason} (account ${userId})`);
    }),
  async () => {
    if (push === null) return;
    // Pings, then Nudge's own notifications (the review, still open, the check-in warning), each on its own, so one
    // failing never stops the other (from /code-review). A phone Apple didn't take is reported once a run, with the
    // first reason.
    const now = new Date();
    const run = async (what: string, send: () => Promise<{ sent: number; failed: string[] }>): Promise<Error | null> => {
      let result;
      try {
        result = await send();
      } catch (error) {
        // pg-boss keeps a failed job's error to itself: say so here. The next minute's run tries again.
        app.log.error({ err: error }, `sending ${what} failed`);
        reportProblem(`sending ${what} failed`, error instanceof Error ? error.message : String(error));
        return error instanceof Error ? error : new Error(String(error));
      }
      if (result.sent > 0) app.log.info({ sent: result.sent }, `sent ${what}`);
      const [first] = result.failed;
      if (first !== undefined) {
        app.log.warn({ failed: result.failed.length, first }, `some ${what} weren't taken by Apple`);
        reportProblem(`some ${what} weren't taken by Apple`, `${String(result.failed.length)} failed, first: ${first}`);
      }
      return null;
    };
    const pingsError = await run("pings", () => sendPings(pool, push, now));
    // One person's error is reported and the others go on, as for settling. Message and stack only, as above.
    const ownError = await run("Nudge's own notifications", () =>
      sendOwnNotes(pool, push, now, (error, userId) => {
        const reason = error instanceof Error ? `${error.name}: ${error.message}` : "unknown error";
        app.log.error({ userId, reason, stack: error instanceof Error ? error.stack : undefined }, "one person's notification failed");
        reportProblem("sending one person's own notification failed", `${reason} (account ${userId})`);
      }),
    );
    const error = pingsError ?? ownError;
    if (error !== null) throw error;
  },
  // Notes' reading call for one person, then their lines' numbers for Notes search, each on its own, so one failing never
  // stops the other. True when either has more to do. Message and stack only, as above: never the lines.
  async (userId) => {
    const more = async (what: string, run: () => Promise<boolean>): Promise<boolean> => {
      try {
        return await run();
      } catch (error) {
        const reason = error instanceof Error ? `${error.name}: ${error.message}` : "unknown error";
        app.log.error({ userId, reason, stack: error instanceof Error ? error.stack : undefined }, `${what} failed`);
        reportProblem(`${what} failed`, `${reason} (account ${userId})`);
        return false;
      }
    };
    const toRead = await more("reading one person's note lines", async () =>
      (await readLines(ai, pool, userId, new Date(), jobEnabled(process.env, "read"))) === "more");
    const toNumber = await more("getting the numbers for one person's note lines", () => fillVectors(voyage, pool, userId));
    return toRead || toNumber;
  },
);
if (push === null) {
  app.log.warn("APNs is off: APNS_KEY_ID, APNS_PRIVATE_KEY, APPLE_TEAM_ID or APPLE_CLIENT_ID is missing. Pings aren't sent.");
}
if (sentry.on) {
  app.log.info({ environment: sentry.environment, release: sentry.release }, "Sentry is on");
} else {
  app.log.warn(`Sentry is off: ${sentry.reason}. Errors are only logged here.`);
}
if (supabaseSecretKey === null) {
  app.log.warn("SUPABASE_SECRET_KEY is missing or not an sb_secret_ key: deleting an account answers 503 until it's set.");
}
if (allowTestUsers) {
  app.log.warn("Test users are allowed (ALLOW_TEST_SIGN_IN=true, APP_ENV=local). This must only happen on a Mac.");
} else if (process.env.ALLOW_TEST_SIGN_IN !== undefined) {
  app.log.warn("ALLOW_TEST_SIGN_IN is set but test users are refused: they need ALLOW_TEST_SIGN_IN=true and APP_ENV=local.");
}
await app.listen({ port, host: "0.0.0.0" });

// Railway sends SIGTERM when it replaces this deploy: stop taking requests, stop the queue, close the pool.
for (const signal of ["SIGTERM", "SIGINT"] as const) {
  process.once(signal, () => {
    app.log.info({ signal }, "shutting down");
    app.close().then(
      () => process.exit(0),
      (error: unknown) => {
        app.log.error({ err: error }, "shutdown failed");
        process.exit(1);
      },
    );
  });
}
