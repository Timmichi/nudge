// The evals' stage (specs/010-nudge-agent, "Tests"): our real API on this Mac, on its own database, signed in the way
// the test sign-in signs in, with friends made through the API. Every message goes through POST /v1/agent/messages,
// so a case checks the prompt, the answer checks and the cards together, as the app gets them.
import { spawn, spawnSync } from "node:child_process";
import { randomUUID } from "node:crypto";
import { createWriteStream, readFileSync } from "node:fs";
import { homedir } from "node:os";
import { join } from "node:path";
import { createServer, type Server } from "node:http";
import { connect } from "node:net";
import { fileURLToPath } from "node:url";
import { exportJWK, generateKeyPair, SignJWT } from "jose";
import pg from "pg";

export const apiDir = fileURLToPath(new URL("..", import.meta.url));

// The eval key, from the environment or the file Tim keeps it in. It goes to the API process and the judge, never
// printed.
export function evalKey(): string | null {
  const fromEnv = process.env.ANTHROPIC_EVAL_KEY;
  if (fromEnv !== undefined && fromEnv !== "") return fromEnv;
  try {
    const line = readFileSync(join(homedir(), ".config/nudge/eval.env"), "utf8")
      .split("\n")
      .find((l) => l.startsWith("ANTHROPIC_EVAL_KEY="));
    const key = line?.slice("ANTHROPIC_EVAL_KEY=".length).trim().replace(/^["']|["']$/g, "");
    return key === undefined || key === "" ? null : key;
  } catch {
    return null;
  }
}

export function listen(server: Server): Promise<number> {
  return new Promise((resolve, reject) => {
    server.once("error", reject);
    server.listen(0, "127.0.0.1", () => {
      const address = server.address();
      if (address === null || typeof address === "string") reject(new Error("The stand-in server has no port."));
      else resolve(address.port);
    });
  });
}

export const close = (server: Server): Promise<void> => new Promise((resolve) => server.close(() => { resolve(); }));

// Supabase's sign-in, standing in on this Mac: its public keys, and anonymous sign-ins as Supabase makes them for the
// test sign-in. The API accepts them only with ALLOW_TEST_SIGN_IN=true and APP_ENV=local, as on `pnpm dev`. Nothing
// reaches staging's Supabase.
export async function fakeSupabase(): Promise<{ url: string; signIn: () => Promise<{ id: string; token: string }>; server: Server }> {
  const { publicKey, privateKey } = await generateKeyPair("ES256");
  const keys = JSON.stringify({ keys: [{ ...(await exportJWK(publicKey)), kid: "evals", alg: "ES256", use: "sig" }] });
  const server = createServer((request, response) => {
    if (request.url === "/auth/v1/.well-known/jwks.json") response.writeHead(200, { "content-type": "application/json" }).end(keys);
    else response.writeHead(404).end();
  });
  const url = `http://127.0.0.1:${String(await listen(server))}`;
  const signIn = async () => {
    const id = randomUUID();
    const token = await new SignJWT({ is_anonymous: true, role: "authenticated", amr: [{ method: "anonymous" }] })
      .setProtectedHeader({ alg: "ES256", kid: "evals" })
      .setIssuer(`${url}/auth/v1`)
      .setAudience("authenticated")
      .setSubject(id)
      .setIssuedAt()
      .setExpirationTime("3h")
      .sign(privateKey);
    return { id, token };
  };
  return { url, signIn, server };
}

// Makes the evals' database if it's missing and applies the migrations. Only a database on this computer: the evals
// never touch staging or production.
export async function prepareDatabase(databaseUrl: string): Promise<void> {
  const url = new URL(databaseUrl);
  const name = url.pathname.slice(1);
  if (!["127.0.0.1", "localhost"].includes(url.hostname)) {
    throw new Error("The evals only run on a database on this computer (127.0.0.1 or localhost).");
  }
  if (!/^[a-z0-9_]+$/.test(name)) throw new Error(`The database name "${name}" should be lowercase letters, digits and _.`);
  url.pathname = "/postgres";
  const admin = new pg.Client({ connectionString: url.toString() });
  try {
    await admin.connect();
  } catch (error) {
    throw new Error(`Can't reach Postgres at ${url.host}. Start it with: pnpm --filter @nudge/api db:up`, { cause: error });
  }
  try {
    const found = await admin.query("select 1 from pg_database where datname = $1", [name]);
    if (found.rowCount === 0) await admin.query(`create database ${name}`);
  } finally {
    await admin.end();
  }
  const migrated = spawnSync("pnpm", ["exec", "prisma", "migrate", "deploy"], {
    cwd: apiDir,
    env: { PATH: process.env.PATH, HOME: process.env.HOME, DATABASE_URL: databaseUrl },
    encoding: "utf8",
  });
  if (migrated.status !== 0) throw new Error(`The migrations failed:\n${migrated.stdout}${migrated.stderr}`);
}

const portFree = (port: number): Promise<boolean> =>
  new Promise((resolve) => {
    const socket = connect(port, "127.0.0.1");
    socket.once("connect", () => { socket.destroy(); resolve(false); });
    socket.once("error", () => { resolve(true); });
  });

export interface RunningApi {
  url: string;
  stop: () => Promise<void>;
}

// Starts src/server.ts as `pnpm dev` does (test sign-in allowed, APP_ENV=local), with only the settings named here:
// nothing else from this shell (no Sentry, no other Anthropic address) reaches it. The model's key goes to the API as
// ANTHROPIC_API_KEY, the name the server reads, and nowhere else. Its log goes to `logPath`. With `watch` it restarts
// on every saved change, as `pnpm dev` does (the chat inspector).
// Whether this server's chat takes the open cards with refs: `cards` in tellNudge's request (openapi.json). Until it
// does, follow-ups send turns alone and the app's word match decides which card a change lands on.
export function takesCards(): boolean {
  const spec = JSON.parse(readFileSync(`${apiDir}openapi.json`, "utf8")) as {
    paths: Record<string, { post?: { requestBody?: { content: Record<string, { schema: { properties?: object } }> } } }>;
  };
  const request = spec.paths["/v1/agent/messages"]?.post?.requestBody?.content["application/json"]?.schema;
  return request?.properties !== undefined && "cards" in request.properties;
}

export async function startApi(options: {
  port: number;
  databaseUrl: string;
  supabaseUrl: string;
  anthropicKey: string;
  anthropicUrl?: string;
  logPath: string;
  watch?: boolean;
  // The AI jobs left on (AGENT_JOBS); all of them when left out.
  agentJobs?: string;
}): Promise<RunningApi> {
  if (!(await portFree(options.port))) throw new Error(`Port ${String(options.port)} is in use. Stop what runs there, or pass --port.`);
  const env: Record<string, string> = {
    PATH: process.env.PATH ?? "",
    HOME: process.env.HOME ?? "",
    APP_ENV: "local",
    ALLOW_TEST_SIGN_IN: "true",
    PORT: String(options.port),
    DATABASE_URL: options.databaseUrl,
    SUPABASE_URL: options.supabaseUrl,
    ANTHROPIC_API_KEY: options.anthropicKey,
    ...(options.anthropicUrl === undefined ? {} : { ANTHROPIC_BASE_URL: options.anthropicUrl }),
    ...(options.agentJobs === undefined ? {} : { AGENT_JOBS: options.agentJobs }),
    // The safety check's second copy, to measure it (SCREEN_HEDGE=on pnpm evals).
    ...(process.env.SCREEN_HEDGE === undefined ? {} : { SCREEN_HEDGE: process.env.SCREEN_HEDGE }),
  };
  const log = createWriteStream(options.logPath);
  const command = options.watch === true ? [`${apiDir}node_modules/tsx/dist/cli.mjs`, "watch", "src/server.ts"] : ["--import", "tsx", "src/server.ts"];
  const child = spawn(process.execPath, command, { cwd: apiDir, env, stdio: ["ignore", "pipe", "pipe"] });
  child.stdout.pipe(log);
  child.stderr.pipe(log);
  const exited = new Promise<void>((resolve) => child.once("exit", () => { resolve(); }));
  const url = `http://127.0.0.1:${String(options.port)}`;
  const stop = async () => {
    if (child.exitCode === null) child.kill("SIGTERM");
    await exited;
    log.end();
  };
  for (let waited = 0; waited < 60_000; waited += 250) {
    if (child.exitCode !== null) throw new Error(`The API stopped while starting. Its log: ${options.logPath}`);
    try {
      if ((await fetch(`${url}/health`)).ok) return { url, stop };
    } catch {
      // Not listening yet.
    }
    await new Promise((resolve) => setTimeout(resolve, 250));
  }
  await stop();
  throw new Error(`The API didn't start within a minute. Its log: ${options.logPath}`);
}
