import { randomUUID } from "node:crypto";
import pg from "pg";
import { afterAll, beforeAll, beforeEach, describe, expect, it } from "vitest";
import { testAccounts, type TestAccounts } from "../support/accounts.js";
import { promiseHelpers, type Signed } from "../support/promises.js";

// What Nudge knows on a friend's page (specs/015-notes, "What Nudge knows"; tasks S6): GET /v1/friends/:id/notes
// lists their lasting facts, each with its source line and day, and the patterns code counts from the last 90 days;
// DELETE /v1/friends/:id/patterns/:key removes one for good. The real database; the clock is faked.
const pool = new pg.Pool({ connectionString: process.env.DATABASE_URL, max: 2 });
let accounts: TestAccounts;
const { call, signedUp, friend } = promiseHelpers(() => accounts);

// Los Angeles (UTC-8). Monday 21 December 2026, 10 am there.
const la = (local: string) => new Date(new Date(`${local}Z`).getTime() + 8 * 3600_000);
const TODAY = "2026-12-21";
let a: Signed;
let priya: string;
let noah: string;

interface Knows {
  facts: { lineId: string; day: string; text: string }[];
  patterns: { key: string; text: string }[];
}
const line = (text: string) => ({ id: randomUUID(), text });
const save = (who: Signed, day: string, lines: { id: string; text: string }[]) =>
  call(who, "PUT", `/v1/notes/${day}`, { title: null, version: null, lines });
const knows = async (who: Signed, friendId: string, query = "") =>
  (await call(who, "GET", `/v1/friends/${friendId}/notes${query}`)).json<{ knows: Knows }>().knows;
// A lasting fact as the reading call (S5) leaves it: Nudge's, in its own short words.
const nudgeKnows = (lineId: string, words: string) =>
  pool.query("update note_lines set known = 'nudge', known_text = $2 where id = $1", [lineId, words]);
// "We caught up" with the friend on `day`, as a text, call or other kind: a done bubble in the history.
const caughtUp = async (who: Signed, friendId: string, day: string, countsAs: string) => {
  accounts.clock.now = la(`${day}T10:00:00`);
  const made = await call(who, "POST", `/v1/friends/${friendId}/caught-up`, { id: randomUUID(), countsAs });
  expect(made.statusCode).toBe(201);
  accounts.clock.now = la(`${TODAY}T10:00:00`);
};

beforeAll(async () => {
  accounts = await testAccounts(pool);
});
beforeEach(async () => {
  accounts.clock.now = la(`${TODAY}T10:00:00`);
  a = await signedUp("America/Los_Angeles");
  priya = await friend(a, "Priya");
  noah = await friend(a, "Noah");
});
afterAll(async () => {
  await accounts.app.close();
  await pool.end();
});

describe("What Nudge knows about a friend", () => {
  // Spec: "her lasting facts (each a short fact linked to the line of yours it came from, with that line's day)"; one
  // you add by hand keeps your line's words; removing a fact leaves the line. Break: a fact without its source line
  // or day, another friend's fact listed, or a removed one still shown.
  it("lists each lasting fact with its source line and day, newest first", async () => {
    const veg = line("She's been vegetarian since last year, Priya says");
    const nuts = line("Priya is allergic to nuts");
    const noahJob = line("Noah works at the bakery");
    await save(a, "2026-12-01", [veg]);
    await save(a, "2026-12-20", [nuts, noahJob]);
    await nudgeKnows(veg.id, "Priya is vegetarian");
    await nudgeKnows(noahJob.id, "Noah works at the bakery");
    await call(a, "PATCH", `/v1/notes/lines/${nuts.id}`, { known: "you" });

    expect((await knows(a, priya)).facts).toEqual([
      { lineId: nuts.id, day: "2026-12-20", text: "Priya is allergic to nuts", by: "you" },
      { lineId: veg.id, day: "2026-12-01", text: "Priya is vegetarian", by: "nudge" },
    ]);
    await call(a, "PATCH", `/v1/notes/lines/${veg.id}`, { known: "removed" });
    expect((await knows(a, priya)).facts.map((f) => f.lineId)).toEqual([nuts.id]);
    // The line stays on its page and the friend's page.
    const lines = (await call(a, "GET", `/v1/friends/${priya}/notes`)).json<{ lines: { id: string }[] }>().lines;
    expect(lines.map((l) => l.id)).toEqual([nuts.id, veg.id]);
    // Later pages of their lines don't repeat it.
    expect(await knows(a, priya, "?before=2026-12-20")).toEqual({ facts: [], patterns: [], replaced: [] });
  });

  // Break: a fact on a page in Recently deleted still listed.
  it("leaves out facts on a page in Recently deleted", async () => {
    const nuts = line("Priya is allergic to nuts");
    await save(a, "2026-12-20", [nuts]);
    await call(a, "PATCH", `/v1/notes/lines/${nuts.id}`, { known: "you" });
    expect((await call(a, "DELETE", "/v1/notes/2026-12-20")).statusCode).toBe(204);
    expect((await knows(a, priya)).facts).toEqual([]);
  });

  // Spec: "You mostly text Priya", counted by code from bubbles in the last 90 days. Break: catch-ups older than 90
  // days counted (4 calls in September would make it "You mostly call Priya"), or another friend's history counted.
  it("says You mostly text Priya from the last 90 days of catch-ups", async () => {
    for (const day of ["2026-09-01", "2026-09-02", "2026-09-03", "2026-09-04"]) await caughtUp(a, priya, day, "call");
    // Sat, Tue, Wed and Mon: no one weekday is most of them.
    for (const day of ["2026-12-19", "2026-12-15", "2026-12-09", "2026-11-30"]) await caughtUp(a, priya, day, "text");
    await caughtUp(a, priya, "2026-11-20", "call");
    for (const day of ["2026-12-18", "2026-12-17", "2026-12-16", "2026-12-14"]) await caughtUp(a, noah, day, "meet_up");

    expect((await knows(a, priya)).patterns).toEqual([{ key: "mostly:text", text: "You mostly text Priya" }]);
  });

  // Spec: "Every item can be removed with one tap, and from then on the AI never gets it". Break: the pattern back on
  // the next read, another friend's pattern hidden too, or any words taken as a key.
  it("removes a pattern for good, for that friend only", async () => {
    for (const day of ["2026-12-19", "2026-12-15", "2026-12-09", "2026-11-30"]) {
      await caughtUp(a, priya, day, "text");
      await caughtUp(a, noah, day, "text");
    }
    expect((await call(a, "DELETE", `/v1/friends/${priya}/patterns/mostly:text`)).statusCode).toBe(204);
    expect((await call(a, "DELETE", `/v1/friends/${priya}/patterns/mostly:text`)).statusCode).toBe(204);
    expect((await knows(a, priya)).patterns).toEqual([]);
    expect((await knows(a, noah)).patterns).toEqual([{ key: "mostly:text", text: "You mostly text Noah" }]);

    expect((await call(a, "DELETE", `/v1/friends/${priya}/patterns/mostly:anything`)).statusCode).toBe(400);
    const b = await signedUp("America/Los_Angeles");
    expect((await call(b, "DELETE", `/v1/friends/${noah}/patterns/mostly:text`)).statusCode).toBe(404);
    expect((await knows(a, noah)).patterns).toHaveLength(1);
  });
});

describe("What Nudge knows, all of it", () => {
  const all = async (who: Signed) =>
    (await call(who, "GET", "/v1/knows")).json<{
      you: { lineId: string; text: string; from: string; day: string }[];
      friends: { friendId: string; count: number; newest: string }[];
    }>();
  const aboutMe = (lineId: string) => pool.query("update note_lines set about_me = 'auto' where id = $1", [lineId]);

  // Spec 010, "The menu": About you, and one row per friend, "Noah · 6 things". Break: a removed fact or one from a
  // deleted page still listed, a line about you and Noah listed twice, a friend with nothing or in Recently deleted
  // listed, or a count that differs from the friend's own page.
  it("lists your own facts, and how much it knows about each friend", async () => {
    expect(await all(a)).toEqual({ you: [], friends: [] });
    const veg = line("I've been vegetarian since college");
    const tuesdays = line("I'm free most Tuesday evenings");
    const both = line("Noah and I are allergic to cats");
    const nuts = line("Priya is allergic to nuts");
    await save(a, "2026-12-03", [veg, nuts]);
    await save(a, "2026-12-10", [tuesdays, both]);
    for (const l of [veg, tuesdays, both]) await aboutMe(l.id);
    await nudgeKnows(veg.id, "Vegetarian");
    for (const l of [tuesdays, both, nuts]) await call(a, "PATCH", `/v1/notes/lines/${l.id}`, { known: "you" });
    for (const day of ["2026-12-19", "2026-12-15", "2026-12-09", "2026-11-30"]) await caughtUp(a, priya, day, "text");

    expect(await all(a)).toEqual({
      you: [
        { lineId: tuesdays.id, text: "I'm free most Tuesday evenings", from: "notes", day: "2026-12-10", by: "you" },
        { lineId: veg.id, text: "Vegetarian", from: "notes", day: "2026-12-03", by: "nudge" },
      ],
      friends: [
        { friendId: priya, count: 2, newest: "Priya is allergic to nuts" },
        { friendId: noah, count: 1, newest: "Noah and I are allergic to cats" },
      ],
    });
    const page = await knows(a, priya);
    expect(page.facts.length + page.patterns.length).toBe(2);

    await call(a, "PATCH", `/v1/notes/lines/${veg.id}`, { known: "removed" });
    expect((await all(a)).you.map((f) => f.lineId)).toEqual([tuesdays.id]);
    expect((await call(a, "DELETE", "/v1/notes/2026-12-10")).statusCode).toBe(204);
    await call(a, "DELETE", `/v1/friends/${priya}/patterns/mostly:text`);
    expect(await all(a)).toEqual({ you: [], friends: [{ friendId: priya, count: 1, newest: "Priya is allergic to nuts" }] });

    expect((await call(a, "DELETE", `/v1/friends/${priya}`)).statusCode).toBeLessThan(300);
    expect(await all(a)).toEqual({ you: [], friends: [] });

  });

  // Who can see whose data. Break: the query missing whose lines, tags or friends they are, either way round.
  it("never lists another account's facts", async () => {
    const mine = [line("I've been vegetarian since college"), line("Priya is allergic to nuts")];
    await save(a, "2026-12-03", mine);
    await aboutMe(mine[0]?.id ?? "");
    for (const l of mine) await call(a, "PATCH", `/v1/notes/lines/${l.id}`, { known: "you" });
    const before = await all(a);
    expect([before.you.length, before.friends.length]).toEqual([1, 1]);

    const b = await signedUp("America/Los_Angeles");
    expect(await all(b)).toEqual({ you: [], friends: [] });
    const hers = await friend(b, "Priya");
    const theirs = line("Priya hates olives");
    await save(b, "2026-12-04", [theirs]);
    await call(b, "PATCH", `/v1/notes/lines/${theirs.id}`, { known: "you" });
    expect(await all(b)).toEqual({ you: [], friends: [{ friendId: hers, count: 1, newest: "Priya hates olives" }] });
    expect(await all(a)).toEqual(before);
  });

  // Spec 010, "The menu": × removes it for good. Break: a removed fact back once its page is saved again, about you or
  // about a friend.
  it("keeps a removed fact out, even after its page is saved again", async () => {
    const lines = [line("I've been vegetarian since college"), line("Priya is allergic to nuts")];
    await save(a, "2026-12-03", lines);
    await aboutMe(lines[0]?.id ?? "");
    for (const l of lines) await nudgeKnows(l.id, l.text);
    const known = await all(a);
    expect([known.you.length, known.friends.length]).toEqual([1, 1]);
    for (const l of lines) await call(a, "PATCH", `/v1/notes/lines/${l.id}`, { known: "removed" });
    expect(await all(a)).toEqual({ you: [], friends: [] });

    const { version } = (await call(a, "GET", "/v1/notes/2026-12-03")).json<{ version: number }>();
    const again = await call(a, "PUT", "/v1/notes/2026-12-03", { title: null, version, lines: [...lines, line("Bought a kite")] });
    expect(again.statusCode).toBe(200);
    expect(await all(a)).toEqual({ you: [], friends: [] });
  });
});
