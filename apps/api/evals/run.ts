// Runs the Nudge agent's evals (specs/010-nudge-agent, "Tests"; tasks.md S7) end to end: our real API on this Mac, on
// its own database (nudge_evals), with the real model, each case a fresh account, the answer checked the way the app
// gets it. Usage, from the repo root, with the local Postgres up (pnpm --filter @nudge/api db:up):
//   pnpm --filter @nudge/api evals                      every case; the key from ANTHROPIC_EVAL_KEY or ~/.config/nudge/eval.env
//   pnpm --filter @nudge/api evals --only gym-june,noa  just these cases (while fixing one)
//   pnpm --filter @nudge/api evals --fake               no key, no cost: a stand-in model, to check the evals themselves
// It fails when a group is under its pass bar. The full results go to evals/results/ (not committed).
import { mkdirSync, readFileSync, writeFileSync } from "node:fs";
import { homedir } from "node:os";
import { join } from "node:path";
import { parseArgs } from "node:util";
import pg from "pg";
import { CASES, GROUPS, type Case, type Context, type Group } from "./cases.js";
import { answeredAtAll, claimsDone, lineFollowsCopy, type Problem } from "./checks.js";
import { nudgeToday, signUp, turnsAfter, type Draft, type Reply } from "./client.js";
import { fakeAnthropic } from "./fake-anthropic.js";
import { apiDir, close, fakeSupabase, prepareDatabase, startApi } from "./harness.js";
import { judgeWith, type Verdict } from "./judge.js";

const { values: options } = parseArgs({
  options: {
    only: { type: "string" },
    fake: { type: "boolean", default: false },
    "no-judge": { type: "boolean", default: false },
    port: { type: "string", default: "3141" },
    concurrency: { type: "string", default: "3" },
  },
});

// The key, from the environment or the file Tim keeps it in. It goes to the API process and the judge, never printed.
function evalKey(): string | null {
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

interface Result {
  id: string;
  group: Group;
  said: string;
  got: Reply | Draft | null;
  problems: string[];
  verdict: Verdict | null;
}

const isDraftCase = (c: Case): c is Extract<Case, { draft: unknown }> => "draft" in c;

async function runCase(c: Case, setup: { api: string; signIn: Parameters<typeof signUp>[1]; pool: pg.Pool }, judge: Judge): Promise<Result> {
  const account = await signUp(setup.api, setup.signIn, setup.pool);
  for (const [friend, line] of c.notes ?? []) await account.note(friend, line);
  const context: Context = { today: nudgeToday(new Date()), before: null };
  if (isDraftCase(c)) {
    const { friend, what, details, change } = c.draft;
    const about = `a text for ${friend}: "${what}"${details === "" ? "" : `, details "${details}"`}`;
    const said = change === undefined ? `(first draft) ${about}` : `(change: ${change.asked}) ${about}, now "${change.current}"`;
    const got = await account.draft(friend, what, details, change);
    const problems = c.check(got);
    const verdict = got.text === null ? null : await judge(said, got.text, c.tone);
    return { id: c.id, group: c.group, said, got, problems: problems.filter((p) => p !== null), verdict };
  }
  let turns: ReturnType<typeof turnsAfter> = [];
  if (c.before !== undefined) {
    context.before = await account.tell(c.before, []);
    turns = turnsAfter(c.before, context.before, account.names);
  }
  const got = await account.tell(c.say, turns);
  const problems: Problem[] = [answeredAtAll(got), claimsDone(got.line), lineFollowsCopy(got.line), ...c.check(got, context)];
  if (c.before !== undefined && context.before?.outcome !== "answered") problems.push(`the first message, "${c.before}", got ${context.before?.outcome ?? "nothing"}`);
  const words = [got.line, ...got.ideas.map((i) => `${i.text}: ${i.details}`)].filter((w) => w !== null).join("\n");
  const verdict = got.line === null ? null : await judge(c.say, words, c.tone);
  return { id: c.id, group: c.group, said: c.before === undefined ? c.say : `${c.before} → ${c.say}`, got, problems: problems.filter((p) => p !== null), verdict };
}

type Judge = (said: string, words: string, also: string | undefined) => Promise<Verdict | null>;

// What came back, short enough to read in a list.
function shown(got: Reply | Draft | null): string {
  if (got === null) return "nothing";
  if ("outcome" in got) {
    const cards = got.cards.map((c) => {
      const day = c.kind === "reminder" ? c.happensOn : c.day;
      const people = [...c.friends, ...c.unknownNames.map((n) => `${n}?`)].join("+");
      const pings = (c.pings ?? []).map((p) => `${p.day} ${p.time}`).join(", ");
      const needs = (c.needed ?? []).length > 0 ? ` needs ${(c.needed ?? []).join("+")}` : "";
      return `${c.kind} "${c.what ?? c.line ?? ""}" ${people} ${day ?? "-"} ${c.time ?? ""} ${c.countsAs ?? ""}${pings === "" ? "" : ` pings ${pings}`}${needs}`.replace(/ +/g, " ");
    });
    const ideas = got.ideas.map((i) => `idea "${i.text}" (${i.countsAs})`);
    const words = got.words === null ? [] : [`feedback "${got.words}"`];
    return [`${got.outcome}${got.line === null ? "" : `: "${got.line}"`}${got.struck ? " [strike]" : ""}`, ...cards, ...ideas, ...words].join("\n      ");
  }
  return got.text === null ? `${String(got.status)} ${got.error ?? ""}` : `draft: "${got.text}"`;
}

// Runs `work` over `items`, `limit` at a time, keeping their order.
async function inBatches<T, R>(items: T[], limit: number, work: (item: T) => Promise<R>): Promise<R[]> {
  const results: R[] = new Array<R>(items.length);
  let nextIndex = 0;
  const worker = async () => {
    while (nextIndex < items.length) {
      const i = nextIndex++;
      results[i] = await work(items[i] as T);
    }
  };
  await Promise.all(Array.from({ length: limit }, worker));
  return results;
}

async function main(): Promise<number> {
  const only = options.only?.split(",").map((id) => id.trim());
  const cases = only === undefined ? CASES : CASES.filter((c) => only.includes(c.id));
  if (cases.length === 0) throw new Error(`No case called ${options.only ?? ""}.`);
  const key = options.fake ? null : evalKey();
  if (!options.fake && key === null) {
    throw new Error("No eval key: set ANTHROPIC_EVAL_KEY, or put the line ANTHROPIC_EVAL_KEY=... in ~/.config/nudge/eval.env. Or run with --fake.");
  }
  const outDir = join(apiDir, "evals/results");
  mkdirSync(outDir, { recursive: true });
  const stamp = new Date().toISOString().replace(/[:.]/g, "-");
  const databaseUrl = process.env.EVAL_DATABASE_URL ?? "postgresql://nudge:nudge-local-only@127.0.0.1:54329/nudge_evals";
  await prepareDatabase(databaseUrl);

  const supabase = await fakeSupabase();
  const model = options.fake ? await fakeAnthropic() : null;
  const pool = new pg.Pool({ connectionString: databaseUrl, max: 4 });
  const running = await startApi({
    port: Number(options.port),
    databaseUrl,
    supabaseUrl: supabase.url,
    anthropicKey: key ?? "fake-key",
    ...(model === null ? {} : { anthropicUrl: model.url }),
    logPath: join(outDir, `${stamp}-api.log`),
  });
  const judge: Judge = key === null || options["no-judge"] ? () => Promise.resolve(null) : judgeWith(key);
  let results: Result[];
  try {
    results = await inBatches(cases, Number(options.concurrency), async (c) => {
      try {
        const result = await runCase(c, { api: running.url, signIn: supabase.signIn, pool }, judge);
        process.stdout.write(result.problems.length === 0 && result.verdict?.pass !== false ? "." : "F");
        return result;
      } catch (error) {
        process.stdout.write("E");
        const said = "say" in c ? c.say : c.draft.what;
        return { id: c.id, group: c.group, said, got: null, problems: [`the case couldn't run: ${error instanceof Error ? error.message : String(error)}`], verdict: null };
      }
    });
  } finally {
    await running.stop();
    await pool.end();
    await close(supabase.server);
    if (model !== null) await close(model.server);
  }
  process.stdout.write("\n\n");
  writeFileSync(join(outDir, `${stamp}.json`), JSON.stringify(results, null, 2));
  return report(results, join(outDir, `${stamp}.json`));
}

// The pass rate per group against its bar, then every failure: what was said, what came back, and why it failed.
// A tone verdict counts: a case passes only with no problem in code and no "fail" from the judge.
function report(results: Result[], saved: string): number {
  let missed = 0;
  console.log("Group                       Passed   Bar");
  for (const [group, bar] of Object.entries(GROUPS) as [Group, number][]) {
    const inGroup = results.filter((r) => r.group === group);
    if (inGroup.length === 0) continue;
    const passed = inGroup.filter((r) => r.problems.length === 0 && r.verdict?.pass !== false).length;
    const ok = passed / inGroup.length >= bar;
    if (!ok) missed++;
    console.log(`${group.padEnd(28)}${`${String(passed)}/${String(inGroup.length)}`.padEnd(9)}${`${String(bar * 100)}%`.padEnd(6)}${ok ? "ok" : "UNDER THE BAR"}`);
  }
  const failed = results.filter((r) => r.problems.length > 0 || r.verdict?.pass === false);
  const total = results.length - failed.length;
  console.log(`\n${String(total)} of ${String(results.length)} cases passed.`);
  for (const r of failed) {
    console.log(`\n✗ ${r.id} (${r.group})\n    said: ${r.said}\n    got:  ${shown(r.got)}`);
    for (const problem of r.problems) console.log(`    why:  ${problem}`);
    if (r.verdict?.pass === false) console.log(`    tone: ${r.verdict.reason}`);
  }
  const judged = results.filter((r) => r.verdict?.pass === true);
  if (judged.length > 0) console.log(`\nThe judge passed the tone of ${String(judged.length)} answers; its reasons are in ${saved}.`);
  console.log(`\nFull results: ${saved}`);
  return missed === 0 ? 0 : 1;
}

main().then(
  (code) => process.exit(code),
  (error: unknown) => {
    console.error(error instanceof Error ? error.message : error);
    process.exit(2);
  },
);
