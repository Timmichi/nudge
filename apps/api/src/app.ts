import fastifySwagger from "@fastify/swagger";
import Fastify, { type FastifyInstance, type FastifyRequest, type FastifyServerOptions } from "fastify";
import {
  jsonSchemaTransform,
  jsonSchemaTransformObject,
  serializerCompiler,
  validatorCompiler,
} from "fastify-type-provider-zod";
import { requireSession } from "./modules/auth/plugin.js";
import { answerBadRequests } from "./modules/bad-request.js";
import { createTokenVerifier, type AuthConfig } from "./modules/auth/verify.js";
import { debugRoutes } from "./modules/debug/routes.js";
import type { FriendStore } from "./modules/friends/friends.js";
import { friendHistoryRoutes } from "./modules/friends/history-routes.js";
import { friendsRoutes } from "./modules/friends/routes.js";
import type { BubbleStore } from "./modules/today/bubbles.js";
import { todayRoutes } from "./modules/today/routes.js";
import { promiseRoutes } from "./modules/promises/routes.js";
import { changeRoutes } from "./modules/promises/change-routes.js";
import { answerRoutes } from "./modules/promises/answer-routes.js";
import { letGoRoutes } from "./modules/promises/let-go-routes.js";
import { nudgeAnswerRoutes } from "./modules/nudges/answer-routes.js";
import { rerollRoutes } from "./modules/nudges/reroll-routes.js";
import { draftRoutes } from "./modules/show-up/draft-routes.js";
import type { NoteBin } from "./modules/notes/deleted.js";
import type { LineFinder } from "./modules/notes/find.js";
import type { CloseFinder } from "./modules/notes/find-close.js";
import { findRoutes } from "./modules/notes/find-routes.js";
import type { KnowsStore } from "./modules/notes/knows.js";
import type { LineChanger } from "./modules/notes/line-change.js";
import { lineRoutes } from "./modules/notes/line-routes.js";
import type { NoteStore } from "./modules/notes/lines.js";
import type { NoteList } from "./modules/notes/list.js";
import { noteListRoutes } from "./modules/notes/list-routes.js";
import { pageRoutes } from "./modules/notes/page-routes.js";
import type { PageStore } from "./modules/notes/pages.js";
import type { PageSaver } from "./modules/notes/save-page.js";
import { noteRoutes } from "./modules/notes/routes.js";
import { defaultPingsRoute } from "./modules/reminders/default-pings.js";
import { reminderRoutes } from "./modules/reminders/routes.js";
import type { ReminderStore } from "./modules/reminders/store.js";
import type { ReminderAnswers } from "./modules/reminders/answers.js";
import { reminderAnswerRoutes } from "./modules/reminders/answer-routes.js";
import { deviceRoutes, type DeviceStore } from "./modules/reminders/devices.js";
import { previewRoute } from "./modules/regulars/preview.js";
import { regularRoutes } from "./modules/regulars/routes.js";
import type { RegularStore } from "./modules/regulars/store.js";
import type { Agent, AgentTraces } from "./modules/agent/agent.js";
import { agentRoutes, traceRoutes } from "./modules/agent/routes.js";
import { deletedRoutes } from "./modules/promises/deleted-routes.js";
import { comingUpRoutes } from "./modules/promises/coming-up.js";
import { sampleRoutes } from "./modules/debug/samples.js";
import type { NudgeMaker } from "./modules/nudges/night.js";
import { nudgeDebugRoutes } from "./modules/nudges/debug-routes.js";
import type { PretendDays } from "./modules/nudges/pretend-days.js";
import { checkInRoutes } from "./modules/checkin/routes.js";
import { streakRoutes } from "./modules/checkin/streak-routes.js";
import type { CheckInStore } from "./modules/checkin/store.js";
import type { ReadinessCheck } from "./modules/health/readiness.js";
import { healthRoutes } from "./modules/health/routes.js";
import { meRoutes, type AccountDeletion } from "./modules/me/routes.js";
import type { UserStore } from "./modules/me/users.js";

// Sign-in tokens never reach the logs (the 6 Nov incident: a token printed into a transcript).
// Fastify's request log leaves headers out anyway; this also covers any log line that includes them.
export const logRedaction = {
  paths: ["req.headers.authorization", "headers.authorization", "*.headers.authorization"],
  censor: "[redacted]",
};
// Nothing in the log keeps an address's query (Fastify starts it at ? or #): that holds what you typed in Notes search.
const withoutQuery = (url: string): string => url.replace(/[?#].*$/s, "");
export const logSerializers = {
  req: ({ method, url, host, ip }: FastifyRequest) => ({ method, url: withoutQuery(url), host, remoteAddress: ip }),
};

export interface AppConfig {
  auth: AuthConfig;
  // Account rows (users table). The server passes the real store; unit tests pass one in memory.
  users: UserStore;
  // Your friends (friends and their history tables). The server passes the real store; tests that don't use friends
  // pass one that's never called.
  friends: FriendStore;
  // Your bubbles (bubbles, bubble_members, bubble_changes), for Today and promises. The server passes the real store;
  // tests that don't use bubbles pass one that's never called.
  bubbles: BubbleStore;
  // Your notes (notes, note_lines, note_tags). The server passes the real store; tests that don't use notes pass one
  // that's never called.
  notes: NoteStore & PageStore & PageSaver & NoteBin & NoteList & LineChanger & LineFinder & CloseFinder & KnowsStore;
  // Your reminders and their pings (reminders, reminder_pings), and the phones that get them (devices). The server
  // passes the real store; tests that don't use reminders pass one that's never called.
  reminders: ReminderStore & ReminderAnswers & DeviceStore;
  // Your repeats (regulars). Tests that don't use them leave it out.
  regulars?: RegularStore;
  // The chat's Nudge (specs/010-nudge-agent). Tests that don't use it leave it out.
  agent?: Agent;
  // The agent's message steps, for the chat inspector: on the Mac and staging only (agent.ts, tracesFor). null or left out: no
  // GET /v1/debug/agent-trace route.
  traces?: AgentTraces | null;
  // Text drafts (AGENT_ENABLED, and "draft" in AGENT_JOBS when set). Tests that don't set it: on.
  draftsOn?: boolean;
  // Asks for Notes' reading call for an account (the job queue's readSoon): after a page or note line is saved,
  // a note or friend restored, and after Allow. Never waited on. Tests that don't use it leave it out.
  readSoon?: (userId: string) => void;
  // The clock, for "today" in your time zone. The server passes the real one; tests can set it.
  now: () => Date;
  // What DELETE /v1/me needs from Supabase and Apple. null when SUPABASE_SECRET_KEY isn't set: deleting then answers 503.
  deletion: AccountDeletion | null;
  // What /health/ready checks. The server passes the real database check; tests can pass their own.
  ready: ReadinessCheck;
  // The commit this server was built from (release.ts), which GET /health reports.
  commit: string;
  // Staging's own routes: POST /debug/error, which throws to prove errors reach Sentry, POST /v1/debug/sample-today
  // (specs/004-today, question G) and the nudge ones below. Only when APP_ENV is "staging" or "local".
  stagingRoutes: boolean;
  // The nightly job and pretend days, for staging's run-nudges, next-day and start-over (only with stagingRoutes).
  // Tests that don't use them leave it out.
  nudges?: { maker: NudgeMaker; days: PretendDays };
  // The check-in (F7). Tests that don't use it leave it out.
  checkIns: CheckInStore;
}

// A 204 never has a body, but a Zod schema can't say "no body", so openapi.json would promise JSON and the generated
// Swift client would wait for it. This marks every 204 response as type "null", which @fastify/swagger writes with no
// content.
function noBodyOn204(transform: typeof jsonSchemaTransform): typeof jsonSchemaTransform {
  return (input) => {
    const output = transform(input);
    const response = (output.schema as { response?: Record<string, unknown> } | undefined)?.response;
    if (response?.["204"] !== undefined) response["204"] = { type: "null", description: "No content" };
    return output;
  };
}

// Zod writes every object the server sends with "additionalProperties": false, and the generated Swift client then
// refuses an answer carrying a field it doesn't know. So a server one change ahead of the phone's build broke Today
// (2026-12-13). The answers the server sends stay open: an older build reads the fields it knows and skips the rest.
// What the phone sends is unchanged: Zod checks it on arrival and drops any field a route doesn't name.
// Keys that hold sample data, not schemas: left as written.
const dataKeys = new Set(["default", "example", "examples", "const", "enum"]);

function openObjects(schema: unknown): void {
  if (Array.isArray(schema)) {
    for (const item of schema) openObjects(item);
  } else if (schema !== null && typeof schema === "object") {
    const node = schema as Record<string, unknown>;
    if (node.additionalProperties === false) delete node.additionalProperties;
    for (const [key, value] of Object.entries(node)) if (!dataKeys.has(key)) openObjects(value);
  }
}

function openResponses(transform: typeof jsonSchemaTransform): typeof jsonSchemaTransform {
  return (input) => {
    const output = transform(input);
    openObjects((output.schema as { response?: unknown } | undefined)?.response);
    return output;
  };
}

// The shared components (Friend, Bubble) are written by transformObject, not per route.
function openComponents(transformObject: typeof jsonSchemaTransformObject): typeof jsonSchemaTransformObject {
  return (input) => {
    const output = transformObject(input);
    openObjects((output as { components?: { schemas?: unknown } }).components?.schemas);
    return output;
  };
}

// Builds the app without listening, so tests can call it with inject().
// Every route declares Zod schemas: they validate requests, shape responses, and become openapi.json.
export function buildApp(config: AppConfig, options: FastifyServerOptions = {}): FastifyInstance {
  const app = Fastify(options);
  app.setValidatorCompiler(validatorCompiler);
  app.setSerializerCompiler(serializerCompiler);
  // Fastify's own answer, whose log line would hold the whole address.
  app.setNotFoundHandler(({ method, url, log }, reply) => {
    log.info(`Route ${method}:${withoutQuery(url)} not found`);
    return reply.code(404).send({ message: `Route ${method}:${url} not found`, error: "Not Found", statusCode: 404 });
  });
  app.register(fastifySwagger, {
    openapi: {
      info: { title: "Nudge API", version: "0.1.0" },
      components: {
        securitySchemes: { bearerAuth: { type: "http", scheme: "bearer", bearerFormat: "JWT" } },
      },
    },
    transform: openResponses(noBodyOn204(jsonSchemaTransform)),
    // Schemas with a .meta({ id }) become shared components (Friend), referenced from each route.
    transformObject: openComponents(jsonSchemaTransformObject),
  });
  const readSoon = config.readSoon ?? (() => undefined);
  app.register(healthRoutes(config.ready, config.commit));
  // Every route below needs a valid session.
  app.register(
    requireSession(createTokenVerifier(config.auth), (signedIn) => {
      answerBadRequests(signedIn);
      meRoutes(config.users, config.deletion, config.now)(signedIn);
      friendsRoutes(config.friends, config.users, config.now, readSoon, config.checkIns)(signedIn);
      friendHistoryRoutes(config.friends, config.users, config.now, config.checkIns)(signedIn);
      todayRoutes(config.bubbles, config.users, config.now, config.checkIns, config.reminders)(signedIn);
      promiseRoutes(config.bubbles, config.users, config.now)(signedIn);
      changeRoutes(config.bubbles, config.users, config.now, config.checkIns)(signedIn);
      answerRoutes(config.bubbles, config.users, config.now, config.checkIns)(signedIn);
      letGoRoutes(config.bubbles, config.users, config.now)(signedIn);
      nudgeAnswerRoutes(config.bubbles, config.users, config.now, config.checkIns)(signedIn);
      rerollRoutes(config.bubbles, config.users, config.now)(signedIn);
      draftRoutes(config.bubbles, config.users, config.now, config.draftsOn ?? true)(signedIn);
      noteRoutes(config.notes, config.users, config.now, readSoon)(signedIn);
      noteListRoutes(config.notes, config.users, config.now, readSoon)(signedIn);
      pageRoutes(config.notes, config.users, config.now, readSoon)(signedIn);
      lineRoutes(config.notes, config.users, readSoon)(signedIn);
      findRoutes(config.notes, config.users, config.now)(signedIn);
      defaultPingsRoute(config.users, config.now)(signedIn);
      reminderRoutes(config.reminders, config.users, config.now)(signedIn);
      reminderAnswerRoutes(config.reminders, config.users, config.now, config.regulars)(signedIn);
      deviceRoutes(config.reminders, config.users)(signedIn);
      previewRoute(config.users, config.now)(signedIn);
      if (config.regulars !== undefined) regularRoutes(config.regulars, config.users, config.now)(signedIn);
      if (config.agent !== undefined) signedIn.register(agentRoutes(config.agent, config.users, config.now, readSoon));
      if (config.traces != null) traceRoutes(config.traces)(signedIn);
      deletedRoutes(config.bubbles, config.friends, config.reminders, config.notes, config.users, config.now)(signedIn);
      comingUpRoutes(config.bubbles, config.users, config.now, config.reminders, config.regulars)(signedIn);
      checkInRoutes(config.checkIns, config.users, config.now)(signedIn);
      streakRoutes(config.checkIns, config.users, config.now)(signedIn);
      if (config.stagingRoutes) sampleRoutes(config.bubbles, config.users, config.now)(signedIn);
      if (config.stagingRoutes && config.nudges !== undefined) {
        nudgeDebugRoutes(config.nudges.maker, config.nudges.days, config.users, config.now, config.checkIns)(signedIn);
      }
    }),
  );
  if (config.stagingRoutes) app.register(debugRoutes);
  return app;
}
