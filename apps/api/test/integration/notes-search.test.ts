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
  lines: { id: string; day: string; text: string; tags: { friendId: string; state: string }[] }[];
  more: boolean;
}

const save = (who: Signed, day: string, texts: string[]) =>
  call(who, "PUT", `/v1/notes/${day}`, { title: null, version: null, lines: texts.map((text) => ({ id: randomUUID(), text })) });
const search = async (who: Signed, query: string) => (await call(who, "GET", `/v1/notes/search?${query}`)).json<Found>();
const friendLines = async (who: Signed, id: string, before = "") =>
  (await call(who, "GET", `/v1/friends/${id}/notes${before === "" ? "" : `?before=${before}`}`)).json<Found>();
const said = (found: Found) => found.lines.map((l) => [l.day, l.text]);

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
    expect(said(await search(a, "q=100%25"))).toEqual([]);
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
