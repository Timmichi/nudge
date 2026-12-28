import { randomUUID } from "node:crypto";
import pg from "pg";
import { afterAll, beforeAll, beforeEach, describe, expect, it } from "vitest";
import { testAccounts, type TestAccounts } from "../support/accounts.js";
import { promiseHelpers, type Signed } from "../support/promises.js";

// Reading the Notes tab's pages (specs/015-notes, tasks S2): GET /v1/notes and GET /v1/notes/:day on the real
// database. Lines are saved with "Anything to remember" (POST /v1/notes/today/lines); what only later steps write (a
// "Sam?", dates) is put in with SQL. The clock is faked.
const pool = new pg.Pool({ connectionString: process.env.DATABASE_URL, max: 2 });

let accounts: TestAccounts;
const { call, signedUp, friend } = promiseHelpers(() => accounts);

// Los Angeles (UTC-8). Monday 21 December 2026, 10 am there.
const la = (local: string) => new Date(new Date(`${local}Z`).getTime() + 8 * 3600_000);
let a: Signed;
let priya: string;
let noah: string;

const page = async (who: Signed, day: string) => (await call(who, "GET", `/v1/notes/${day}`)).json<Record<string, unknown>>();
const remember = async (who: Signed, friendIds: string[], text: string): Promise<string> => {
  const id = randomUUID();
  await call(who, "POST", "/v1/notes/today/lines", { actionId: id, friendIds, text });
  return id;
};
// Several lines in one note.
const rememberAll = async (who: Signed, lines: { friendIds: string[]; text: string }[]): Promise<string[]> => {
  const sent = lines.map((l) => ({ ...l, actionId: randomUUID() }));
  await call(who, "POST", "/v1/notes/today/lines/batch", { lines: sent });
  return sent.map((l) => l.actionId);
};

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

describe("GET /v1/notes/:day", () => {
  // Plan: "A day with no note answers an empty page (it's made on the first save)". Break: a 404.
  it("answers an empty page for a day with no note", async () => {
    expect(await page(a, "2026-12-21")).toEqual({ day: "2026-12-21", version: null, wontUse: false, lines: [] });
  });

  // Plan: each line with its tags, "Sam?", Me and dates; a date's "?" only on a guess (Tim, 2026-12-21). Break: a
  // line out of order, a removed tag sent, "Sam?" split into two, or a guessed date shown as sure.
  it("answers the page's lines in order, with tags, Sam?, Me and dates", async () => {
    const [job, tent] = await rememberAll(a, [
      { friendIds: [priya], text: "Priya got the Figma job, starts Jan 4" },
      { friendIds: [noah], text: "Sam said he'd bring the tent next week" },
    ]);
    const [samKim, samOrtiz] = [await friend(a, "Sam"), await friend(a, "Sam")];
    await pool.query("update note_tags set state = 'removed' where line_id = $1", [tent]);
    // A millisecond apart, as the save path puts them, so they read back in this order.
    for (const [i, sam] of [samKim, samOrtiz].entries()) {
      await pool.query(
        `insert into note_tags (note_id, user_id, line_id, friend_id, state, said, person, created_at)
         select note_id, user_id, id, $2, 'unsure', 'Sam', 'Sam', now() + $3 * interval '1 millisecond' from note_lines where id = $1`,
        [tent, sam, i],
      );
    }
    await pool.query("update note_lines set about_me = 'auto' where id = $1", [tent]);
    // "Jan 4" and "next week" are dated by code as the lines are saved (S4).
    const read = await page(a, "2026-12-21");
    expect(read).toMatchObject({
      day: "2026-12-21",
      lines: [
        {
          id: job,
          text: "Priya got the Figma job, starts Jan 4",
          writtenOn: "2026-12-21",
          tags: [{ friendId: priya, state: "you" }],
          unsure: [],
          me: null,
          dates: [{ place: 1, on: "2027-01-04", until: null, span: "day", sure: true }],
        },
        {
          id: tent,
          tags: [],
          unsure: [{ said: "Sam", friendIds: [samKim, samOrtiz] }],
          me: "auto",
          dates: [{ place: 1, on: "2026-12-28", until: "2027-01-03", span: "week", sure: false }],
        },
      ],
    });
    expect(typeof read.version).toBe("string");
  });

  // From /code-review: a friend in Recently deleted isn't shown, on the page or in the list. Break: their tag or face
  // still sent.
  it("leaves out a friend in Recently deleted", async () => {
    await remember(a, [priya, noah], "Dinner with Priya and Noah");
    await pool.query("update friends set deleted_at = now() where id = $1", [noah]);
    expect((await page(a, "2026-12-21")).lines).toMatchObject([{ tags: [{ friendId: priya, state: "you" }] }]);
    expect((await call(a, "GET", "/v1/notes?before=2026-12-22")).json()).toMatchObject({ days: [{ faces: [priya] }] });
  });

  // Tim, 2026-12-26: a "Who?" with no likely friend goes out with no friends to pick from, and one answered Not a friend
  // doesn't go out. A guess in Recently deleted isn't a "Who?" without one. Break: the "Who?" left out, answered with a
  // null friend, still sent once answered, or the deleted friend's shown empty.
  it("answers a Who? with no likely friend, until it's answered", async () => {
    const [job, tent] = await rememberAll(a, [
      { friendIds: [priya], text: "Priya got the job. He then went to the store" },
      { friendIds: [], text: "She's bringing the tent" },
    ]);
    const who = (line: string | undefined, said: string, friendId: string | null) =>
      pool.query(
        `insert into note_tags (note_id, user_id, line_id, friend_id, state, said, person)
         select note_id, user_id, id, $2, 'unsure', $3, 'p1' from note_lines where id = $1`,
        [line, friendId, said],
      );
    await who(job, "He", null);
    await who(tent, "She", noah);
    await pool.query("update friends set deleted_at = now() where id = $1", [noah]);
    const lines = async () => (await page(a, "2026-12-21")).lines;
    expect(await lines()).toMatchObject([{ tags: [{ friendId: priya, state: "you" }], unsure: [{ said: "He", friendIds: [] }] }, { unsure: [] }]);
    await pool.query("update note_tags set state = 'removed', said = null, person = null where line_id = $1 and friend_id is null", [job]);
    expect(await lines()).toMatchObject([{ tags: [{ friendId: priya, state: "you" }], unsure: [] }, { unsure: [] }]);
  });

  // Two accounts never see each other's notes. Break: B reading A's lines for the same day.
  it("never shows another account's lines", async () => {
    await remember(a, [priya], "Priya got the Figma job");
    const b = await signedUp("America/Los_Angeles");
    expect((await page(b, "2026-12-21")).lines).toEqual([]);
  });
});

describe("GET /v1/notes", () => {
  // Plan: each day's first words and tagged faces, newest first, 30 a page, before a day. Break: an older page
  // first, first words from the wrong line, or `before` ignored.
  it("lists your pages newest first, with first words and the friends tagged", async () => {
    for (const day of ["2026-12-19", "2026-12-20"]) {
      accounts.clock.now = la(`${day}T10:00:00`);
      await rememberAll(a, [
        { friendIds: [noah], text: `Noah on ${day}` },
        { friendIds: [priya, noah], text: "Priya too" },
      ]);
    }
    expect((await call(a, "GET", "/v1/notes")).json()).toEqual({
      days: [
        { day: "2026-12-20", firstWords: "Noah on 2026-12-20", faces: [noah, priya] },
        { day: "2026-12-19", firstWords: "Noah on 2026-12-19", faces: [noah, priya] },
      ],
      more: false,
    });
    const before = (await call(a, "GET", "/v1/notes?before=2026-12-20")).json<{ days: { day: string }[] }>();
    expect(before.days.map((d) => d.day)).toEqual(["2026-12-19"]);
  });
});
