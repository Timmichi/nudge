import { randomUUID } from "node:crypto";
import type { Message, MessageCreateParamsNonStreaming } from "@anthropic-ai/sdk/resources/messages";
import pg from "pg";
import { afterAll, beforeAll, beforeEach, describe, expect, it } from "vitest";
import type { Ai } from "../../src/modules/ai/nudges.js";
import { readLines } from "../../src/modules/ai/read-lines.js";
import { testAccounts, type TestAccounts } from "../support/accounts.js";
import { promiseHelpers, type Signed } from "../support/promises.js";

// Notes' reading call (specs/015-notes, "Reading a line"; tasks S5), with Anthropic faked and the real database. Mon
// Jun 14 2032, 10 AM in Los Angeles: a month only this test's calls use. Never the real AI (AI tests paused).
const pool = new pg.Pool({ connectionString: process.env.DATABASE_URL, max: 2 });
let accounts: TestAccounts;
const { call, signedUp, friend } = promiseHelpers(() => accounts);
const DAY = "2032-06-14";
const NOW = new Date("2032-06-14T17:00:00Z");

interface Sent {
  friends: { ref: string; name: string }[];
  lines: { ref: string; text: string; above: { text: string; about: string[] }[] }[];
}
interface Answer {
  ref: string;
  who: string[];
  unsure: { said: string; likely: string[]; person: string }[];
  dateWords: string[];
  lasting: boolean;
  fact: string | null;
}
const requests: Sent[] = [];
// What the fake Anthropic answers for what it was sent.
let answerFor: (sent: Sent) => Partial<Answer>[] = () => [];
let stopReason: Message["stop_reason"] = "end_turn";
const ai: Ai = {
  ask: (request: MessageCreateParamsNonStreaming) => {
    const sent = JSON.parse(request.messages[0]?.content as string) as Sent;
    requests.push(sent);
    const lines = answerFor(sent).map((l) => ({ who: [], unsure: [], dateWords: [], lasting: false, fact: null, ...l }));
    return Promise.resolve({
      content: [{ type: "text", text: JSON.stringify({ lines }), citations: null }],
      stop_reason: stopReason,
      usage: { input_tokens: 800, output_tokens: 120 },
    } as Message);
  },
  report: () => undefined,
};
const ref = (sent: Sent, text: string): string => sent.lines.find((l) => l.text === text)?.ref ?? "missing";
const friendRef = (sent: Sent, name: string): string => sent.friends.find((f) => f.name === name)?.ref ?? "missing";

interface Line {
  id: string;
  text: string;
  tags: { friendId: string; state: string }[];
  me: string | null;
  dates: { place: number; on: string; until: string | null; span: string; sure: boolean }[];
}
const line = (text: string) => ({ id: randomUUID(), text });
const page = async (who: Signed) => (await call(who, "GET", `/v1/notes/${DAY}`)).json<{ version: string | null; lines: Line[] }>();
const save = async (who: Signed, lines: { id: string; text: string }[]) =>
  call(who, "PUT", `/v1/notes/${DAY}`, { title: null, version: (await page(who)).version, lines });
const read = (who: Signed) => readLines(ai, pool, who.id, NOW, true);
const allow = (who: Signed) => call(who, "POST", "/v1/agent/consent", { allow: true });

const clearMonth = () => pool.query("delete from ai_calls where created_at >= '2032-06-01' and created_at < '2032-07-01'");
let a: Signed;
let priya: string;
beforeAll(async () => {
  await clearMonth();
  accounts = await testAccounts(pool, { ai });
});
beforeEach(async () => {
  accounts.clock.now = NOW;
  requests.length = 0;
  answerFor = () => [];
  stopReason = "end_turn";
  a = await signedUp("America/Los_Angeles");
  await allow(a);
  priya = await friend(a, "Priya");
  await friend(a, "Noah");
});
afterAll(async () => {
  await clearMonth();
  await accounts.app.close();
  await pool.end();
});

describe("readLines", () => {
  // The spec's example: "She's been vegetarian" after a Priya line is Priya's, with the Priya line above it as context;
  // "I'm away Jan 3 to 10" is Me. Each line is read once, and again only when its words change. Break: Nudge's tag
  // missing, context left out, or a read line sent again.
  it("tags each new line once, with tagged lines above it as context", async () => {
    const job = line("Priya got the Figma job");
    const veg = line("She's been vegetarian since last year");
    const away = line("I'm away Jan 3 to 10");
    await save(a, [job, veg, away]);
    answerFor = (sent) => [
      { ref: ref(sent, job.text), who: [friendRef(sent, "Priya")] },
      { ref: ref(sent, veg.text), who: [friendRef(sent, "Priya")], lasting: true, fact: "Priya is vegetarian" },
      { ref: ref(sent, away.text), who: ["me"] },
    ];
    await read(a);
    const first = requests[0] as Sent;
    expect(first.lines.find((l) => l.text === veg.text)?.above).toEqual([{ text: job.text, about: [friendRef(first, "Priya")] }]);
    expect((await page(a)).lines.map((l) => [l.tags, l.me])).toEqual([
      [[{ friendId: priya, state: "auto" }], null],
      [[{ friendId: priya, state: "auto" }], null],
      [[], "auto"],
    ]);
    // What Nudge knows has no route until S6.
    const known = await pool.query("select known, known_text from note_lines where id = $1", [veg.id]);
    expect(known.rows).toEqual([{ known: "nudge", known_text: "Priya is vegetarian" }]);
    await read(a);
    expect(requests).toHaveLength(1);
    await save(a, [job, { id: veg.id, text: "She's been vegan since last year" }, away]);
    await read(a);
    expect(requests[1]?.lines.map((l) => l.text)).toEqual(["She's been vegan since last year"]);
  });

  // Spec: "A line about nobody stays private: never sent again (not even as context)"; "Lines with crisis words are never
  // sent"; "code checks each label is on the list". Break: the pasta line sent as context, a crisis line sent, or a
  // made-up label tagging someone.
  it("never sends a line about nobody again, nor a crisis line, and ignores labels not on the list", async () => {
    const pasta = line("Need to try that lemon pasta recipe");
    const crisis = line("Some days I want to end it all");
    await save(a, [pasta, crisis]);
    answerFor = (sent) => [{ ref: ref(sent, pasta.text), who: ["none", "f9"] }];
    await read(a);
    expect(requests[0]?.lines.map((l) => l.text)).toEqual([pasta.text]);
    const after = line("She's moving to Denver");
    await save(a, [pasta, crisis, after]);
    await read(a);
    expect(requests[1]?.lines).toEqual([{ ref: expect.any(String) as string, text: after.text, above: [] }]);
    expect((await page(a)).lines.map((l) => l.tags)).toEqual([[], [], []]);
  });

  // Spec: the reading call copies date words and code reads them ("wensday", a typo code skips on save); words not in
  // the line are no date; a date you removed never comes back from the same words. Break: a typo left undated, an
  // invented date saved, or No date undone by the reading call.
  it("dates the line from the words it copies, never over a removed date", async () => {
    const surgery = line("Noah's surgery wensday");
    const dinner = line("Dinner with Priya on Friday");
    await save(a, [surgery, dinner]);
    await call(a, "PATCH", `/v1/notes/lines/${dinner.id}`, { date: { place: 1, to: null } });
    answerFor = (sent) => [
      { ref: ref(sent, surgery.text), dateWords: ["wensday", "Jan 5"] },
      { ref: ref(sent, dinner.text), dateWords: ["Friday"] },
    ];
    await read(a);
    expect((await page(a)).lines.map((l) => l.dates)).toEqual([[{ place: 1, on: "2032-06-16", until: null, span: "day", sure: true }], []]);
  });

  // From /code-review: a refused answer isn't paid for again on every save. Break: the same lines sent until the cap.
  it("reads a refused line once", async () => {
    await save(a, [line("Something the model turns down")]);
    stopReason = "refusal";
    await read(a);
    await read(a);
    expect(requests).toHaveLength(1);
  });

  // From /code-review: a fact holding a contact-detail marker isn't kept as "[phone 1]"; Nudge adds no friend to a line
  // already tagged (spec: "who it's about, for lines code didn't tag"); the same date words twice give one chip.
  // Break: "[phone 1]" in What Nudge knows, Noah added to a Priya line, or two Wednesday chips.
  it("keeps facts, tags and dates clean", async () => {
    const number = line("Noah's new number is 415 555 0142");
    const lunch = line("Lunch with Priya wensday");
    await save(a, [number, lunch]);
    answerFor = (sent) => [
      { ref: ref(sent, "Noah's new number is [phone 1]"), lasting: true, fact: "Noah's number is [phone 1]" },
      { ref: ref(sent, lunch.text), who: [friendRef(sent, "Priya"), friendRef(sent, "Noah")], dateWords: ["wensday", "Wensday"] },
    ];
    await read(a);
    const known = await pool.query("select known, known_text from note_lines where id = $1", [number.id]);
    expect(known.rows).toEqual([{ known: "nudge", known_text: null }]);
    const read2 = (await page(a)).lines[1];
    expect([read2?.tags, read2?.dates.map((d) => d.on)]).toEqual([[{ friendId: priya, state: "auto" }], ["2032-06-16"]]);
  });

  // Spec: no reading call before Allow; lines saved before Allow are read once it's given; 100 a day of its own. Phone
  // numbers never leave. Break: lines sent without Allow, left unread after it, sent past the cap, or a number sent.
  it("waits for Allow and the day's cap, and masks contact details", async () => {
    const b = await signedUp("America/Los_Angeles");
    await save(b, [line("Noah's new number is 415 555 0142")]);
    await read(b);
    expect(requests).toHaveLength(0);
    await allow(b);
    await pool.query(
      `insert into ai_calls (user_id, purpose, model, input_tokens, output_tokens, cost_usd, result, created_at)
       select $1, 'read_lines', 'claude-haiku-5-5', 1, 1, 0, 'ok', $2 from generate_series(1, 100)`,
      [b.id, NOW],
    );
    await read(b);
    expect(requests).toHaveLength(0);
    await pool.query("delete from ai_calls where user_id = $1", [b.id]);
    await read(b);
    expect(requests.map((r) => r.lines.map((l) => l.text))).toEqual([["Noah's new number is [phone 1]"]]);
  });
});
