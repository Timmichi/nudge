import { randomUUID } from "node:crypto";
import pg from "pg";
import { afterAll, beforeAll, beforeEach, describe, expect, it } from "vitest";
import { testAccounts, type TestAccounts } from "../support/accounts.js";
import { promiseHelpers, type Signed } from "../support/promises.js";

// What the app sends and is told about "Nudge won't use this" (specs/015-notes, "A line Nudge won't use"; the shapes are
// in its plan.md, "Routes"). Real database, faked clock: Mon Dec 21 2026, 10 AM in Los Angeles.
const pool = new pg.Pool({ connectionString: process.env.DATABASE_URL, max: 3 });
const DAY = "2026-12-21";
let accounts: TestAccounts;
const { call, signedUp, friend } = promiseHelpers(() => accounts);
let a: Signed;
let priya: string;

interface Marks {
  wontUse: boolean;
  lines: { id: string; known: string | null; wontUse: boolean }[];
}
// A note with these lines, saved by id; answers the lines' ids.
const saved = async (note: string, ...texts: string[]) => {
  const lines = texts.map((text) => ({ id: randomUUID(), text }));
  expect((await call(a, "PUT", `/v1/notes/one/${note}`, { version: null, lines })).statusCode).toBe(200);
  return lines.map((l) => l.id);
};
const patch = (line: string, what: object, who = a) => call(who, "PATCH", `/v1/notes/lines/${line}`, what);
// The note's mark, then each line's.
const marks = ({ wontUse, lines }: Marks) => [wontUse, ...lines.map((l) => l.wontUse)];
const note = async (id: string) => marks((await call(a, "GET", `/v1/notes/one/${id}`)).json<Marks>());

beforeAll(async () => {
  accounts = await testAccounts(pool);
});
beforeEach(async () => {
  accounts.clock.now = new Date("2026-12-21T18:00:00Z");
  a = await signedUp("America/Los_Angeles");
  priya = await friend(a, "Priya");
});
afterAll(async () => {
  await accounts.app.close();
  await pool.end();
});

describe("PATCH /v1/notes/lines/:id", () => {
  // "`wontUse` is true on a line marked … and on a note marked whole, each its own mark." Break: the note's mark shown on
  // its lines or a line's on its note, so the app can't tell which one to allow.
  it("marks and allows a line or its whole note, and says which", async () => {
    const id = randomUUID();
    const [tea = "", secret = ""] = await saved(id, "Priya likes tea", "Priya is leaving Jun");
    expect(marks((await patch(secret, { known: "removed" })).json<Marks>())).toEqual([false, false, true]);
    expect(marks((await patch(tea, { known: "removed", wholeNote: true })).json<Marks>())).toEqual([true, false, true]);
    expect(await note(id)).toEqual([true, false, true]);
    expect(marks((await patch(tea, { known: "allowed", wholeNote: true })).json<Marks>())).toEqual([false, false, true]);
    expect(marks((await patch(secret, { known: "allowed" })).json<Marks>())).toEqual([false, false, false]);
  });

  // "`wholeNote` with anything else is a 400." Break: `wholeNote: false` taken as this line only, or a fact added to a
  // whole note.
  it("refuses wholeNote with anything but removed or allowed", async () => {
    const id = randomUUID();
    const [tea = ""] = await saved(id, "Priya likes tea");
    for (const what of [{ known: "removed", wholeNote: false }, { known: "you", wholeNote: true }, { wholeNote: true }]) {
      expect((await patch(tea, what)).statusCode).toBe(400);
    }
    expect(await note(id)).toEqual([false, false]);
  });

  // Row rules: another account's line answers 404. Break: B marks or allows A's line or note by its id.
  it("answers 404 for another account's line, and changes nothing", async () => {
    const id = randomUUID();
    const [tea = "", secret = ""] = await saved(id, "Priya likes tea", "Priya is leaving Jun");
    await patch(secret, { known: "removed" });
    const b = await signedUp("America/Los_Angeles");
    for (const what of [{ known: "removed" }, { known: "removed", wholeNote: true }]) expect((await patch(tea, what, b)).statusCode).toBe(404);
    expect((await patch(secret, { known: "allowed" }, b)).statusCode).toBe(404);
    expect(await note(id)).toEqual([false, false, true]);
  });

  // "Its `known` is then null, as before." Break: an app from before the mark sent a value it can't read.
  it("answers an app that sends removed as it always did", async () => {
    const [tea = ""] = await saved(randomUUID(), "Priya likes tea");
    expect((await patch(tea, { known: "you" })).json()).toMatchObject({ lines: [{ known: "you" }] });
    const removed = await patch(tea, { known: "removed" });
    expect(removed.statusCode).toBe(200);
    expect(removed.json()).toMatchObject({ lines: [{ id: tea, text: "Priya likes tea", known: null, tags: [{ friendId: priya }] }] });
  });
});

describe("every answer with notes in it", () => {
  // Break: one screen that shows a marked line as an ordinary one.
  it("says the marks on a day's page, in the list, in a search and on the friend's page", async () => {
    const [marked = ""] = await saved(randomUUID(), "Priya is leaving Jun", "Priya likes tea");
    expect(marks((await call(a, "GET", "/v1/notes/2026-12-20")).json<Marks>())).toEqual([false]);
    await patch(marked, { known: "removed" });
    await patch(marked, { known: "removed", wholeNote: true });
    expect(marks((await call(a, "GET", `/v1/notes/${DAY}`)).json<Marks>())).toEqual([true, true, false]);
    expect((await call(a, "GET", "/v1/notes/list")).json<{ notes: Marks[] }>().notes.map(marks)).toEqual([[true, true, false]]);
    for (const url of ["/v1/notes/search?q=priya", `/v1/friends/${priya}/notes`]) {
      expect((await call(a, "GET", url)).json<Marks>().lines.map((l) => l.wontUse)).toEqual([true, false]);
    }
  });

  // "`by` who added the fact, for Undo." Break: Undo on a fact you added puts it back as Nudge's, or the reverse.
  it("says who added each fact about a friend and about you", async () => {
    const [tea = "", cat = "", vegan = "", early = ""] = await saved(randomUUID(), "Priya likes tea", "Priya has a cat", "I'm vegan", "I get up early");
    await pool.query("update note_lines set known = 'nudge', known_text = text, share = 'open', read_at = now() where id = any($1::uuid[])", [[tea, vegan]]);
    await pool.query("update note_lines set about_me = 'auto' where id = $1", [vegan]);
    for (const [id, what] of [[cat, { known: "you" }], [early, { known: "you", me: "you" }]] as const) expect((await patch(id, what)).statusCode).toBe(200);
    const by = (facts: { lineId: string; by: string }[]) => Object.fromEntries(facts.map((f) => [f.lineId, f.by]));
    const friends = (await call(a, "GET", `/v1/friends/${priya}/notes`)).json<{ knows: { facts: { lineId: string; by: string }[] } }>();
    expect(by(friends.knows.facts)).toEqual({ [tea]: "nudge", [cat]: "you" });
    expect(by((await call(a, "GET", "/v1/knows")).json<{ you: { lineId: string; by: string }[] }>().you)).toEqual({ [vegan]: "nudge", [early]: "you" });
  });
});
