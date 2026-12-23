import { randomUUID } from "node:crypto";
import type { Message, MessageCreateParamsNonStreaming } from "@anthropic-ai/sdk/resources/messages";
import pg from "pg";
import { afterAll, beforeAll, beforeEach, describe, expect, it } from "vitest";
import type { Ai } from "../../src/modules/ai/nudges.js";
import { readLines } from "../../src/modules/ai/read-lines.js";
import { testAccounts, type TestAccounts } from "../support/accounts.js";
import { allowAi } from "../support/consent.js";
import { promiseHelpers, type Signed } from "../support/promises.js";

// What Nudge knows on a line (specs/015-notes, "What Nudge knows"; tasks S6): the reading call adds a lasting line,
// you add or remove any, and a removed one stays removed. Anthropic faked, the real database. Wed Jul 14 2032, 10 AM in
// Los Angeles: a month only this test's calls use. Never the real AI (AI tests paused).
const pool = new pg.Pool({ connectionString: process.env.DATABASE_URL, max: 2 });
let accounts: TestAccounts;
const { call, signedUp, friend } = promiseHelpers(() => accounts);
const DAY = "2032-07-14";
const NOW = new Date("2032-07-14T17:00:00Z");

interface Sent {
  friends: { ref: string; name: string }[];
  lines: { ref: string; text: string }[];
}
// The fake Anthropic: every line it's sent is about Priya and lasting, worded as `fact`.
let fact: string | null = "Priya is vegetarian";
const ai: Ai = {
  ask: (request: MessageCreateParamsNonStreaming) => {
    const sent = JSON.parse(request.messages[0]?.content as string) as Sent;
    const priyaRef = sent.friends.find((f) => f.name === "Priya")?.ref ?? "missing";
    const lines = sent.lines.map((l) => ({ ref: l.ref, who: [priyaRef], unsure: [], dateWords: [], lasting: true, fact, share: "open", replaces: [] }));
    return Promise.resolve({
      content: [{ type: "text", text: JSON.stringify({ lines }), citations: null }],
      stop_reason: "end_turn",
      usage: { input_tokens: 800, output_tokens: 120 },
    } as Message);
  },
  report: () => undefined,
};

interface Line {
  id: string;
  text: string;
  known: string | null;
}
const line = (text: string) => ({ id: randomUUID(), text });
const page = async (who: Signed) => (await call(who, "GET", `/v1/notes/${DAY}`)).json<{ version: string | null; lines: Line[] }>();
const save = async (who: Signed, lines: { id: string; text: string }[]) =>
  call(who, "PUT", `/v1/notes/${DAY}`, { title: null, version: (await page(who)).version, lines });
const read = (who: Signed) => readLines(ai, pool, who.id, NOW, true);
const known = async (who: Signed) => (await page(who)).lines.map((l) => l.known);
const patch = (who: Signed, id: string, body: object) => call(who, "PATCH", `/v1/notes/lines/${id}`, body);

const clearMonth = () => pool.query("delete from ai_calls where created_at >= '2032-07-01' and created_at < '2032-08-01'");
let a: Signed;
beforeAll(async () => {
  await clearMonth();
  accounts = await testAccounts(pool, { ai });
});
beforeEach(async () => {
  accounts.clock.now = NOW;
  fact = "Priya is vegetarian";
  a = await signedUp("America/Los_Angeles");
  await allowAi(pool, a.id);
  await friend(a, "Priya");
});
afterAll(async () => {
  await clearMonth();
  await accounts.app.close();
  await pool.end();
});

describe("What Nudge knows on a line", () => {
  // Spec: "Nudge adds facts itself when it reads the line"; "Every item can be removed with one tap, and from then on
  // the AI never gets it". Break: the line not marked Nudge's, or a removed fact added again after an edit.
  it("is Nudge's once a lasting line is read, and a removed one stays removed", async () => {
    const veg = line("She's been vegetarian since last year");
    await save(a, [veg]);
    expect(await known(a)).toEqual([null]);
    await read(a);
    expect(await known(a)).toEqual(["nudge"]);

    const removed = await patch(a, veg.id, { known: "removed" });
    expect(removed.statusCode).toBe(200);
    expect(removed.json<{ lines: Line[] }>().lines.map((l) => l.known)).toEqual([null]);
    // Edited, so read again: the AI still calls it lasting, and Nudge doesn't add it back.
    await save(a, [{ id: veg.id, text: "She's been vegetarian since last spring" }]);
    await read(a);
    expect(await known(a)).toEqual([null]);
  });

  // Spec: "you can add or remove any; one you add by hand keeps your line's words". Break: a hand-added fact not
  // saved as yours, or Nudge's shorter wording kept over your words.
  it("is yours when you add it by hand, in your line's words", async () => {
    const nuts = line("Priya is allergic to nuts");
    await save(a, [nuts]);
    const added = await patch(a, nuts.id, { known: "you" });
    expect(added.json<{ lines: Line[] }>().lines.map((l) => l.known)).toEqual(["you"]);
    // The reading call never overwrites yours.
    fact = "Allergic to nuts";
    await read(a);
    expect(await known(a)).toEqual(["you"]);
    const stored = await pool.query("select known_text from note_lines where id = $1", [nuts.id]);
    expect(stored.rows).toEqual([{ known_text: null }]);
  });

  // Break: another account's line changed.
  it("can't be changed on someone else's line", async () => {
    const veg = line("Priya is vegetarian");
    await save(a, [veg]);
    const b = await signedUp("America/Los_Angeles");
    expect((await patch(b, veg.id, { known: "you" })).statusCode).toBe(404);
    expect(await known(a)).toEqual([null]);
  });
});
