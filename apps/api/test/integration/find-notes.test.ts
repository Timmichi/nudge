import { randomUUID } from "node:crypto";
import pg from "pg";
import { afterAll, beforeAll, beforeEach, describe, expect, it } from "vitest";
import { mask } from "../../src/modules/ai/contact-details.js";
import { checkLookup } from "../../src/modules/ai/lookups.js";
import { runLookup } from "../../src/modules/ai/run-lookup.js";
import type { SentSoFar } from "../../src/modules/ai/sent-so-far.js";
import { countLines, searchLines } from "../../src/modules/notes/for-ai.js";
import { testAccounts, type TestAccounts } from "../support/accounts.js";
import { promiseHelpers, type Signed } from "../support/promises.js";

// The chat's find_notes look-up (specs/010-nudge-agent/tools.md; tasks L3): what comes back for a search of your notes,
// and what never does. The real database, filled through the app's own routes.
const pool = new pg.Pool({ connectionString: process.env.DATABASE_URL, max: 2 });
let accounts: TestAccounts;
const { call, signedUp, friend } = promiseHelpers(() => accounts);

// Los Angeles (UTC-8). Tuesday 22 December 2026, 10 am there.
const TODAY = "2026-12-22";
const NOW = new Date("2026-12-22T18:00:00Z");
let a: Signed;
let priya: string;
let noah: string;

interface Quote {
  note: number;
  written: string;
  text?: string;
  fact?: string;
  on?: string | null;
  share: string;
}
interface Result {
  matched: { friends: number; lines: number };
  byFriend: { friend: string; name: string; found: number; lines: Quote[] }[];
  leftOut: { friends: number; lines: number };
}

// A page of `lines` written on `day`; gives back their ids.
async function save(who: Signed, day: string, ...lines: string[]): Promise<string[]> {
  const sent = lines.map((text) => ({ id: randomUUID(), text }));
  accounts.clock.now = new Date(`${day}T18:00:00Z`);
  expect((await call(who, "PUT", `/v1/notes/${day}`, { title: null, version: null, lines: sent })).statusCode).toBeLessThan(300);
  accounts.clock.now = NOW;
  return sent.map((l) => l.id);
}
const nothingSent = (): SentSoFar => ({ friends: [], notes: [], found: new Set(), refs: new Map(), masked: (text) => mask([text], 0).texts[0] ?? "" });
// The look-up as Claude would ask for it, for the signed-in account.
async function find(who: Signed, words: string[], { friends = [], when = "", sent = nothingSent() }: { friends?: string[]; when?: string; sent?: SentSoFar } = {}) {
  const listed = [...sent.friends];
  const checked = checkLookup("find_notes", { words, friends, when }, listed, TODAY);
  if ("error" in checked) throw new Error(checked.error);
  return (await runLookup(pool, { id: who.id, timeZone: "America/Los_Angeles" }, TODAY, checked.lookup, sent)).result as Result;
}
const listed = (...friends: { id: string; shortName: string }[]): SentSoFar => ({ ...nothingSent(), friends: friends.map((f, i) => ({ ref: `f${String(i + 1)}`, ...f })) });
const words = (result: Result) => result.byFriend.flatMap((f) => f.lines.map((l) => l.text ?? l.fact));
const NOTHING = { matched: { friends: 0, lines: 0 }, byFriend: [], leftOut: { friends: 0, lines: 0 } };

beforeAll(async () => {
  accounts = await testAccounts(pool);
});
beforeEach(async () => {
  accounts.clock.now = NOW;
  a = await signedUp("America/Los_Angeles");
  priya = await friend(a, "Priya");
  noah = await friend(a, "Noah");
});
afterAll(async () => {
  await accounts.app.close();
  await pool.end();
});

describe("find_notes: what comes back", () => {
  // Break: a friend with a match missing, or the count standing for the quotes shown rather than every line found.
  it("gives every friend with a match, most matches first, each with how many lines and 2 quotes", async () => {
    await save(a, "2026-11-02", "Priya wants to try the omakase place on 24th");
    await save(a, "2026-11-20", "Priya loves sushi", "Priya had sushi twice this week", "Noah is over sushi", "Noah started climbing");
    const result = await find(a, ["sushi", "omakase"]);
    expect(result.matched).toEqual({ friends: 2, lines: 4 });
    expect(result.byFriend.map((f) => [f.name, f.found, f.lines.length])).toEqual([["Priya", 3, 2], ["Noah", 1, 1]]);
    expect(result.leftOut).toEqual({ friends: 0, lines: 0 });
  });

  // Break: the newest line quoted over the one that has both words, or older lines first.
  it("quotes lines with more of the words first, then the newest", async () => {
    await save(a, "2026-10-01", "Priya likes sushi and omakase");
    await save(a, "2026-11-01", "Priya had sushi");
    await save(a, "2026-12-01", "Priya cooked sushi");
    expect(words(await find(a, ["sushi", "omakase"]))).toEqual(["Priya likes sushi and omakase", "Priya cooked sushi"]);
  });

  // Break: "New York" finding every "new", or "hiking/climbing" found by neither word.
  it("takes a phrase whole, and words with a slash between them apart", async () => {
    await save(a, "2026-12-01", "Noah got a new job", "Priya is moving to New York", "Noah is into hiking/climbing");
    expect(words(await find(a, ["New York"]))).toEqual(["Priya is moving to New York"]);
    expect(words(await find(a, ["climbing"]))).toEqual(["Noah is into hiking/climbing"]);
  });

  // Break: every line that says "Priya" beating the one line that answers.
  it("doesn't search a named friend's lines for their own name", async () => {
    await save(a, "2026-11-01", "Surgery went fine for Priya");
    await pool.query("update note_lines set text = 'Surgery went fine' where user_id = $1", [a.id]);
    await save(a, "2026-12-01", "Priya called");
    const sent = listed({ id: priya, shortName: "Priya" });
    expect(words(await find(a, ["Priya", "surgery"], { friends: ["f1"], sent }))).toEqual(["Surgery went fine"]);
  });

  // Break: friends quoted under someone else's label, a new friend taking a used label, or note numbers starting over.
  it("carries on from the friends and notes already sent", async () => {
    await save(a, "2026-11-20", "Priya loves sushi", "Noah loves sushi");
    const sent = listed({ id: noah, shortName: "Noah" });
    const before = { written: "2026-12-01", text: "Noah is away", on: null, fact: false, reach: { to: "you" as const }, friendId: noah };
    sent.notes.push(before, before);
    const result = await find(a, ["sushi"], { sent });
    expect(result.byFriend.map((f) => [f.friend, f.name, f.lines[0]?.note])).toEqual([["f1", "Noah", 3], ["f2", "Priya", 4]]);
    expect(sent.friends.map((f) => f.id)).toEqual([noah, priya]);
    expect(sent.notes.map((n) => n.friendId)).toEqual([noah, noah, noah, priya]);
  });

  // Break: another friend's lines when one was named, or 2 quotes when 20 may come.
  it("gives a named friend's lines only, up to 20, and their newest with no words", async () => {
    await save(a, "2026-11-20", ...Array.from({ length: 25 }, (_, i) => `Priya sushi night ${String(i)}`), "Noah loves sushi");
    const sent = () => listed({ id: priya, shortName: "Priya" });
    for (const asked of [["sushi"], []]) {
      const result = await find(a, asked, { friends: ["f1"], sent: sent() });
      expect(result.byFriend.map((f) => [f.name, f.found, f.lines.length])).toEqual([["Priya", 25, 20]]);
    }
  });

  // Break: the written day ignored, or its last day left out.
  it("keeps to the days asked about", async () => {
    await save(a, "2026-10-31", "Priya had sushi in October");
    await save(a, "2026-11-30", "Priya had sushi in November");
    await save(a, "2026-12-01", "Priya had sushi in December");
    expect(words(await find(a, ["sushi"], { when: "in November" }))).toEqual(["Priya had sushi in November"]);
  });

  // Break: Claude not told whom a text using the line may go to, or a fact read as something you wrote.
  it("says what each line's share allows, and gives a fact in Nudge's words", async () => {
    const [open = "", fact = ""] = await save(a, "2026-12-20", "Priya's sushi party went well", "She told me Priya can't stand raw fish");
    await pool.query("update note_lines set share = 'open' where id = $1", [open]);
    await pool.query("update note_lines set known = 'nudge', known_text = 'Priya doesn''t eat raw sushi' where id = $1", [fact]);
    const lines = (await find(a, ["sushi"])).byFriend[0]?.lines ?? [];
    expect(lines).toContainEqual({ note: expect.any(Number) as number, written: "2026-12-20", text: "Priya's sushi party went well", on: null, share: "ok anywhere" });
    expect(lines).toContainEqual({ note: expect.any(Number) as number, written: "2026-12-20", fact: "Priya doesn't eat raw sushi", share: "you only" });
  });

  // Break: a long line sent whole, or cut through a word.
  it("cuts a quote after a whole word before 200 characters", async () => {
    await save(a, "2026-12-20", `Priya sushi ${"abcdefg ".repeat(40)}`);
    const [quote = ""] = words(await find(a, ["sushi"]));
    expect(quote.length).toBeLessThanOrEqual(201);
    expect(quote).toMatch(/ abcdefg…$/);
  });

  // Spec: a safety limit of 100 quoted lines; past it every friend is still named and counted.
  // Break: friends past the limit missing, or left out without a word.
  it("names every friend past 100 quotes, and says how many weren't quoted", async () => {
    const names = Array.from({ length: 52 }, (_, i) => `Pal${String.fromCharCode(97 + Math.floor(i / 26), 97 + (i % 26))}`);
    for (const name of names) await friend(a, name);
    await save(a, "2026-12-20", ...names.map((name) => `${name} likes sushi`));
    await save(a, "2026-12-21", ...names.map((name) => `${name} had sushi`));
    const result = await find(a, ["sushi"]);
    expect(result.byFriend).toHaveLength(52);
    expect(result.byFriend.flatMap((f) => f.lines)).toHaveLength(100);
    expect(result.leftOut).toEqual({ friends: 2, lines: 4 });
  });
});

describe("find_notes: what never comes back", () => {
  // The security test. Break: a query that isn't filtered to the signed-in account.
  it("never gives another account's notes, even by their friend's own id", async () => {
    await save(a, "2026-12-20", "Priya loves sushi");
    const b = await signedUp("America/Los_Angeles");
    await friend(b, "Priya");
    expect(await find(b, ["sushi"])).toMatchObject(NOTHING);
    // A's friend id put on B's list, which the server never does: the query itself still finds nothing.
    for (const asked of [["sushi"], []]) expect(await find(b, asked, { friends: ["f1"], sent: listed({ id: priya, shortName: "Priya" }) })).toMatchObject(NOTHING);
  });

  // Break: Recently deleted things sent to the AI.
  it("leaves out a page and a friend in Recently deleted", async () => {
    await save(a, "2026-12-19", "Priya loves sushi");
    await save(a, "2026-12-20", "Noah loves sushi", "Priya and Noah had sushi");
    expect((await call(a, "DELETE", "/v1/notes/2026-12-19")).statusCode).toBe(204);
    expect((await call(a, "DELETE", `/v1/friends/${noah}`)).statusCode).toBeLessThan(300);
    const result = await find(a, ["sushi"]);
    expect(result.byFriend.map((f) => f.name)).toEqual(["Priya"]);
    expect(words(result)).toEqual(["Priya and Noah had sushi"]);
  });

  // Break: a crisis line sent, as a line or through the fact made from it.
  it("leaves out lines and facts with crisis words", async () => {
    const [, fact = "", worded = ""] = await save(a, "2026-12-20", "Priya said over sushi she wants to die", "Priya talked about suicide at sushi", "Priya sushi evening");
    await pool.query("update note_lines set known = 'nudge', known_text = 'Priya likes sushi' where id = $1", [fact]);
    await pool.query("update note_lines set known = 'nudge', known_text = 'Priya mentioned suicide' where id = $1", [worded]);
    expect(await find(a, ["sushi"])).toMatchObject(NOTHING);
    expect(await find(a, [], { friends: ["f1"], sent: listed({ id: priya, shortName: "Priya" }) })).toMatchObject(NOTHING);
  });

  // Break: a fact you removed coming back as a line, or an old fact beside the one that replaced it.
  it("leaves out facts you removed and facts a newer line replaced", async () => {
    const [removed = "", old = "", now = ""] = await save(a, "2026-12-20", "Priya hates sushi", "Priya eats sushi weekly", "Priya gave up sushi");
    await pool.query("update note_lines set known = 'nudge', known_text = text where id = any($1)", [[removed, old, now]]);
    await pool.query("update note_lines set replaced_by = $2 where id = $1", [old, now]);
    expect((await call(a, "PATCH", `/v1/notes/lines/${removed}`, { known: "removed" })).statusCode).toBeLessThan(300);
    expect(words(await find(a, ["sushi"]))).toEqual(["Priya gave up sushi"]);
  });

  // Break: a line under a friend you took off it, or one Nudge only wondered about; a line about you or nobody.
  it("leaves out friends you took off a line, unsure tags, and lines about no friend", async () => {
    const [off = "", unsure = ""] = await save(a, "2026-12-20", "Priya loves sushi", "Noah loves sushi", "I love sushi", "sushi is $20 now");
    await pool.query("update note_tags set state = 'removed' where line_id = $1", [off]);
    await pool.query("update note_tags set state = 'unsure' where line_id = $1", [unsure]);
    expect(await find(a, ["sushi"])).toMatchObject(NOTHING);
  });

  // Break: a friend's phone number or email sent to Anthropic, whole or cut in half.
  it("masks phone numbers and emails", async () => {
    await save(a, "2026-12-20", "Priya sushi place 415-555-0142, priya@example.com", `Priya sushi ${"x".repeat(180)} 415-555-0199`);
    // A friend saved by their number, with a line that says whom it may be mentioned to.
    await friend(a, "415-555-0177");
    const [theirs = ""] = await save(a, "2026-12-21", "415-555-0177 found a sushi bar");
    await pool.query("update note_lines set share = 'them' where id = $1", [theirs]);
    const result = await find(a, ["sushi"]);
    expect(result.byFriend).toHaveLength(2);
    const said = JSON.stringify(result);
    expect(said).toContain("ok to mention to [phone 1] until");
    expect(said).not.toMatch(/415|example\.com/);
  });
});

// The "of 50" in what the chat is told about a friend, counted on every message that names them.
describe("countLines", () => {
  // Break: a count that isn't what find_notes would find, so Claude looks for notes it can't get, or never looks.
  it("counts for each friend what a search with no words finds", async () => {
    await save(a, "2026-12-18", "Priya loves tea");
    await save(a, "2026-12-19", "Priya on a deleted page");
    const [both = "", , replaced = "", now = "", removed = "", worded = "", off = "", unsure = ""] = await save(
      a,
      "2026-12-20",
      "Priya and Noah had sushi",
      "Priya said she wants to die",
      "Priya eats sushi weekly",
      "Priya gave up sushi",
      "Priya hates soup",
      "Priya sushi evening",
      "Priya hums",
      "Priya sings",
    );
    await pool.query("update note_lines set known = 'nudge', known_text = text where id = any($1)", [[both, replaced, now, removed]]);
    await pool.query("update note_lines set replaced_by = $2 where id = $1", [replaced, now]);
    await pool.query("update note_lines set known = 'removed' where id = $1", [removed]);
    await pool.query("update note_lines set known = 'nudge', known_text = 'Priya mentioned suicide' where id = $1", [worded]);
    await pool.query("update note_tags set state = 'removed' where line_id = $1", [off]);
    await pool.query("update note_tags set state = 'unsure' where line_id = $1", [unsure]);
    expect((await call(a, "DELETE", "/v1/notes/2026-12-19")).statusCode).toBe(204);

    const sam = await friend(a, "Sam");
    const friendIds = [priya, noah, sam];
    const counted = await countLines(pool, a.id, friendIds);
    // Priya: the tea line, the sushi fact with Noah and the fact that replaced another.
    expect(counted).toEqual(new Map([[priya, 3], [noah, 1], [sam, 0]]));
    const found = await searchLines(pool, a.id, { words: [], friendIds, when: null }, TODAY);
    for (const id of friendIds) expect(counted.get(id)).toBe(found.filter((l) => l.friend.id === id).length);

    // The fact that replaced it is marked "Nudge won't use this", so neither is used; once it's gone, the old one is
    // current again in both.
    for (const [gone, left] of [["update note_lines set known = 'removed' where id = $1", 2], ["delete from note_lines where id = $1", 3]] as const) {
      await pool.query(gone, [now]);
      expect((await countLines(pool, a.id, [priya])).get(priya)).toBe(left);
      expect(await searchLines(pool, a.id, { words: [], friendIds: [priya], when: null }, TODAY)).toHaveLength(left);
    }

    const b = await signedUp("America/Los_Angeles");
    expect(await countLines(pool, b.id, [priya])).toEqual(new Map([[priya, 0]]));
  });
});
