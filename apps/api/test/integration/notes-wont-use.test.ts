import { randomUUID } from "node:crypto";
import type { Message, MessageCreateParamsNonStreaming } from "@anthropic-ai/sdk/resources/messages";
import pg from "pg";
import { afterAll, beforeAll, beforeEach, describe, expect, it } from "vitest";
import { fillVectors } from "../../src/modules/ai/note-vectors.js";
import type { Ai } from "../../src/modules/ai/nudges.js";
import { readLines } from "../../src/modules/ai/read-lines.js";
import type { Voyage } from "../../src/modules/ai/voyage.js";
import { SEARCH_CONSENT_VERSION } from "../../src/modules/me/users.js";
import { createCloseFinder } from "../../src/modules/notes/find-close.js";
import { chatLinesAbout, countLines, linesAbout, meLines, searchLines } from "../../src/modules/notes/for-ai.js";
import { createKnowsStore, currentFacts } from "../../src/modules/notes/knows.js";
import { noteCandidates } from "../../src/modules/nudges/note-lines.js";
import { testAccounts, type TestAccounts } from "../support/accounts.js";
import { promiseHelpers, type Signed } from "../support/promises.js";

// A line Nudge won't use goes to no AI job (specs/015-notes, "A line Nudge won't use"), whether the mark is on the line
// (known = 'removed') or on its whole note (notes.wont_use). The real database; Anthropic, Voyage AI and the clock are
// faked. Tue Nov 16 2032, 10 AM in Los Angeles: a month only this test's calls use.
const pool = new pg.Pool({ connectionString: process.env.DATABASE_URL, max: 3 });
let accounts: TestAccounts;
const { call, signedUp, friend } = promiseHelpers(() => accounts);
const DAY = "2032-11-16";
const TOMORROW = "2032-11-17";
const NOW = new Date("2032-11-16T18:00:00Z");

// Every text each was sent. `meanwhile` runs while a request is out, to stand in for a tap at that moment.
let read: { text: string; above: { text: string }[] }[] = [];
let numbered: string[] = [];
let meanwhile: () => Promise<unknown> = () => Promise.resolve();
const ai: Ai = {
  ask: async (request: MessageCreateParamsNonStreaming) => {
    const sent = JSON.parse(request.messages[0]?.content as string) as { lines: { ref: string; text: string; above: { text: string }[] }[] };
    read = sent.lines;
    await meanwhile();
    const lines = sent.lines.map((l) => ({ ref: l.ref, who: [], unsure: [], dateWords: [], lasting: true, fact: "A fact", share: "open", replaces: [] }));
    return { content: [{ type: "text", text: JSON.stringify({ lines }), citations: null }], stop_reason: "end_turn", usage: { input_tokens: 8, output_tokens: 1 } } as Message;
  },
  report: () => undefined,
};
const voyage: Voyage = async (texts) => {
  numbered = texts;
  await meanwhile();
  return { vectors: texts.map(() => new Int8Array(512).fill(1)), tokens: 5 };
};
const fill = () => fillVectors(voyage, pool, a.id);
const readAll = () => readLines(ai, pool, a.id, NOW, true);

let a: Signed;
let priya: string;
const line = (text: string) => ({ id: randomUUID(), text });
const write = async (...lines: { id: string; text: string }[]) => {
  const note = randomUUID();
  expect((await call(a, "PUT", `/v1/notes/one/${note}`, { version: null, lines })).statusCode).toBe(200);
  return note;
};
const markLine = (id: string) => pool.query("update note_lines set known = 'removed' where id = $1", [id]);
const markNote = (note: string) => pool.query("update notes set wont_use = true where id = $1", [note]);
// Three notes of one line each, alike but for the last word: one Nudge may use, one marked, and one in a marked note.
// `before` runs while none is marked; `as` is what else each line is.
const three = async (about: string, { as = "position = position", before = () => Promise.resolve() }: { as?: string; before?: () => Promise<unknown> } = {}) => {
  const [open, marked, inside] = [line(`${about} fine`), line(`${about} marked`), line(`${about} inside`)] as const;
  await write(open);
  await write(marked);
  const note = await write(inside);
  await pool.query(`update note_lines set ${as} where id = any($1::uuid[])`, [[open.id, marked.id, inside.id]]);
  await before();
  await markLine(marked.id);
  await markNote(note);
};

const clearMonth = () => pool.query("delete from ai_calls where created_at >= '2032-11-01' and created_at < '2032-12-01'");
beforeAll(async () => {
  await clearMonth();
  accounts = await testAccounts(pool);
});
beforeEach(async () => {
  accounts.clock.now = NOW;
  read = [];
  numbered = [];
  meanwhile = () => Promise.resolve();
  a = await signedUp("America/Los_Angeles");
  await pool.query("update users set agent_consent_at = now(), agent_consent_version = $2 where id = $1", [a.id, SEARCH_CONSENT_VERSION]);
  priya = await friend(a, "Priya");
});
afterAll(async () => {
  await clearMonth();
  await accounts.app.close();
  await pool.end();
});

const textOf = (rows: { text: string }[]) => rows.map((r) => r.text);
const you = { to: "you" } as const;
const FACT = "known = 'nudge'";
const ME = "about_me = 'you'";

describe("a marked line, and a line in a marked note, stay out of", () => {
  // Break, each: the job's query without the line's mark, or without the note's.
  const jobs: [string, () => Promise<unknown>, () => Promise<string[]>][] = [
    [
      "text drafts, rhythm ideas and the chat about someone else",
      () => three("Priya paints"),
      async () => textOf(await linesAbout(pool, a.id, priya, { from: "0001-01-01", most: 20, audience: you, today: DAY })),
    ],
    [
      "a chat about the friend",
      () => three("Priya paints"),
      async () => textOf(await chatLinesAbout(pool, a.id, priya, { dated: { from: DAY, to: DAY }, words: "paints", writtenFrom: null, most: 20, today: DAY })),
    ],
    ["the chat's lines about you", () => three("I paint", { as: ME }), async () => textOf(await meLines(pool, a.id, DAY))],
    [
      "the chat's look-up in your notes",
      () => three("Priya paints"),
      async () => textOf(await searchLines(pool, a.id, { words: ["paints"], friendIds: [], when: null }, DAY)),
    ],
    ["What Nudge knows about the friend", () => three("Priya paints", { as: FACT }), async () => textOf(await currentFacts(pool, a.id, priya))],
    [
      "What Nudge knows about you",
      () => three("I paint", { as: `${ME}, ${FACT}` }),
      async () => textOf((await createKnowsStore(pool).knowsAll(a.id, DAY)).you),
    ],
    ["nudges from notes overnight", () => three("Priya paints"), async () => textOf(await noteCandidates(pool, a.id, TOMORROW))],
    ["the reading call", () => three("Priya paints"), async () => (await readAll(), textOf(read))],
    ["the numbers for search", () => three("Priya paints"), async () => (await fill(), numbered)],
    [
      "search by meaning, even with numbers left over",
      () => three("Priya paints", { before: fill }),
      async () => textOf(await createCloseFinder(pool, voyage, () => undefined).closeLines(a.id, "art", ["art"], [])),
    ],
  ];
  it.each(jobs)("%s", async (_name, write, texts) => {
    await write();
    const found = await texts();
    expect(found).toHaveLength(1);
    expect(found[0]).toMatch(/ fine$/);
  });

  // "40 of 63" in the chat. Break: a count that gives away how many lines are marked.
  it("the chat's count of lines", async () => {
    await three("Priya paints");
    await three("Priya sings", { as: FACT });
    expect((await countLines(pool, a.id, [priya])).get(priya)).toBe(2);
  });

  // "To read, or as context for another line." Break: a marked line sent above the next one.
  it("the reading call's lines above another", async () => {
    const [job, secret, asked] = [line("Priya got the job"), line("Priya is leaving Jun"), line("She asked for help moving")];
    await write(job, secret, asked);
    await markLine(secret.id);
    await readAll();
    expect(read.find((l) => l.text === asked.text)?.above.map((l) => l.text)).toEqual([job.text]);
  });
});

describe("marked while a request is out", () => {
  // Break: the answer's fact or tags kept on a line you had just marked.
  it.each([
    ["the line", (id: string) => markLine(id)],
    ["its note", (_id: string, note: string) => markNote(note)],
  ])("keeps nothing the reading call answered about %s, so it's read once you allow it", async (_name, mark) => {
    const paints = line("Priya paints");
    const note = await write(paints);
    meanwhile = () => mark(paints.id, note);
    await readAll();
    expect(textOf(read)).toEqual([paints.text]);
    expect((await pool.query("select read_at, known_text from note_lines where id = $1", [paints.id])).rows).toEqual([{ read_at: null, known_text: null }]);
  });

  // Marking deletes the numbers, so any saved after it would stay behind. Break: numbers saved while the mark isn't
  // committed yet.
  it("saves no numbers for a note being marked", async () => {
    const note = await write(line("Priya paints"));
    const tap = await pool.connect();
    try {
      await tap.query("begin");
      await tap.query("update notes set wont_use = true where id = $1", [note]);
      expect(await fill()).toBe(true);
      await tap.query("commit");
    } finally {
      tap.release();
    }
    expect((await pool.query("select 1 from note_line_vectors where user_id = $1", [a.id])).rowCount).toBe(0);
    expect(await fill()).toBe(false);
  });
});
