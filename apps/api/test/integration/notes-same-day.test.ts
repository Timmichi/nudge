import { randomUUID } from "node:crypto";
import pg from "pg";
import { afterAll, beforeAll, beforeEach, describe, expect, it } from "vitest";
import { testAccounts, type TestAccounts } from "../support/accounts.js";
import { promiseHelpers, type Signed } from "../support/promises.js";

// Several notes on one day (specs/015-notes, "One running list"; migration 0039), on the real database with a faked
// clock: the running list, and the routes by day that the app before it still uses.
const pool = new pg.Pool({ connectionString: process.env.DATABASE_URL, max: 2 });
let accounts: TestAccounts;
const { call, signedUp, friend } = promiseHelpers(() => accounts);

// Los Angeles (UTC-8). Monday 21 December 2026, 10 am there.
const la = (local: string) => new Date(new Date(`${local}Z`).getTime() + 8 * 3600_000);
const day = "/v1/notes/2026-12-21";
let a: Signed;

interface Note {
  id: string;
  day: string;
  version: string | null;
  lines: { id: string; text: string }[];
}
const line = (text: string) => ({ id: randomUUID(), text });
const write = async (text: string) => {
  const id = randomUUID();
  expect((await call(a, "PUT", `/v1/notes/one/${id}`, { version: null, lines: [line(text)] })).statusCode).toBe(200);
  return id;
};
const list = async (query = "") => (await call(a, "GET", `/v1/notes/list${query}`)).json<{ notes: Note[]; more: boolean }>();
const words = async () => (await list()).notes.map((n) => n.lines[0]?.text);
const page = async () => (await call(a, "GET", day)).json<Note>();

beforeAll(async () => {
  accounts = await testAccounts(pool);
});
beforeEach(async () => {
  accounts.clock.now = la("2026-12-21T10:00:00");
  a = await signedUp("America/Los_Angeles");
});
afterAll(async () => {
  await accounts.app.close();
  await pool.end();
});

describe("the running list", () => {
  // Spec: "Write as many a day as you like", newest first. Break: the day's second note refused or joined to its first,
  // or a page of 30 that ends inside a day dropping the rest of that day.
  it("keeps every note of a day, newest first, across pages", async () => {
    for (let n = 1; n <= 31; n++) await write(`Note ${String(n)}`);
    const first = await list();
    expect([first.notes.length, first.more, first.notes[0]?.lines[0]?.text]).toEqual([30, true, "Note 31"]);
    const rest = await list(`?before=${first.notes[29]?.id ?? ""}`);
    expect([rest.notes.map((n) => n.lines[0]?.text), rest.more]).toEqual([["Note 1"], false]);
  });

  // "Deleted one by one." Break: deleting one note taking the day's others with it, or Undo bringing back another.
  it("deletes and brings back one note of a day", async () => {
    await write("Priya loves ramen");
    const noah = await write("Noah is moving");
    await write("Sam has a cold");
    await call(a, "DELETE", `/v1/notes/one/${noah}`);
    expect(await words()).toEqual(["Sam has a cold", "Priya loves ramen"]);
    await call(a, "POST", `/v1/notes/one/${noah}/restore`);
    expect(await words()).toEqual(["Sam has a cold", "Noah is moving", "Priya loves ramen"]);
  });

  // "Anything to remember about Noah?" and the chat's note card are notes too. Break: their words slipped into the
  // bottom of an older note, or a resend making the note twice.
  it("saves what the chat remembers as a note of its own, on top", async () => {
    const noah = await friend(a, "Noah");
    await write("Priya loves ramen");
    const one = { actionId: randomUUID(), friendIds: [noah], text: "Loves climbing" };
    const batch = { lines: ["Lemon pasta", "Olive oil"].map((text) => ({ actionId: randomUUID(), friendIds: [], text })) };
    for (let sent = 0; sent < 2; sent++) {
      expect((await call(a, "POST", "/v1/notes/today/lines", one)).statusCode).toBeLessThan(300);
      expect((await call(a, "POST", "/v1/notes/today/lines/batch", batch)).statusCode).toBeLessThan(300);
    }
    expect((await list()).notes.map((n) => n.lines.map((l) => l.text))).toEqual([["Lemon pasta", "Olive oil"], ["Loves climbing"], ["Priya loves ramen"]]);
  });
});

describe("the app that opens notes by day", () => {
  // It knows one note a day: the first. Break: a save landing in another note than the one it read, so words vanish or
  // are written over; or the day listed twice.
  it("reads and saves the day's first note, and leaves the others alone", async () => {
    await write("Priya loves ramen");
    await write("Noah is moving");
    const opened = await page();
    expect(opened.lines.map((l) => l.text)).toEqual(["Priya loves ramen"]);
    const saved = await call(a, "PUT", day, { version: opened.version, lines: [...opened.lines, line("And pho")] });
    expect(saved.json<Note>().lines.map((l) => l.text)).toEqual(["Priya loves ramen", "And pho"]);
    expect(await words()).toEqual(["Noah is moving", "Priya loves ramen"]);
    const days = (await call(a, "GET", "/v1/notes?before=2026-12-22")).json<{ days: { day: string; firstWords: string }[] }>().days;
    expect(days.map((d) => [d.day, d.firstWords])).toEqual([["2026-12-21", "Priya loves ramen"]]);
  });

  // Undo right after deleting. Break: Undo doing nothing because the day still has a note, or bringing back an older one.
  it("brings back the note it deleted last", async () => {
    await write("Priya loves ramen");
    await write("Noah is moving");
    await call(a, "DELETE", day);
    expect((await page()).lines[0]?.text).toBe("Noah is moving");
    expect((await call(a, "POST", `${day}/restore`)).json<Note>().lines[0]?.text).toBe("Priya loves ramen");
    expect(await words()).toEqual(["Noah is moving", "Priya loves ramen"]);
  });

});
