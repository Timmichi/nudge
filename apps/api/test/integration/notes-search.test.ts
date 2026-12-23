import { randomUUID } from "node:crypto";
import pg from "pg";
import { afterAll, beforeAll, beforeEach, describe, expect, it } from "vitest";
import { testAccounts, type TestAccounts } from "../support/accounts.js";
import { promiseHelpers, type Signed } from "../support/promises.js";

// Finding lines (specs/015-notes, tasks S3; spec items 4 and 5): GET /v1/notes/search and GET /v1/friends/:id/notes on
// the real database. The clock is faked.
const pool = new pg.Pool({ connectionString: process.env.DATABASE_URL, max: 2 });

let accounts: TestAccounts;
const { call, signedUp, friend } = promiseHelpers(() => accounts);

// Los Angeles (UTC-8). Monday 21 December 2026, 10 am there.
const la = (local: string) => new Date(new Date(`${local}Z`).getTime() + 8 * 3600_000);
let a: Signed;
let priya: string;
let noah: string;

interface Found {
  lines: { id: string; noteId?: string; day: string; text: string; aboutAll?: boolean; tags: { friendId: string; state: string }[] }[];
  more: boolean;
}

const save = (who: Signed, day: string, texts: string[]) =>
  call(who, "PUT", `/v1/notes/${day}`, { title: null, version: null, lines: texts.map((text) => ({ id: randomUUID(), text })) });
const search = async (who: Signed, query: string) => (await call(who, "GET", `/v1/notes/search?${query}`)).json<Found>();
const friendLines = async (who: Signed, id: string, before = "") =>
  (await call(who, "GET", `/v1/friends/${id}/notes${before === "" ? "" : `?before=${before}`}`)).json<Found>();
const said = (found: Found) => found.lines.map((l) => [l.day, l.text]);
const grouped = (found: Found) => found.lines.map((l) => [l.text, l.aboutAll]);

beforeAll(async () => {
  accounts = await testAccounts(pool);
});

beforeEach(async () => {
  accounts.clock.now = la("2026-12-21T10:00:00");
  a = await signedUp("America/Los_Angeles");
  priya = await friend(a, "Priya");
  noah = await friend(a, "Noah");
});

afterAll(async () => {
  await accounts.app.close();
  await pool.end();
});

describe("GET /v1/notes/search", () => {
  // Spec item 5: "Search all notes ...: every line, tagged or not"; plan: "Lines matching the words, newest first".
  // Break: an untagged line missed, a line with only some of the words found, case mattering, or oldest first.
  it("finds lines with every word, any case, tagged or not, newest first", async () => {
    await save(a, "2026-12-19", ["Lemon pasta recipe from Priya", "Bought lemons"]);
    await save(a, "2026-12-21", ["Need to try that LEMON pasta", "Pasta night with Noah"]);
    expect(said(await search(a, "q=lemon%20pasta"))).toEqual([
      ["2026-12-21", "Need to try that LEMON pasta"],
      ["2026-12-19", "Lemon pasta recipe from Priya"],
    ]);
    expect(said(await search(a, `q=pasta&friendId=${noah}`))).toEqual([["2026-12-21", "Pasta night with Noah"]]);
  });

  // A % or _ you type is only that character. Break: either one matching anything, as in SQL.
  it("looks for a % or an _ as you typed it", async () => {
    await save(a, "2026-12-21", ["Paid 100 for the tickets", "Noah is 100% in", "Wifi is home_net", "The homemade net"]);
    expect(said(await search(a, "q=100%25"))).toEqual([["2026-12-21", "Noah is 100% in"]]);
    expect(said(await search(a, "q=home_net"))).toEqual([["2026-12-21", "Wifi is home_net"]]);
    expect(said(await search(a, "q=e_n"))).toEqual([["2026-12-21", "Wifi is home_net"]]);
  });

  // Spec item 9 and tasks S3: "a deleted note's lines leave search and the friend's page and come back on restore";
  // another account's lines are never found. Break: a deleted page's line found, or B finding A's line.
  it("leaves out pages in Recently deleted and other accounts' lines", async () => {
    await save(a, "2026-12-21", ["Priya got the Figma job"]);
    const b = await signedUp("America/Los_Angeles");
    expect((await search(b, "q=figma")).lines).toEqual([]);
    await call(a, "DELETE", "/v1/notes/2026-12-21");
    expect((await search(a, "q=figma")).lines).toEqual([]);
    expect((await friendLines(a, priya)).lines).toEqual([]);
    await call(a, "POST", "/v1/notes/2026-12-21/restore");
    expect(said(await search(a, "q=figma"))).toEqual([["2026-12-21", "Priya got the Figma job"]]);
    expect(said(await friendLines(a, priya))).toEqual([["2026-12-21", "Priya got the Figma job"]]);
  });
});

describe("GET /v1/notes/search with friends picked", () => {
  // "Searching notes": "lines tagged to all of them come first, newest day first, then lines tagged to only some of
  // them", and each line says which with `aboutAll`. Break: a newer note about one friend above an older one about
  // both, a line about neither found, or a friend named twice counted as two.
  it("puts notes about all of them before notes about one of them", async () => {
    await save(a, "2026-12-19", ["Priya and Noah both love ramen", "Ramen for one"]);
    await save(a, "2026-12-21", ["Ramen with Noah", "Priya hates soup"]);
    const both = `friendId=${priya}&friendId=${noah}`;
    expect(grouped(await search(a, both))).toEqual([
      ["Priya and Noah both love ramen", true],
      ["Ramen with Noah", false],
      ["Priya hates soup", false],
    ]);
    expect(grouped(await search(a, `q=ramen&${both}`))).toEqual([["Priya and Noah both love ramen", true], ["Ramen with Noah", false]]);
    expect(grouped(await search(a, `friendId=${noah}&friendId=${noah.toUpperCase()}`))).toEqual([
      ["Ramen with Noah", true],
      ["Priya and Noah both love ramen", true],
    ]);
  });

  // "the first group ends before the second starts, however many pages each takes". Break: a page 2 that skips the
  // rest of the first group, repeats it, or drops the second group's newer days.
  it("finishes the notes about all of them before the others, page by page", async () => {
    const lines = (text: string) => Array.from({ length: 30 }, (_, i) => `${text} ${String(i)}`);
    await save(a, "2026-12-21", lines("Noah"));
    await save(a, "2026-12-20", lines("Noah and Priya"));
    await save(a, "2026-12-19", [...lines("Priya and Noah"), "Priya alone"]);
    await save(a, "2026-12-18", ["Noah and Priya, the oldest"]);
    const seen: Found[] = [];
    let from = "";
    do {
      const page = await search(a, `friendId=${priya}&friendId=${noah}${from}`);
      seen.push(page);
      const last = page.lines.at(-1);
      from = `&before=${last?.day ?? ""}&aboutAll=${String(last?.aboutAll)}`;
    } while (seen.at(-1)?.more === true && seen.length < 5);
    expect(seen.map((page) => page.lines.length)).toEqual([60, 32]);
    const all = seen.flatMap((page) => page.lines);
    expect(new Set(all.map((l) => l.id)).size).toBe(92);
    expect([...new Set(all.map((l) => `${l.day} ${String(l.aboutAll)}`))]).toEqual([
      "2026-12-20 true",
      "2026-12-19 true",
      "2026-12-18 true",
      "2026-12-21 false",
      "2026-12-19 false",
    ]);
  });

  // "An app that sends only `before` and one `friendId` gets what it always did"; words or a friend are needed.
  // Break: today's app gets an error or a mixed-up page, or no words and no friend lists every note.
  it("keeps today's search working and needs words or a friend", async () => {
    await save(a, "2026-12-19", ["Pasta with Noah"]);
    await save(a, "2026-12-21", ["More pasta with Noah"]);
    expect(said(await search(a, `q=pasta&friendId=${noah}&before=2026-12-21`))).toEqual([["2026-12-19", "Pasta with Noah"]]);
    for (const query of ["", "q=%20", "before=2026-12-21", "friendId=noah", "q=pasta&aboutAll=maybe"]) {
      const answer = await call(a, "GET", `/v1/notes/search?${query}`);
      expect([query, answer.statusCode, answer.json()]).toEqual([query, 400, { error: "bad_request" }]);
    }
  });

  // Each line names the note it's on, since a day can hold several. Break: a tap opening the day's other note.
  it("says which note each line is on", async () => {
    const [first, second] = [randomUUID(), randomUUID()];
    for (const [id, text] of [[first, "Noah is moving"], [second, "Noah likes tea"]] as const) {
      await call(a, "PUT", `/v1/notes/one/${id}`, { version: null, lines: [{ id: randomUUID(), text }] });
    }
    const found = await search(a, `friendId=${noah}`);
    expect(Object.fromEntries(found.lines.map((l) => [l.text, l.noteId]))).toEqual({ "Noah is moving": first, "Noah likes tea": second });
  });

  // A phone with an old friend list can still ask for a friend who was deleted since. Break: their lines found, or the
  // friend no longer counted, so the groups change between two pages and the lines after the first page are skipped.
  it("leaves out a friend in Recently deleted", async () => {
    await save(a, "2026-12-21", ["Ramen with Noah", "Priya hates soup", "Noah and Priya play chess", "Lemon pasta"]);
    await call(a, "DELETE", `/v1/friends/${noah}`);
    expect((await search(a, `friendId=${noah}`)).lines).toEqual([]);
    expect(grouped(await search(a, `friendId=${noah}&friendId=${priya}`))).toEqual([["Priya hates soup", false], ["Noah and Priya play chess", false]]);
  });

  // Another account's friend finds nothing. Break: B reading A's notes by sending A's friend.
  it("finds nothing for someone else's friend", async () => {
    await save(a, "2026-12-21", ["Dinner with Noah"]);
    const b = await signedUp("America/Los_Angeles");
    expect((await search(b, `friendId=${noah}`)).lines).toEqual([]);
  });
});

describe("GET /v1/friends/:id/notes", () => {
  // Spec item 4: "every line tagged to them, newest first, grouped by day"; a removed tag isn't theirs. Break: an
  // untagged or removed-tag line listed, or the days out of order.
  it("lists the lines tagged to a friend, newest day first, in page order", async () => {
    await save(a, "2026-12-19", ["Noah is moving Saturday", "Lemon pasta"]);
    const today = (await save(a, "2026-12-21", ["Dinner with Noah", "Noah says hi", "Priya got the job"])).json<{ lines: { id: string }[] }>();
    await call(a, "PATCH", `/v1/notes/lines/${today.lines[1]?.id ?? ""}`, { tags: { remove: [noah] } });
    expect(await friendLines(a, noah)).toMatchObject({
      lines: [
        { day: "2026-12-21", text: "Dinner with Noah", tags: [{ friendId: noah, state: "auto" }] },
        { day: "2026-12-19", text: "Noah is moving Saturday" },
      ],
      more: false,
    });
  });

  // Plan: "50 a page" by `before`. Whole days, so a day is never cut in two. Break: a page past 50 cutting a day, more
  // false with older lines left, or `before` not paging back.
  it("pages back 50 lines at a time in whole days", async () => {
    await save(a, "2026-12-21", Array.from({ length: 30 }, (_, i) => `Noah ${String(i)}`));
    await save(a, "2026-12-20", Array.from({ length: 30 }, (_, i) => `Noah ${String(i)}`));
    await save(a, "2026-12-19", ["Noah oldest"]);
    const first = await friendLines(a, noah);
    expect([first.lines.length, first.more, first.lines.at(-1)?.day]).toEqual([60, true, "2026-12-20"]);
    expect(said(await friendLines(a, noah, "2026-12-20"))).toEqual([["2026-12-19", "Noah oldest"]]);
  });

  // A friend who isn't yours, or is in Recently deleted, has no lines to show. Break: B reading A's friend's lines.
  it("answers 404 for a friend who isn't yours or is deleted", async () => {
    await save(a, "2026-12-21", ["Dinner with Noah"]);
    const b = await signedUp("America/Los_Angeles");
    expect((await call(b, "GET", `/v1/friends/${noah}/notes`)).statusCode).toBe(404);
    await call(a, "DELETE", `/v1/friends/${noah}`);
    expect((await call(a, "GET", `/v1/friends/${noah}/notes`)).statusCode).toBe(404);
  });
});
