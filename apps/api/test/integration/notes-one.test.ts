import { randomUUID } from "node:crypto";
import pg from "pg";
import { afterAll, beforeAll, beforeEach, describe, expect, it } from "vitest";
import { testAccounts, type TestAccounts } from "../support/accounts.js";
import { promiseHelpers, type Signed } from "../support/promises.js";

// One note of the running list, saved by its id (specs/015-notes, "One running list"), on the real database with a
// faked clock.
const pool = new pg.Pool({ connectionString: process.env.DATABASE_URL, max: 2 });
let accounts: TestAccounts;
const { call, signedUp, friend } = promiseHelpers(() => accounts);

// Los Angeles (UTC-8). Monday 21 December 2026, 10 am there.
const la = (local: string) => new Date(new Date(`${local}Z`).getTime() + 8 * 3600_000);
let a: Signed;
let noah: string;

interface Note {
  id: string;
  day: string;
  version: string | null;
  lines: { id: string; text: string; writtenOn: string; tags: { friendId: string; state: string }[] }[];
  crisis: boolean;
}
const line = (text: string) => ({ id: randomUUID(), text });
const save = (who: Signed, id: string, version: string | null, lines: { id: string; text: string }[]) =>
  call(who, "PUT", `/v1/notes/one/${id}`, { version, lines });
// A new note saying `text`, written at the clock's moment.
const write = async (who: Signed, text: string) => {
  const saved = await save(who, randomUUID(), null, [line(text)]);
  expect(saved.statusCode).toBe(200);
  return saved.json<Note>();
};
const words = async (who: Signed) => (await call(who, "GET", "/v1/notes/list")).json<{ notes: Note[] }>().notes.map((n) => n.lines[0]?.text);

beforeAll(async () => {
  accounts = await testAccounts(pool);
});
beforeEach(async () => {
  accounts.clock.now = la("2026-12-21T10:00:00");
  a = await signedUp("America/Los_Angeles");
  noah = await friend(a, "Noah");
});
afterAll(async () => {
  await accounts.app.close();
  await pool.end();
});

describe("PUT /v1/notes/one/:id", () => {
  // Spec: "a friend named in the words shows by itself, and the day is added by itself". Break: a new note filed under
  // another day or id, or its friend not tagged.
  it("makes a note with the app's id, dated today and tagged", async () => {
    const id = randomUUID();
    const job = line("Noah has a job interview on Tuesday");
    // A left-out version is a new note: the app's generated client leaves a nil out.
    const saved = await call(a, "PUT", `/v1/notes/one/${id.toUpperCase()}`, { lines: [job] });
    expect(saved.json<Note>()).toMatchObject({
      id,
      day: "2026-12-21",
      crisis: false,
      lines: [{ ...job, writtenOn: "2026-12-21", tags: [{ friendId: noah, state: "auto" }] }],
    });
  });

  // Written with no signal on Friday Dec 18 and sent on Monday Dec 21: "tomorrow" is Saturday. Break: the note under
  // Monday with a date of Tuesday; or an old line of a note taking the new day with it.
  it("keeps the day words were written when they're sent later", async () => {
    const path = `/v1/notes/one/${randomUUID()}`;
    const lands = line("Noah lands tomorrow");
    const note = (await call(a, "PUT", path, { lines: [lands], writtenOn: "2026-12-18" })).json<Note>();
    expect(note).toMatchObject({ day: "2026-12-18", lines: [{ writtenOn: "2026-12-18", dates: [{ on: "2026-12-19" }] }] });
    const more = { version: note.version, lines: [lands, line("Sam comes tomorrow")], writtenOn: "2026-12-20" };
    expect((await call(a, "PUT", path, more)).json<Note>()).toMatchObject({
      day: "2026-12-18",
      lines: [{ writtenOn: "2026-12-18" }, { writtenOn: "2026-12-20", dates: [{ on: "2026-12-21" }] }],
    });
    // A day to come counts as today.
    const ahead = await call(a, "PUT", `/v1/notes/one/${randomUUID()}`, { lines: [line("Hi")], writtenOn: "2026-12-25" });
    expect(ahead.json<Note>().day).toBe("2026-12-21");
  });

  // Two phones, and an answer lost on the way. Break: the older words winning, or a second copy of a new note.
  it("refuses a save from an old version, and a second first save", async () => {
    const note = await write(a, "Noah is sick");
    const again = await save(a, note.id, null, [line("Noah is sick")]);
    expect([again.statusCode, again.json()]).toEqual([409, { error: "changed" }]);
    expect((await save(a, note.id, note.version, [line("Noah is better")])).statusCode).toBe(200);
    expect((await save(a, note.id, "2026-12-01T00:00:00.000Z", [line("Old words")])).statusCode).toBe(409);
    expect(await words(a)).toEqual(["Noah is better"]);
  });

  // "Existing notes stay: still editable." Break: an edit by id moving an old page to today, or making a second note.
  it("edits a page written by day, keeping its day", async () => {
    await call(a, "PUT", "/v1/notes/2026-12-18", { lines: [line("Camping with Noah")] });
    const [page] = (await call(a, "GET", "/v1/notes/list")).json<{ notes: Note[] }>().notes;
    const saved = await save(a, page?.id ?? "", page?.version ?? null, [line("Camping with Noah and Sam")]);
    expect(saved.json<Note>()).toMatchObject({ id: page?.id, day: "2026-12-18", lines: [{ writtenOn: "2026-12-21" }] });
    // And the app before the list still opens it by its day.
    expect((await call(a, "GET", "/v1/notes/2026-12-18")).json<Note>().lines[0]?.text).toBe("Camping with Noah and Sam");
    expect(await words(a)).toEqual(["Camping with Noah and Sam"]);
  });

  // Break: someone else's note changed, or its id answered with a server error; a line moved out of another note.
  it("answers 400 for an id or a line that's already used", async () => {
    const note = await write(a, "Noah is planning a surprise");
    const other = await signedUp("America/Los_Angeles");
    expect((await save(other, note.id, null, [line("Hello")])).statusCode).toBe(400);
    accounts.clock.now = la("2026-12-22T10:00:00");
    expect((await save(a, randomUUID(), null, [{ id: note.lines[0]?.id ?? "", text: "Moved" }])).statusCode).toBe(400);
    expect(await words(a)).toEqual(["Noah is planning a surprise"]);
  });

  // Words about self-harm show the crisis card once. Break: `crisis` never sent on the new route.
  it("says when a line needs the crisis card", async () => {
    expect((await write(a, "I want to kill myself")).crisis).toBe(true);
  });

  // A save got through and only its answer was lost, so the app sends the same words again to hear it. Break: the crisis
  // card never shown for them; or an old crisis line showing it again each time another line of its note is changed.
  it("says it again when the same words are sent again, and not for another line's change", async () => {
    const note = await write(a, "I want to kill myself");
    const again = await save(a, note.id, note.version, note.lines);
    expect(again.json<Note>().crisis).toBe(true);
    const more = await save(a, note.id, again.json<Note>().version, [...note.lines, line("Call Noah")]);
    expect(more.json<Note>()).toMatchObject({ crisis: false, lines: [{ text: "I want to kill myself" }, { text: "Call Noah" }] });
  });
});

describe("deleting a note", () => {
  // Spec item 9: a deleted note waits 30 days in Recently deleted. Break: still listed, saved into while hidden, or
  // back after its 30 days.
  it("moves it to Recently deleted, brings it back, and deletes it for good", async () => {
    const note = await write(a, "Noah is moving");
    const url = `/v1/notes/one/${note.id}`;
    expect((await call(a, "DELETE", url)).statusCode).toBe(204);
    expect([await words(a), (await call(a, "GET", url)).statusCode]).toEqual([[], 404]);
    expect((await save(a, note.id, note.version, [line("More")])).json()).toEqual({ error: "in_recently_deleted" });
    const bin = (await call(a, "GET", "/v1/recently-deleted")).json<{ notes: object[] }>().notes;
    expect(bin).toMatchObject([{ id: note.id, day: "2026-12-21", firstWords: "Noah is moving" }]);
    expect((await call(a, "POST", `${url}/restore`)).json<Note>()).toMatchObject({ id: note.id, lines: note.lines });
    expect(await words(a)).toEqual(["Noah is moving"]);
    // Delete now is only for one in Recently deleted.
    expect((await call(a, "DELETE", `/v1/recently-deleted/notes/one/${note.id}`)).statusCode).toBe(404);
    await call(a, "DELETE", url);
    accounts.clock.now = la("2027-01-21T10:00:00");
    expect((await call(a, "POST", `${url}/restore`)).statusCode).toBe(404);
    expect((await call(a, "DELETE", `/v1/recently-deleted/notes/one/${note.id}`)).statusCode).toBe(204);
    expect((await pool.query("select 1 from notes where id = $1", [note.id])).rowCount).toBe(0);
  });

  // Break: someone else's note deleted, brought back or wiped by its id.
  it("touches only your own", async () => {
    const note = await write(a, "Noah is planning a surprise");
    const other = await signedUp("America/Los_Angeles");
    const url = `/v1/notes/one/${note.id}`;
    expect((await call(other, "DELETE", url)).statusCode).toBe(404);
    await call(a, "DELETE", url);
    expect((await call(other, "POST", `${url}/restore`)).statusCode).toBe(404);
    expect((await call(other, "DELETE", `/v1/recently-deleted/notes/one/${note.id}`)).statusCode).toBe(404);
    expect((await call(a, "POST", `${url}/restore`)).statusCode).toBe(200);
  });
});
