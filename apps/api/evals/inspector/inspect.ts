// The chat inspector: try Nudge's chat on this Mac without the phone, and see each step of a message. Usage, from the
// repo root, with Docker Desktop running:
//   pnpm --filter @nudge/api inspect
// It starts the local Postgres, our real API with the real model (the eval key, as the evals use it) and a page on
// http://127.0.0.1:3150. Staging mode (the page's switch) sends the messages to staging instead, as you, with the sign-in
// Nudge Staging copies (staging.ts). The API restarts on every saved change, so a change to a rule or to Nudge's instructions shows
// on the next message. The page listens on this Mac only; the API listens as `pnpm dev`'s does, on this Mac's network
// too, with sign-ins only this process can make. What you type goes to the local API and from there to Anthropic, as
// on the phone, and is kept nowhere else. Ctrl-C stops it all.
import { spawnSync } from "node:child_process";
import { randomUUID } from "node:crypto";
import { mkdirSync, readFileSync } from "node:fs";
import { createServer, type IncomingMessage, type ServerResponse } from "node:http";
import { join } from "node:path";
import pg from "pg";
import { signUp, turnsAfter, type Account, type Card, type Reply, type Turn } from "../client.js";
import type { Called, TellTrace } from "../../src/modules/ai/tell.js";
import { apiDir, evalKey, fakeSupabase, prepareDatabase, startApi } from "../harness.js";
import { forgetToken, RAN_OUT, saveToken, savedToken, signInToStaging, type StagingSignIn } from "./staging.js";
import { costOf, stepsOf } from "./steps.js";

const PAGE_PORT = 3150;
const API_PORT = 3151;
const PAGE = `http://127.0.0.1:${String(PAGE_PORT)}`;
// The most turns the chat sends (POST /v1/agent/messages takes 10).
const TURNS_MAX = 10;

// One message and what came of it: the trace is null when the AI wasn't called (stopped by the gate first).
interface Entry {
  said: string;
  reply: Reply;
  trace: TellTrace | null;
  // What our code did with the AI's form, one line a step (steps.ts); null with no trace.
  steps: string[] | null;
  // What each call in the trace cost, in its order.
  costs: { rounds: string[]; empty: string | null; answer: string; screen: string } | null;
  // Each call's tokens and cost: as ai_calls logged them on the Mac; worked out from the trace's tokens on staging,
  // whose database this Mac can't read.
  calls: { purpose: string; result: string; inputTokens: number; outputTokens: number; costUsd: string }[];
}

// The open conversation: its account (a fresh one per conversation), the turns and open cards the next message sends.
interface Chat {
  account: Account;
  turns: Turn[];
  open: Card[];
  entries: Entry[];
  // The account's Nudge day, as the API last said it: Next day moves it.
  today: string;
}

// Local: a test account on this Mac. Staging: your own account, while its sign-in lasts.
type Mode = "local" | "staging";

// What was started, to stop on every way out: Ctrl-C, or a failure after the API is up (it holds the eval key).
const started: (() => Promise<unknown>)[] = [];
const stopAll = () => Promise.all(started.map((stop) => stop()));

async function main(): Promise<void> {
  const key = evalKey();
  if (key === null) throw new Error("No eval key: put the line ANTHROPIC_EVAL_KEY=... in ~/.config/nudge/eval.env.");
  const up = spawnSync("pnpm", ["db:up"], { cwd: apiDir, encoding: "utf8" });
  if (up.status !== 0) throw new Error(`Couldn't start the local Postgres. Is Docker Desktop running?\n${up.stderr}`);
  const databaseUrl = "postgresql://nudge:nudge-local-only@127.0.0.1:54329/nudge_inspector";
  await prepareDatabase(databaseUrl);
  const outDir = join(apiDir, "evals/results");
  mkdirSync(outDir, { recursive: true });
  const supabase = await fakeSupabase();
  started.push(() => new Promise((resolve) => supabase.server.close(resolve)));
  const pool = new pg.Pool({ connectionString: databaseUrl, max: 2 });
  started.push(() => pool.end());
  const api = await startApi({
    port: API_PORT,
    databaseUrl,
    supabaseUrl: supabase.url,
    anthropicKey: key,
    logPath: join(outDir, "inspect-api.log"),
    watch: true,
  });
  started.push(api.stop);
  const newChat = async (names?: string[]): Promise<Chat> => {
    const account = await signUp(api.url, supabase.signIn, pool, names?.map((firstName) => ({ firstName })));
    return { account, turns: [], open: [], entries: [], today: account.today() };
  };
  const local = { chat: await newChat() };
  let mode: Mode = "local";
  // Staging's conversation while its sign-in works, and what the page says about the sign-in otherwise.
  let staging: (StagingSignIn & { chat: Chat }) | null = null;
  let stagingProblem: string | null = null;

  // Signs in with this token, keeping it for the next start when it works. One staging turns away is forgotten; one
  // staging didn't answer about is kept to try again.
  async function useToken(token: string): Promise<void> {
    const signedIn = await signInToStaging(token, new Date());
    if ("problem" in signedIn) {
      staging = null;
      stagingProblem = signedIn.problem;
      if (!signedIn.keep) forgetToken();
      return;
    }
    saveToken(token);
    staging = { ...signedIn, chat: { account: signedIn.account, turns: [], open: [], entries: [], today: signedIn.today } };
    stagingProblem = null;
  }
  // Staging's sign-in has run out: back to the paste box, and the saved file goes.
  function ranOut(): void {
    staging = null;
    stagingProblem = RAN_OUT;
    forgetToken();
  }
  // In staging mode, a sign-in past its time is turned away here rather than sent.
  const stillSignedIn = (): boolean => {
    if (mode === "staging" && staging !== null && staging.until <= new Date()) ranOut();
    return mode === "local" || staging !== null;
  };
  const chat = (): Chat | null => (mode === "local" ? local.chat : (staging?.chat ?? null));

  // What the page shows besides the steps: the mode, the friends, today, and the open cards with their refs. Never
  // the staging sign-in itself: only when it runs out.
  const state = () => {
    const now = chat();
    return {
      mode,
      staging: { signedIn: staging !== null, until: staging?.until.toISOString() ?? null, problem: stagingProblem },
      today: now?.today ?? null,
      friends: now === null ? [] : [...now.account.names].map(([id, name]) => ({ id, name })),
      open: now?.open ?? [],
      entries: now?.entries ?? [],
    };
  };

  async function say(text: string): Promise<void> {
    const now = chat();
    if (now === null || !stillSignedIn()) return;
    if (mode === "local") await apiReady(api.url);
    const reply = await now.account.tell(text, now.turns, now.open);
    if (reply.status === 401 && mode === "staging") {
      ranOut();
      return;
    }
    const traced = await now.account.call("GET", `/v1/debug/agent-trace/${reply.actionId}`);
    // A staging from before the look-ups sends no rounds, and nothing about an empty call.
    const kept = traced.json as unknown as Omit<TellTrace, "rounds" | "empty"> & Partial<TellTrace>;
    const trace: TellTrace | null = traced.status === 200 ? { ...kept, rounds: kept.rounds ?? [], empty: kept.empty ?? null } : null;
    const steps = trace === null ? null : stepsOf(trace, now.account.names);
    const costs = trace === null ? null : {
      rounds: trace.rounds.map(costOf),
      empty: trace.empty === null ? null : costOf(trace.empty),
      answer: costOf(trace.answer),
      screen: costOf(trace.screen),
    };
    const calls = mode === "local" ? (await pool.query<Entry["calls"][number]>(
      `select purpose, result, input_tokens as "inputTokens", output_tokens as "outputTokens", cost_usd::text as "costUsd"
       from ai_calls where action_id = $1 order by purpose`,
      [reply.actionId],
    )).rows : costsOf(trace);
    now.turns = [...now.turns, ...turnsAfter(text, reply, now.account.names, () => false)].slice(-TURNS_MAX);
    now.open = placed(now.open, reply.cards);
    now.entries.push({ said: text, reply, trace, steps, costs, calls });
  }

  const server = createServer((request, response) => {
    answer(request, response).then(
      (sent) => {
        if (sent !== null) send(response, sent[0], sent[1]);
      },
      (error: unknown) => {
        send(response, 500, { error: error instanceof Error ? error.message : String(error) });
      },
    );
  });
  // The page's files (answered here, null) or a JSON answer: [status, body].
  async function answer(request: IncomingMessage, response: ServerResponse): Promise<[number, unknown] | null> {
    // Only this page, from this Mac: another site open in the browser can't send messages and spend on the key.
    if (request.headers.host !== `127.0.0.1:${String(PAGE_PORT)}`) return [403, { error: `Open it at ${PAGE}.` }];
    if (request.method === "GET" && (request.url === "/" || request.url === "/page.js")) {
      page(response, request.url === "/" ? "index.html" : "page.js");
      return null;
    }
    if (request.method === "GET" && request.url === "/state") return [200, state()];
    if (request.method !== "POST" || request.headers["content-type"] !== "application/json") return [404, { error: "not_found" }];
    const body = JSON.parse(await read(request)) as { text?: unknown; mode?: unknown; token?: unknown; names?: string[] };
    const now = chat();
    if (request.url === "/say" && typeof body.text === "string" && body.text.trim() !== "") await say(body.text.trim());
    else if (request.url === "/mode" && (body.mode === "local" || body.mode === "staging")) {
      mode = body.mode;
      const token = savedToken();
      if (mode === "staging" && staging === null && token !== null) await useToken(token);
    } else if (request.url === "/staging-sign-in" && typeof body.token === "string" && body.token.trim() !== "") await useToken(body.token.trim());
    else if (request.url === "/new" && mode === "local") local.chat = await newChat(body.names);
    else if (request.url === "/new" && staging !== null) staging.chat = { ...staging.chat, turns: [], open: [], entries: [] };
    else if (request.url === "/next-day" && now !== null && stillSignedIn()) {
      const moved = await now.account.call("POST", "/v1/debug/next-day");
      if (moved.status === 401 && mode === "staging") ranOut();
      else if (moved.status === 200) now.today = moved.json.today as string;
      else return [moved.status, { error: `Next day answered ${String(moved.status)}.` }];
    } else return [404, { error: "not_found" }];
    return [200, state()];
  }

  server.once("error", (error) => {
    console.error(`The page couldn't start on port ${String(PAGE_PORT)}: ${error.message}. Is the inspector already running?`);
    void stopAll().then(() => process.exit(1));
  });
  server.listen(PAGE_PORT, "127.0.0.1", () => {
    console.log(`The chat inspector is on ${PAGE}. The API restarts when you save a change. Ctrl-C stops it.`);
    spawnSync("open", [PAGE]);
  });
  for (const signal of ["SIGINT", "SIGTERM"] as const) {
    process.once(signal, () => {
      server.close();
      void stopAll().then(() => process.exit(0));
    });
  }
}

// The open cards after an answer, as the app places them (ChatStore.place): a card naming an open card's ref takes
// its place; any other is new and gets a ref of its own. Ideas aren't open cards.
function placed(open: Card[], answered: Card[]): Card[] {
  const next = [...open];
  for (const card of answered) {
    const at = card.ref === undefined ? -1 : next.findIndex((o) => o.ref === card.ref && o.kind === card.kind);
    if (at === -1) next.push({ ...card, ref: randomUUID() });
    else next[at] = card;
  }
  return next;
}

// A staging message's cost, from the trace's tokens at our prices (calls.ts), since this Mac can't read staging's
// ai_calls. None without a trace (staging not yet running the trace route, or the gate stopped it first).
function costsOf(trace: TellTrace | null): Entry["calls"] {
  if (trace === null) return [];
  const row = (purpose: string, result: string, call: Called) => ({
    purpose,
    result,
    inputTokens: call.inputTokens + call.cacheWriteTokens + call.cacheReadTokens,
    outputTokens: call.outputTokens,
    costUsd: costOf(call),
  });
  return [
    ...trace.rounds.map((round) => row("look_up", "ok", round)),
    ...(trace.empty === null ? [] : [row("look_up", "bad_answer", trace.empty)]),
    row("tell", trace.result, trace.answer),
    row("screen", trace.screen.result, trace.screen),
  ];
}

// After a saved change the API restarts: wait for it, up to 20 seconds, before sending.
async function apiReady(url: string): Promise<void> {
  for (let waited = 0; waited < 20_000; waited += 250) {
    try {
      if ((await fetch(`${url}/health`)).ok) return;
    } catch {
      // Restarting.
    }
    await new Promise((resolve) => setTimeout(resolve, 250));
  }
  throw new Error("The API didn't come back within 20 seconds after a change. Its log: apps/api/evals/results/inspect-api.log");
}

function page(response: ServerResponse, file: "index.html" | "page.js"): void {
  const type = file === "page.js" ? "text/javascript" : "text/html";
  response.writeHead(200, { "content-type": `${type}; charset=utf-8`, "cache-control": "no-store" });
  response.end(readFileSync(new URL(file, import.meta.url)));
}

function send(response: ServerResponse, status: number, json: unknown): void {
  response.writeHead(status, { "content-type": "application/json" }).end(JSON.stringify(json));
}

function read(request: IncomingMessage): Promise<string> {
  return new Promise((resolve, reject) => {
    let text = "";
    request.on("data", (chunk: Buffer) => (text += chunk.toString("utf8")));
    request.on("end", () => { resolve(text); });
    request.on("error", reject);
  });
}

main().catch(async (error: unknown) => {
  console.error(error instanceof Error ? error.message : error);
  await stopAll();
  process.exit(1);
});
