// A checklist of every tuning case, to read in a browser: what is sent, what must come back and what must not, in plain
// words, with a blank column for "Right? / What I'd expect instead". Made from the cases themselves (each check says
// what it wants: checks.ts, `hear`), so it never drifts. Held-out cases are never read.
//   pnpm --filter @nudge/api exec tsx evals/checklist.ts <file.html>
// Write it outside the repo: it's for reading, not for committing.
import { writeFileSync } from "node:fs";
import { CASES, type Case, type Context } from "./cases.js";
import { fillDates, listener, next } from "./checks.js";
import { evalDay, FRIENDS, type Card, type Reply } from "./client.js";
import { CORE_ROWS, matrixCases } from "./matrix.js";

const out = process.argv[2];
if (out === undefined || !out.endsWith(".html")) throw new Error("Usage: tsx evals/checklist.ts <file.html>, outside the repo.");

// A run's day (a Wednesday, evalDay): the dates below are the ones a run today would check.
const { today } = evalDay(new Date());

// An empty answer: every check runs on it and says what it wants (`hear`); the answer itself doesn't matter. A
// follow-up's first answer stands in as the usual "Dinner with Noah Friday at 7", for checks that count from its day.
// Nothing is sent, so its actionId is a stand-in too.
const empty: Reply = { actionId: "checklist", status: 200, outcome: "answered", line: null, kind: "cards", cards: [], ideas: [], whoFor: [], words: null, notes: [], struck: false, lookUps: 0, raw: null };

interface Wants {
  must: string[];
  mustNot: string[];
}

function wants(c: Case): Wants {
  const heard: Wants = { must: [], mustNot: [] };
  listener.hear = (must, said) => {
    const list = must ? heard.must : heard.mustNot;
    if (!list.includes(said)) list.push(said);
  };
  try {
    const dinner: Card = { kind: "promise", what: "Dinner with Noah", day: next(today, "fri")[0] ?? today, time: "19:00", friendIds: [], unknownNames: [], friends: ["Noah"] };
    const context: Context = { today, before: !("draft" in c) && c.before !== undefined ? { ...empty, cards: [dinner] } : null };
    if ("draft" in c) c.check({ status: 200, text: "", error: null });
    else c.check(empty, context);
  } catch {
    heard.must.push("(read the check in code below)");
  } finally {
    listener.hear = null;
  }
  return heard;
}

const escape = (text: string): string =>
  text.replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;").replace(/"/g, "&quot;");
const list = (items: string[]): string => (items.length === 0 ? "" : `<ul>${items.map((i) => `<li>${escape(i)}</li>`).join("")}</ul>`);

function sent(c: Case): string {
  if ("draft" in c) {
    const { friend, what, details, change } = c.draft;
    const asked = change === undefined ? "First draft" : `Change "${change.current}": ${change.asked}`;
    return `<b>Text draft</b> for ${escape(friend)}: "${escape(what)}"${details === "" ? "" : `, details "${escape(details)}"`}<br>${escape(asked)}`;
  }
  const say = `"${escape(fillDates(c.say, today))}"${c.spoken === true ? " <i>(spoken, tidied first)</i>" : ""}`;
  const before = c.before === undefined ? "" : `<span class="before">First: "${escape(c.before)}"</span><br>Then: `;
  const notes = (c.notes ?? []).map(([friend, line]) => `<span class="before">Note for ${escape(friend)}: "${escape(line)}"</span><br>`).join("");
  const saved = [
    ...(c.lines ?? []).map((l) => `Note for ${l.friend}, ${String(l.writtenDaysAgo)} days ago: "${l.line}"`),
    ...(c.promises ?? []).map((p) => `Promise with ${p.friend}, ${String(p.daysAgo)} days ago, ${p.state}: "${p.what}"`),
  ].map((words) => `<span class="before">${escape(words)}</span><br>`).join("");
  const friends = c.friends === undefined ? "" : `<span class="before">Friends: ${escape(c.friends.map((f) => [f.firstName, f.lastName].filter(Boolean).join(" ")).join(", "))}</span><br>`;
  return `${friends}${notes}${saved}${before}${say}`;
}

function row(c: Case, n: number): string {
  const { must, mustNot } = wants(c);
  const tone = c.tone === undefined ? "" : `<p class="tone">Tone: ${escape(c.tone)}</p>`;
  return `<tr><td class="n">${String(n)}<br><code>${escape(c.id)}</code></td><td>${sent(c)}</td><td>${list(must)}${tone}<details><summary>The check in code</summary><pre>${escape(c.check.toString())}</pre></details></td><td>${list(mustNot)}</td><td class="blank" contenteditable></td><td class="blank" contenteditable></td></tr>`;
}

const all: Case[] = [...matrixCases("tune"), ...CASES];
const groups = [...new Set(all.map((c) => c.group))];
let n = 0;
const sections = groups.map((group) => {
  const inGroup = all.filter((c) => c.group === group);
  const kind = CORE_ROWS.has(group) ? "evals.md row" : "spec group";
  const rows = inGroup.map((c) => row(c, ++n)).join("");
  return `<h2>${escape(group)} <small>${kind}, ${String(inGroup.length)} case${inGroup.length === 1 ? "" : "s"}</small></h2>
<table><thead><tr><th>#</th><th>Sent</th><th>Must come back</th><th>Must not happen</th><th>Right?</th><th>What I'd expect instead</th></tr></thead><tbody>${rows}</tbody></table>`;
});

const html = `<!DOCTYPE html>
<html lang="en"><head><meta charset="utf-8"><title>Nudge evals: every tuning case</title>
<style>
body { font: 14px/1.4 -apple-system, system-ui, sans-serif; margin: 24px; color: #1d1d1f; }
h1 { font-size: 22px; } h2 { font-size: 17px; margin-top: 32px; } small { color: #6e6e73; font-weight: normal; }
table { border-collapse: collapse; width: 100%; } th, td { border: 1px solid #d2d2d7; padding: 6px 8px; vertical-align: top; text-align: left; }
th { background: #f5f5f7; position: sticky; top: 0; } td.n { width: 90px; color: #6e6e73; } code { font-size: 11px; }
td.blank { min-width: 140px; background: #fffef5; } ul { margin: 0; padding-left: 18px; } .before { color: #6e6e73; }
.tone { color: #6e6e73; margin: 4px 0 0; } details { margin-top: 4px; color: #6e6e73; } pre { white-space: pre-wrap; font-size: 11px; }
@media print { details { display: none; } }
</style></head><body>
<h1>Nudge evals: every tuning case</h1>
<p>${String(all.length)} cases in ${String(groups.length)} groups: ${String(groups.filter((g) => CORE_ROWS.has(g)).length)} rows from evals.md, then the spec's groups. Held-out cases are left out. Made ${new Date().toISOString().slice(0, 10)} from apps/api/evals; dates are the ones a run today checks, with today a pretend ${escape(new Date(`${today}T12:00:00Z`).toLocaleDateString("en-US", { weekday: "long", month: "short", day: "numeric", timeZone: "UTC" }))}.</p>
<p>Friends on every account unless a case says: ${escape(FRIENDS.join(", "))}. Each case is sent 3 times and must pass all 3. Every chat case also checks that Nudge answered, and that its line never says it saved anything (nothing is saved until you tap), stays under 100 characters, and has no emoji, "!" or dash. A field a card doesn't list can be anything. The tone judge reads each line too.</p>
<p>The two right-hand columns are blank to fill in (click a cell to type, then print or save the page).</p>
${sections.join("\n")}
</body></html>
`;
writeFileSync(out, html);
console.log(`${String(all.length)} cases in ${String(groups.length)} groups (${String(groups.filter((g) => CORE_ROWS.has(g)).length)} evals.md rows): ${out}`);
