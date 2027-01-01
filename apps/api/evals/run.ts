// Runs the Nudge agent's evals (specs/010-nudge-agent, "Tests"; tasks.md S7) end to end: our real API on this Mac, on
// its own database (nudge_evals), with the real model, each case a fresh account, the answer checked the way the app
// gets it. Usage, from the repo root, with the local Postgres up (pnpm --filter @nudge/api db:up):
//   pnpm --filter @nudge/api evals                      every case; the key from ANTHROPIC_EVAL_KEY or ~/.config/nudge/eval.env
//   pnpm --filter @nudge/api evals --only gym-jayne,noa  just these cases (while fixing one)
//   pnpm --filter @nudge/api evals --fake               no key, no cost: a stand-in model, to check the evals themselves
//   pnpm --filter @nudge/api evals --reps 3             each case 3 times; it passes only if all 3 do (pass^3)
//   pnpm --filter @nudge/api evals --set holdout        the held-out phrasings (evals.md), not the tuning set
//   pnpm --filter @nudge/api evals --set read           Notes' reading call alone (read-cases.ts), not the chat
//   pnpm --filter @nudge/api evals --keep-answers       also saves each passing chat case's answers for the app's tests (answers.ts)
//   pnpm --filter @nudge/api evals --ids-only           a failure shows its case id and row, not the words or the answer
// It fails when a group is under its pass bar, or the chat is slower than its targets (evals/speed.ts). The full results
// go to evals/results/ (not committed).
import { randomUUID } from "node:crypto";
import { mkdirSync, writeFileSync } from "node:fs";
import { join } from "node:path";
import { parseArgs } from "node:util";
import pg from "pg";
import { anthropicFrom, type Ai } from "../src/modules/ai/nudges.js";
import type { TellTrace } from "../src/modules/ai/tell.js";
import { keepAnswers, type SavedCase } from "./answers.js";
import { CASES, GROUPS, type Case, type Context } from "./cases.js";
import { answeredAtAll, claimsDone, fillDates, lineFollowsCopy, type Problem } from "./checks.js";
import { signUp, stillAsking, turnsAfter, type Account, type Card, type Draft, type Reply } from "./client.js";
import { fakeAnthropic } from "./fake-anthropic.js";
import { apiDir, close, evalKey, fakeSupabase, prepareDatabase, startApi, takesCards } from "./harness.js";
import { judgeWith, keyProblem, type Verdict } from "./judge.js";
import { CORE_ROWS, matrixCases } from "./matrix.js";
import { READ_CASES, READ_FRIENDS, READ_GROUPS, WHO_CASES, type ReadCase, type WhoCase } from "./read-cases.js";
import { readProblems, runRead, shownRead, type Read } from "./read-run.js";
import { saveLines, savePromises } from "./seed.js";
import { chatSpeed } from "./speed.js";

const { values: options } = parseArgs({
  options: {
    only: { type: "string" },
    fake: { type: "boolean", default: false },
    "no-judge": { type: "boolean", default: false },
    port: { type: "string", default: "3141" },
    concurrency: { type: "string", default: "3" },
    reps: { type: "string", default: "1" },
    set: { type: "string", default: "tune" },
    "ids-only": { type: "boolean", default: false },
    "keep-answers": { type: "boolean", default: false },
  },
});

type AnyCase = Case | ReadCase | WhoCase;

interface Run {
  got: Reply | Draft | Read | null;
  problems: string[];
  // Each chat message's time in ms, the first message of a follow-up included (evals/speed.ts); none for a draft.
  chatMs: number[];
  // A failed chat run's messages, in order, as the model answered them; empty for the rest.
  wrote: Wrote[];
}

// What the model itself wrote for one message, before the server's checks: its look-ups and its answer. The reply alone
// can't show whether the model or a check went wrong. null when the API kept no steps (a crisis).
type Wrote = { looks: { name: string; input: unknown }[]; answer: string | null } | { error: string } | null;

interface Result {
  id: string;
  group: string;
  said: string;
  // One per rep, in order.
  runs: Run[];
  // The tone judge's, on the first run only.
  verdict: Verdict | null;
  // The first run's messages and answers, when it passed (--keep-answers).
  saved: SavedCase | null;
}

// pass^k: a case passes only when every run passes its checks in code. For the spec's groups a tone fail fails the
// case too (their bars count tone); evals.md's rows count tone only in the 90% tone total.
const passed = (r: Result): boolean =>
  r.runs.length > 0 && r.runs.every((run) => run.problems.length === 0) && (CORE_ROWS.has(r.group) || r.verdict?.pass !== false);
// Passed some runs and failed others: the same words got different answers.
const mixed = (r: Result): boolean => r.runs.some((run) => run.problems.length === 0) && r.runs.some((run) => run.problems.length > 0);

const isReadCase = (c: AnyCase): c is ReadCase | WhoCase => "line" in c;
const isDraftCase = (c: Case): c is Extract<Case, { draft: unknown }> => "draft" in c;

// The share of judged answers whose tone must pass (evals.md).
const TONE_BAR = 0.9;

type Setup = { api: string; signIn: Parameters<typeof signUp>[1]; pool: pg.Pool; cardRefs: boolean; ai: Ai | null };

async function wroteFor(account: Account, reply: Reply): Promise<Wrote> {
  try {
    const { status, json } = await account.call("GET", `/v1/debug/agent-trace/${reply.actionId}`);
    if (status !== 200) return null;
    const { rounds, answer } = json as unknown as TellTrace;
    return { looks: rounds.flatMap((round) => round.looks.map(({ name, input }) => ({ name, input }))), answer: answer.text };
  } catch (error) {
    // Kept beside the reply and why it failed, which a throw here would lose.
    return { error: error instanceof Error ? error.message : String(error) };
  }
}

// One run of a case, on a fresh account (so 3 runs never meet the 5-a-minute limit). Each chat message's time goes in
// `chatMs` as it's sent, so it's kept even when the run throws.
async function runOnce(c: AnyCase, setup: Setup, judge: Judge, chatMs: number[]): Promise<Omit<Run, "chatMs"> & { said: string; verdict: Verdict | null; saved: SavedCase | null }> {
  if (isReadCase(c)) {
    const reader = await signUp(setup.api, setup.signIn, setup.pool, READ_FRIENDS.map((firstName) => ({ firstName })));
    const got = await runRead(c, reader, setup.pool, setup.ai);
    return { said: c.line, got, problems: readProblems(c, got).filter((p) => p !== null), wrote: [], verdict: null, saved: null };
  }
  const account = await signUp(setup.api, setup.signIn, setup.pool, c.friends, chatMs, c.timeZone);
  for (const [friend, line] of c.notes ?? []) await account.note(friend, line);
  await saveLines(setup.pool, account, c.lines ?? []);
  await savePromises(setup.pool, account, c.promises ?? []);
  const context: Context = { today: account.today(), before: null };
  if (isDraftCase(c)) {
    const { friend, what, details, change } = c.draft;
    const about = `a text for ${friend}: "${what}"${details === "" ? "" : `, details "${details}"`}`;
    const said = change === undefined ? `(first draft) ${about}` : `(change: ${change.asked}) ${about}, now "${change.current}"`;
    const got = await account.draft(friend, what, details, change);
    const problems = c.check(got);
    const verdict = got.text === null ? null : await judge([...account.names.values()], said, got.text, c.tone);
    return { said, got, problems: problems.filter((p) => p !== null), wrote: [], verdict, saved: null };
  }
  const say = c.spoken === true ? await account.tidy(fillDates(c.say, context.today)) : fillDates(c.say, context.today);
  const saves = (card: Card) => c.savesBefore === true && card.kind !== "reminder";
  let turns: ReturnType<typeof turnsAfter> = [];
  const before = c.before === undefined ? undefined : fillDates(c.before, context.today);
  if (before !== undefined) {
    context.before = await account.tell(before, []);
    turns = turnsAfter(before, context.before, account.names, saves);
    // The chat's cards get refs as the app shows them; the server may have given its own.
    if (setup.cardRefs) for (const card of context.before.cards) card.ref ??= randomUUID();
    if (c.savesBefore === true) {
      await account.promise(context.before.cards);
      for (const card of context.before.cards) if (card.kind === "note") await account.saveNote(card);
    }
  }
  // Saved cards are no longer open: the app sends only unsaved ones (ChatStore.openCards).
  const open = setup.cardRefs && c.noOpenCards !== true ? (context.before?.cards ?? []).filter((card) => !saves(card)) : [];
  const got = stillAsking(open, await account.tell(say, turns, open, c.picks));
  // "It's already in your notes" is true once the note was saved.
  const savedNote = c.savesBefore === true && context.before?.cards.some((card) => card.kind === "note") === true;
  const problems: Problem[] = [answeredAtAll(got), savedNote && got.cards.length === 0 ? null : claimsDone(got.line, c.savesBefore === true), lineFollowsCopy(got.line, got.kind), ...c.check(got, context)];
  if (before !== undefined && context.before?.outcome !== "answered") problems.push(`the first message, "${before}", got ${context.before?.outcome ?? "nothing"}`);
  const failed = problems.filter((p) => p !== null);
  const words = [got.line, ...got.ideas.map((i) => i.text)].filter((w) => w !== null).join("\n");
  const verdict = got.line === null ? null : await judge([...account.names.values()], say, words, c.tone);
  const wrote: Wrote[] = [];
  if (failed.length > 0 || verdict?.pass === false) for (const reply of [context.before, got]) if (reply !== null) wrote.push(await wroteFor(account, reply));
  const sent = open.filter((card) => card.kind !== "note").slice(-10);
  const saved: SavedCase = {
    id: c.id,
    today: context.today,
    friends: Object.fromEntries(account.names),
    change: before !== undefined && c.adds !== true,
    messages: [
      ...(before === undefined ? [] : [{ text: before, answer: context.before?.raw ?? null, refs: [] }]),
      { text: say, answer: got.raw, refs: sent.map((card) => card.ref ?? "") },
    ],
  };
  return { said: before === undefined ? say : `${before} → ${say}`, got, problems: failed, wrote, verdict, saved };
}

async function runCase(c: AnyCase, setup: Setup, judge: Judge, reps: number): Promise<Result> {
  const runs: Run[] = [];
  let first: Awaited<ReturnType<typeof runOnce>> | null = null;
  for (let rep = 0; rep < reps; rep++) {
    const chatMs: number[] = [];
    try {
      const run = await runOnce(c, setup, rep === 0 ? judge : () => Promise.resolve(null), chatMs);
      first ??= run;
      runs.push({ got: run.got, problems: run.problems, chatMs, wrote: run.wrote });
    } catch (error) {
      // The times so far stay in the speed check: a slow reply can be what made the case throw.
      const problem = `the case couldn't run: ${error instanceof Error ? error.message : String(error)}`;
      runs.push({ got: null, problems: [problem], chatMs, wrote: [] });
    }
  }
  const said = first?.said ?? (isReadCase(c) ? c.line : "say" in c ? c.say : c.draft.what);
  const saved = first !== null && first.problems.length === 0 ? first.saved : null;
  return { id: c.id, group: c.group, said, runs, verdict: first?.verdict ?? null, saved };
}

// The account's own friends, as the app shows them, then what was said and what Nudge wrote.
type Judge = (friends: string[], said: string, words: string, also: string | undefined) => Promise<Verdict | null>;

// What came back, short enough to read in a list.
function shown(got: Run["got"]): string {
  if (got === null) return "nothing";
  if ("asked" in got) return shownRead(got);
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
  if (options.set !== "tune" && options.set !== "holdout" && options.set !== "read") throw new Error("--set is tune, holdout or read.");
  const reps = Number(options.reps);
  if (!Number.isInteger(reps) || reps < 1) throw new Error("--reps is a whole number, 1 or more.");
  // The file is rewritten whole, so it takes the whole tuning set; held-out words stay out of the repo.
  if (options["keep-answers"] && (options.set !== "tune" || only !== undefined || options.fake)) {
    throw new Error("--keep-answers runs the whole tuning set with the real model: no --set, --only or --fake.");
  }
  // The spec's cases are all tuning cases; the held-out set is only evals.md's rows.
  const reading = options.set === "read";
  const all: AnyCase[] = reading ? [...WHO_CASES, ...READ_CASES] : options.set === "tune" ? [...CASES, ...matrixCases("tune")] : matrixCases("holdout");
  const cases = only === undefined ? all : all.filter((c) => only.includes(c.id));
  if (cases.length === 0) throw new Error(`No case called ${options.only ?? ""}.`);
  const key = options.fake ? null : evalKey();
  if (!options.fake && key === null) {
    throw new Error("No eval key: set ANTHROPIC_EVAL_KEY, or put the line ANTHROPIC_EVAL_KEY=... in ~/.config/nudge/eval.env. Or run with --fake.");
  }
  const blocked = key === null ? null : await keyProblem(key);
  if (blocked !== null) throw new Error(blocked);
  const outDir = join(apiDir, "evals/results");
  mkdirSync(outDir, { recursive: true });
  // Held-out words never reach a log: CI's logs and results are public. Their files say -holdout, which CI doesn't upload.
  const heldOut = options.set === "holdout";
  const stamp = `${new Date().toISOString().replace(/[:.]/g, "-")}${heldOut ? "-holdout" : ""}`;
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
    // The runner reads the lines itself: the server's own job would read, and pay for, them again.
    ...(reading ? { agentJobs: "" } : {}),
  });
  // Named here, so an address left in this shell never gets the key.
  if (reading) process.env.ANTHROPIC_BASE_URL = model?.url ?? "https://api.anthropic.com";
  const ai = reading ? anthropicFrom({ ANTHROPIC_API_KEY: key ?? "fake-key" }, (message, reason) => { console.error(`${message}: ${reason}`); }) : null;
  const judge: Judge = key === null || options["no-judge"] ? () => Promise.resolve(null) : judgeWith(key);
  const cardRefs = takesCards();
  console.log(cardRefs ? "Follow-ups send the open cards with refs." : "This server takes no card refs: follow-ups send turns alone.");
  let results: Result[];
  try {
    results = await inBatches(cases, Number(options.concurrency), async (c) => {
      const result = await runCase(c, { api: running.url, signIn: supabase.signIn, pool, cardRefs, ai }, judge, reps);
      // E: a run that couldn't finish (it got nothing back).
      process.stdout.write(result.runs.some((run) => run.got === null) ? "E" : passed(result) ? "." : "F");
      return result;
    });
  } finally {
    await running.stop();
    await pool.end();
    await close(supabase.server);
    if (model !== null) await close(model.server);
  }
  process.stdout.write("\n\n");
  const saved = join(outDir, `${stamp}.json`);
  writeFileSync(saved, JSON.stringify(results, null, 2));
  const code = report(results, saved, heldOut, heldOut || options["ids-only"]);
  // Saved only from a run that met every bar, so a bad run (Anthropic overloaded, say) never drops cases from the file.
  if (options["keep-answers"]) {
    if (code !== 0) console.log("\nThe answers weren't saved: the run was under a bar.");
    else console.log(`\nThe answers for the app's tests: ${keepAnswers(results.flatMap((r) => (r.saved === null ? [] : [r.saved])))}`);
  }
  return code;
}

// The pass rate per group against its bar, evals.md's rows one by one with their total against `coreBar`, the chat's
// speed against its targets, then every failure: what was said, what came back on the first failing run, and why. With
// `idsOnly`, a failure is its id alone.
function report(results: Result[], saved: string, heldOut: boolean, idsOnly: boolean): number {
  const coreBar = heldOut ? 0.95 : 1;
  let missed = 0;
  const line = (name: string, inGroup: Result[], bar: number | null) => {
    const ok = inGroup.filter(passed).length;
    const unsteady = inGroup.filter(mixed).length;
    const verdict = bar === null ? "" : ok / inGroup.length >= bar ? "ok" : "UNDER THE BAR";
    if (bar !== null && verdict !== "ok") missed++;
    const shownBar = bar === null ? "" : `${String(Math.round(bar * 100))}%`;
    console.log(`${name.padEnd(32)}${`${String(ok)}/${String(inGroup.length)}`.padEnd(9)}${String(unsteady).padEnd(8)}${shownBar.padEnd(6)}${verdict}`);
  };
  console.log(`${"Group".padEnd(32)}${"Passed".padEnd(9)}${"Mixed".padEnd(8)}Bar`);
  for (const [group, bar] of Object.entries({ ...GROUPS, ...READ_GROUPS })) {
    const inGroup = results.filter((r) => r.group === group);
    if (inGroup.length > 0) line(group, inGroup, bar);
  }
  const core = results.filter((r) => CORE_ROWS.has(r.group));
  if (core.length > 0) {
    console.log("");
    for (const row of CORE_ROWS) {
      const inRow = results.filter((r) => r.group === row);
      if (inRow.length > 0) line(row, inRow, null);
    }
    line("Core rows, all", core, coreBar);
  }
  const judged = results.filter((r) => r.verdict !== null);
  if (judged.length > 0) {
    const good = judged.filter((r) => r.verdict?.pass === true).length;
    const ok = good / judged.length >= TONE_BAR;
    if (!ok) missed++;
    console.log(`\n${"Tone (judged)".padEnd(32)}${`${String(good)}/${String(judged.length)}`.padEnd(17)}90%   ${ok ? "ok" : "UNDER THE BAR"}`);
  }
  const speed = chatSpeed(results.flatMap((r) => r.runs.flatMap((run) => run.chatMs.map((ms) => ({ id: r.id, ms })))));
  if (speed !== null) {
    console.log(`\n${speed.lines.join("\n")}`);
    if (!speed.ok) missed++;
  }
  const failed = results.filter((r) => !passed(r) || r.verdict?.pass === false);
  console.log(`\n${String(results.filter(passed).length)} of ${String(results.length)} cases passed every run. Mixed: passed some runs, not all.`);
  for (const r of failed) {
    const run = r.runs.find((x) => x.problems.length > 0) ?? r.runs[0];
    const tally = r.runs.length > 1 ? ` passed ${String(r.runs.filter((x) => x.problems.length === 0).length)} of ${String(r.runs.length)} runs` : "";
    console.log(`\n✗ ${r.id} (${r.group})${tally}`);
    // Held out: only the id. The words, the answer and the reasons all echo the held-out wording, and CI's log is public.
    if (idsOnly) continue;
    console.log(`    said: ${r.said}\n    got:  ${shown(run?.got ?? null)}`);
    for (const problem of run?.problems ?? []) console.log(`    why:  ${problem}`);
    if (r.verdict?.pass === false) console.log(`    tone: ${r.verdict.reason}`);
  }
  console.log(`\nThe judge's reasons, passes included: ${saved}`);
  return missed === 0 ? 0 : 1;
}

main().then(
  (code) => process.exit(code),
  (error: unknown) => {
    // On GitHub, as an error on the check itself.
    console.error(`${process.env.GITHUB_ACTIONS === "true" ? "::error::" : ""}${error instanceof Error ? error.message : String(error)}`);
    process.exit(2);
  },
);
