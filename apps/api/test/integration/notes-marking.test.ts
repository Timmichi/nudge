import { randomUUID } from "node:crypto";
import pg from "pg";
import { afterAll, beforeAll, beforeEach, describe, expect, it } from "vitest";
import { createKnowsStore } from "../../src/modules/notes/knows.js";
import { createLineChanger, type LineChange } from "../../src/modules/notes/line-change.js";
import { testAccounts, type TestAccounts } from "../support/accounts.js";
import { promiseHelpers, type Signed } from "../support/promises.js";

// Marking a line or a whole note "Nudge won't use this", and letting Nudge use it again (specs/015-notes, "A line Nudge
// won't use"). Which jobs then leave it out is notes-wont-use.test.ts. Real database, faked clock: Mon Dec 21 2026, 10 AM
// in Los Angeles.
const pool = new pg.Pool({ connectionString: process.env.DATABASE_URL, max: 3 });
let accounts: TestAccounts;
const { call, signedUp, friend } = promiseHelpers(() => accounts);
let a: Signed;
let priya: string;

interface Line {
  id: string;
  text: string;
}
const line = (text: string): Line => ({ id: randomUUID(), text });
// Saves your note as typed, over whatever version it has.
const save = async (note: string, ...lines: Line[]) => {
  const was = await call(a, "GET", `/v1/notes/one/${note}`);
  const version = was.statusCode === 200 ? was.json<{ version: string }>().version : null;
  const saved = await call(a, "PUT", `/v1/notes/one/${note}`, { version, lines });
  expect(saved.statusCode).toBe(200);
  return saved.json<{ lines: Line[] }>().lines;
};
const change = async (id: string, what: LineChange, who = a) => (await createLineChanger(pool).changeLine(who.id, id, what)).status;
const row = async (id: string) =>
  (await pool.query("select known, known_text as fact, read_at is not null as read, replaced_by::text as by from note_lines where id = $1", [id])).rows[0] as unknown;
const noteMarked = async (note: string) => (await pool.query<{ wont_use: boolean }>("select wont_use from notes where id = $1", [note])).rows[0]?.wont_use;
// What the reading call saves for a lasting line, with the older fact it replaced.
const factOn = async (id: string, fact: string, replaces: string | null = null) => {
  await pool.query("update note_lines set known = 'nudge', known_text = $2, share = 'open', read_at = now() where id = $1", [id, fact]);
  if (replaces !== null) await pool.query("update note_lines set replaced_by = $2 where id = $1", [replaces, id]);
};
const knows = async () => {
  const found = await createKnowsStore(pool).knows(a.id, priya, "2026-12-21");
  return { facts: found?.facts.map((f) => f.text), struck: found?.replaced.map((r) => r.text) };
};
const numbersOn = (id: string, db: Pick<pg.PoolClient, "query"> = pool) =>
  db.query("insert into note_line_vectors (line_id, user_id, vector, model) values ($1, $2, $3, 'voyage-4-lite/512')", [id, a.id, Buffer.alloc(512)]);
const numbered = async () => (await pool.query<{ id: string }>("select line_id::text as id from note_line_vectors where user_id = $1", [a.id])).rows.map((r) => r.id);
// An open nudge on Today from the line, or a promise made from one.
const nudgeFrom = async (id: string, kind: "nudge" | "promise" = "nudge") => {
  const made = await pool.query<{ id: string }>(
    `insert into bubbles (kind, nudge_type, text, counts_as, day, written_by, from_line)
     values ($2, 'just_in_time', 'Bring Priya soup', 'give', '2026-12-21', 'nudge', $1) returning id`,
    [id, kind],
  );
  const bubble = made.rows[0]?.id ?? "";
  await pool.query("insert into bubble_members (bubble_id, user_id, friend_id, nudge_key, promised_on) values ($1, $2, $3, $4, $5)", [
    bubble,
    a.id,
    priya,
    `note:${priya}:${id}:${kind === "promise" ? "2026-12-24" : "undated"}`,
    kind === "promise" ? "2026-12-21" : null,
  ]);
  return bubble;
};
const stateOf = async (bubble: string) => (await pool.query<{ state: string }>("select state from bubble_members where bubble_id = $1", [bubble])).rows[0]?.state;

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

const both: [string, LineChange][] = [
  ["a line", {}],
  ["a whole note", { wholeNote: true }],
];

describe("marking", () => {
  // "Any line can be marked, fact or not"; "The line's numbers for search are deleted. An open nudge made from it ends,
  // and Undo doesn't bring it back. A promise you made from it stays." Break: any of them left, or another note's touched.
  it.each(both)("%s deletes its search numbers and ends its nudge, for good, and keeps a promise", async (_name, whole) => {
    const [sick, other] = [line("Priya is sick"), line("Priya paints")];
    await save(randomUUID(), sick);
    await save(randomUUID(), other);
    for (const l of [sick, other]) await numbersOn(l.id);
    const [open, promise, kept] = [await nudgeFrom(sick.id), await nudgeFrom(sick.id, "promise"), await nudgeFrom(other.id)];
    expect(await change(sick.id, { ...whole, known: "removed" })).toBe("changed");
    expect(await numbered()).toEqual([other.id]);
    expect(await change(sick.id, { ...whole, known: "allowed" })).toBe("changed");
    expect([await stateOf(open), await stateOf(promise), await stateOf(kept)]).toEqual(["not_needed", "open", "open"]);
  });

  // Break: the numbers deleted before the mark is written, so ones being saved at that moment stay behind it.
  it.each(both)("%s waits for numbers being saved, and deletes them too", async (_name, whole) => {
    const sick = line("Priya is sick");
    await save(randomUUID(), sick);
    const filling = await pool.connect();
    try {
      await filling.query("begin");
      await filling.query("select 1 from note_lines l join notes n on n.id = l.note_id where l.id = $1 for share", [sick.id]);
      await numbersOn(sick.id, filling);
      const pid = (await filling.query<{ pid: number }>("select pg_backend_pid() as pid")).rows[0]?.pid;
      const marked = change(sick.id, { ...whole, known: "removed" });
      await expect.poll(async () => (await pool.query("select 1 from pg_stat_activity where $1 = any(pg_blocking_pids(pid))", [pid])).rowCount).toBe(1);
      await filling.query("commit");
      await marked;
    } finally {
      filling.release();
    }
    expect(await numbered()).toEqual([]);
  });

  // "A whole note has its own mark, and its lines keep theirs." Break: every line marked with the note, or allowing the
  // note letting Nudge use a line you marked by itself.
  it("a whole note leaves its lines' own marks alone, on and off", async () => {
    const [note, tea, secret] = [randomUUID(), line("Priya likes tea"), line("Priya is leaving Jun")];
    await save(note, tea, secret);
    await factOn(tea.id, "Likes tea");
    await change(secret.id, { known: "removed" });
    await change(tea.id, { known: "removed", wholeNote: true });
    expect([await noteMarked(note), await row(tea.id), await row(secret.id)]).toMatchObject([true, { known: "nudge" }, { known: "removed" }]);
    await change(tea.id, { known: "allowed", wholeNote: true });
    expect([await noteMarked(note), await row(tea.id), await row(secret.id)]).toMatchObject([false, { known: "nudge" }, { known: "removed" }]);
  });

  // Break: someone else's line marked, or `wholeNote` with "you" or nothing taken as a mark.
  it("refuses another person's line, and a whole note with no mark to set", async () => {
    const [note, tea] = [randomUUID(), line("Priya likes tea")];
    await save(note, tea);
    const b = await signedUp("America/Los_Angeles");
    for (const [, whole] of both) expect(await change(tea.id, { ...whole, known: "removed" }, b)).toBe("not_found");
    for (const what of [{ known: "you" }, { me: "you" }] as const) expect(await change(tea.id, { ...what, wholeNote: true })).toBe("bad_request");
    expect([await noteMarked(note), await row(tea.id)]).toMatchObject([false, { known: null }]);
  });
});

describe("Let Nudge use this", () => {
  // "Brings Nudge's fact back in the same words"; "a fact a newer one replaced comes back struck through". Break: the
  // wording lost, or an old fact back as current.
  it("brings the fact back in the same words, struck through if a newer one replaced it", async () => {
    const [meat, veg] = [line("Priya eats meat"), line("Priya's vegetarian now")];
    await save(randomUUID(), meat, veg);
    await factOn(meat.id, "Eats meat");
    await factOn(veg.id, "Vegetarian", meat.id);
    for (const l of [meat, veg]) await change(l.id, { known: "removed" });
    expect(await knows()).toEqual({ facts: [], struck: [] });
    for (const l of [meat, veg]) await change(l.id, { known: "allowed" });
    expect(await knows()).toEqual({ facts: ["Vegetarian"], struck: ["Eats meat"] });
  });

  // "If there was none, or you changed the line since, the line is read again"; "Undo on a fact you added puts it back as
  // yours". Break: a line never read, or old wording kept for new words; or a line that isn't marked read again.
  it("has the line read again when it has no fact, or new words", async () => {
    const [note, plain, tea, yours] = [randomUUID(), line("Priya called"), line("Priya likes tea"), line("Priya has a cat")];
    await save(note, plain, tea, yours);
    await pool.query("update note_lines set read_at = now() where note_id = $1", [note]);
    await factOn(tea.id, "Likes tea");
    await change(yours.id, { known: "you" });
    await change(yours.id, { known: "allowed" });
    expect(await row(yours.id)).toMatchObject({ known: "you", read: true });
    for (const l of [plain, tea, yours]) await change(l.id, { known: "removed" });
    await save(note, plain, { ...tea, text: "Priya likes coffee" }, yours);
    for (const l of [plain, tea]) await change(l.id, { known: "allowed" });
    await change(yours.id, { known: "you" });
    expect([await row(plain.id), await row(tea.id)]).toMatchObject([{ known: null, read: false }, { known: null, fact: null, read: false }]);
    expect(await row(yours.id)).toMatchObject({ known: "you", read: true });
  });
});

describe("a marked line stays marked", () => {
  // "× on a newer fact leaves the older one struck through." Break: old news used again once you mark the newer line, or
  // edit it. After Let Nudge use this the new words are judged afresh, so the old fact is current until then.
  it.each(["allowed", "you"] as const)("and what it replaced stays struck through, also after an edit, until it's %s", async (known) => {
    const [note, meat, veg] = [randomUUID(), line("Priya eats meat"), line("Priya's vegetarian now")];
    await save(note, meat, veg);
    await factOn(meat.id, "Eats meat");
    await factOn(veg.id, "Vegetarian", meat.id);
    await change(veg.id, { known: "removed" });
    expect(await knows()).toEqual({ facts: [], struck: ["Eats meat"] });
    await save(note, meat, { ...veg, text: "Priya's vegan now" });
    // Another line allowed changes nothing here.
    await change(meat.id, { known: "allowed" });
    expect(await knows()).toEqual({ facts: [], struck: ["Eats meat"] });
    await change(veg.id, { known });
    expect(await row(meat.id)).toMatchObject({ by: null });
    expect((await knows()).facts).toEqual(known === "you" ? ["Eats meat", "Priya's vegan now"] : ["Eats meat"]);
  });

  // The same for a line in a marked note. Break: old news used while the note is marked; or, once it's allowed, struck out
  // by words that are gone, also when the fact was yours, which stays in its new words.
  it.each(["nudge", "you"])("in a marked note, and what it replaced stays struck through until the note is allowed (a fact by %s)", async (by) => {
    const [old, note, meat, veg] = [randomUUID(), randomUUID(), line("Priya eats meat"), line("Priya's vegetarian now")];
    await save(old, meat);
    await save(note, veg);
    await factOn(meat.id, "Eats meat");
    await factOn(veg.id, "Vegetarian", meat.id);
    if (by === "you") await change(veg.id, { known: "you" });
    await change(veg.id, { known: "removed", wholeNote: true });
    await save(note, { ...veg, text: "Priya's vegan now" });
    await change(meat.id, { known: "allowed" });
    expect(await knows()).toEqual({ facts: [], struck: ["Eats meat"] });
    await change(veg.id, { known: "allowed", wholeNote: true });
    expect(await knows()).toEqual({ facts: by === "you" ? ["Priya's vegan now", "Eats meat"] : ["Eats meat"], struck: [] });
  });

  // "Split it and every piece is marked; join it to another line and the joined line is marked." Break: a private half
  // read by the AI; a join missed for a capital or a full stop; or a line marked for no reason when a marked one is deleted.
  it("split in two, or joined to the line above, whose nudge ends", async () => {
    const [note, tea, secret, other] = [randomUUID(), line("Priya likes tea"), line("She's leaving Jun. She told only me."), line("Priya paints")];
    await save(note, tea, secret, other);
    await change(secret.id, { known: "removed" });
    const open = await nudgeFrom(tea.id);
    const half = line("She told only me.");
    await save(note, tea, { ...secret, text: "She's leaving Jun." }, half, other);
    expect([await row(secret.id), await row(half.id)]).toMatchObject([{ known: "removed" }, { known: "removed" }]);
    await save(note, { ...tea, text: "Priya likes tea, she's leaving Jun" }, { ...other, text: "Priya paints a lot" });
    expect([await row(tea.id), await row(other.id)]).toMatchObject([{ known: "removed" }, { known: null }]);
    expect(await stateOf(open)).toBe("not_needed");
  });

  // Break: half of a marked line moved into the line below or a new one, or cut off by a line break, and read there.
  it("in part, when a sentence moves to the next line or a line break is typed in it", async () => {
    const [note, secret, below, word] = [randomUUID(), line("She's leaving Jun. She told only me."), line("Priya paints"), line("Pregnant")];
    await save(note, secret, below, word);
    for (const l of [secret, word]) await change(l.id, { known: "removed" });
    const typed = [{ ...secret, text: "She's leaving Jun.\nKeep quiet" }, { ...below, text: "She told only me. Priya paints" }, line("Priya is Pregnant")];
    const lines = await save(note, ...typed);
    expect(lines.map((l) => l.text)).toEqual(["She's leaving Jun.", "Keep quiet", "She told only me. Priya paints", "Priya is Pregnant"]);
    for (const l of lines) expect(await row(l.id)).toMatchObject({ known: "removed" });
  });

  // Break: "tea" found in "team", or in a line that had the same words before the marked one was deleted.
  it("but a line that took nothing from it doesn't", async () => {
    const [note, tea, secret, called, leo] = [randomUUID(), line("tea"), line("Priya's moving"), line("Priya called"), line("Leo says Priya's moving")];
    await save(note, tea, secret, called, leo);
    for (const l of [tea, secret]) await change(l.id, { known: "removed" });
    await save(note, { ...called, text: "Priya called the team" }, { ...leo, text: "Leo says Priya's moving soon" });
    expect([await row(called.id), await row(leo.id)]).toMatchObject([{ known: null }, { known: null }]);
  });
});
