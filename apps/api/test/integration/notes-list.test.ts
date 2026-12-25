import { randomUUID } from "node:crypto";
import pg from "pg";
import { afterAll, beforeAll, beforeEach, describe, expect, it } from "vitest";
import { testAccounts, type TestAccounts } from "../support/accounts.js";
import { promiseHelpers, type Signed } from "../support/promises.js";

// Notes as one running list, by note id (specs/015-notes, "One running list"), on the real database with a faked
// clock. One note a day here; several a day are in notes-same-day.test.ts.
const pool = new pg.Pool({ connectionString: process.env.DATABASE_URL, max: 2 });
let accounts: TestAccounts;
const { call, signedUp, friend } = promiseHelpers(() => accounts);

// Los Angeles (UTC-8).
const la = (local: string) => new Date(new Date(`${local}Z`).getTime() + 8 * 3600_000);
let a: Signed;
let noah: string;

interface Note {
  id: string;
  day: string;
  version: string | null;
  lines: { id: string; text: string; tags: { friendId: string; state: string }[] }[];
}
const line = (text: string) => ({ id: randomUUID(), text });
// A new note saying `text` on the clock's day. One a day here, so it's saved by its day.
const write = async (who: Signed, day: string, ...texts: string[]) => {
  accounts.clock.now = la(`${day}T10:00:00`);
  const saved = await call(who, "PUT", `/v1/notes/${day}`, { lines: texts.map(line) });
  expect(saved.statusCode).toBe(200);
  return saved.json<Omit<Note, "id">>();
};
const list = async (who: Signed, query = "") => (await call(who, "GET", `/v1/notes/list${query}`)).json<{ notes: Note[]; more: boolean }>();
const words = (found: { notes: Note[] }) => found.notes.map((n) => n.lines[0]?.text);

beforeAll(async () => {
  accounts = await testAccounts(pool);
});
beforeEach(async () => {
  accounts.clock.now = la("2026-12-21T10:00:00");
  a = await signedUp("America/Los_Angeles");
  noah = await friend(a, "Noah");
  await friend(a, "Priya");
});
afterAll(async () => {
  await accounts.app.close();
  await pool.end();
});

describe("the running list", () => {
  // Spec: "one running list, newest first"; a note says who it's about by itself. Break: oldest first, the tag
  // missing, or the note filed under another day.
  it("lists whole notes newest first, dated the day they were written", async () => {
    await write(a, "2026-12-20", "Priya loves ramen");
    const newest = await write(a, "2026-12-21", "Noah has a job interview on Tuesday");
    const found = await list(a);
    expect(words(found)).toEqual(["Noah has a job interview on Tuesday", "Priya loves ramen"]);
    expect(found.more).toBe(false);
    expect(found.notes[0]).toEqual({ id: expect.any(String) as string, day: "2026-12-21", version: newest.version, wontUse: false, lines: newest.lines });
    expect(newest.lines[0]?.tags).toEqual([{ friendId: noah, state: "auto" }]);
  });

  // "Existing notes stay: each day's page becomes one note, still openable." Break: a page the app before the list
  // saved cut to its first line, or someone else's note opened by its id.
  it("opens a day's page as one note, only for you", async () => {
    await write(a, "2026-12-18", "Camping with Noah", "Priya brought the stove");
    const [note] = (await list(a)).notes;
    const url = `/v1/notes/one/${note?.id ?? ""}`;
    expect((await call(a, "GET", url)).json<Note>()).toEqual(note);
    expect(note?.lines.map((l) => l.text)).toEqual(["Camping with Noah", "Priya brought the stove"]);
    expect((await call(await signedUp("America/Los_Angeles"), "GET", url)).statusCode).toBe(404);
  });

  // Spec: "Tap a face to see only notes about that friend". Break: everyone's notes, or a note you said isn't about
  // them; another person's friend answered as an empty list.
  it("shows only a friend's notes, leaving out one whose tag you took off", async () => {
    const removed = await write(a, "2026-12-19", "Noah's ark is a story");
    await write(a, "2026-12-20", "Noah is allergic to cashews");
    await write(a, "2026-12-21", "Priya can't eat peanuts");
    await call(a, "PATCH", `/v1/notes/lines/${removed.lines[0]?.id ?? ""}`, { tags: { remove: [noah] } });
    expect(words(await list(a, `?friendId=${noah}`))).toEqual(["Noah is allergic to cashews"]);
    const other = await signedUp("America/Los_Angeles");
    expect((await call(other, "GET", `/v1/notes/list?friendId=${noah}`)).statusCode).toBe(404);
  });

  // 30 notes a page, the next page from the last note's id. Break: a note shown twice or skipped between pages.
  it("pages by the last note shown", async () => {
    for (let day = 1; day <= 31; day++) {
      await write(a, `2026-10-${String(day).padStart(2, "0")}`, `Note ${String(day)}`);
    }
    const first = await list(a);
    expect([first.notes.length, first.more, words(first)[0]]).toEqual([30, true, "Note 31"]);
    const rest = await list(a, `?before=${first.notes[29]?.id ?? ""}`);
    expect([words(rest), rest.more]).toEqual([["Note 1"], false]);
  });
});
