import { randomUUID } from "node:crypto";
import pg from "pg";
import { afterAll, beforeAll, beforeEach, describe, expect, it } from "vitest";
import { testAccounts, type TestAccounts } from "../support/accounts.js";
import { promiseHelpers, type Signed } from "../support/promises.js";

// Saving a page (specs/015-notes, tasks S2): PUT /v1/notes/:day on the real database. The clock is faked.
const pool = new pg.Pool({ connectionString: process.env.DATABASE_URL, max: 2 });

let accounts: TestAccounts;
const { call, signedUp, friend } = promiseHelpers(() => accounts);

// Los Angeles (UTC-8). Monday 21 December 2026, 10 am there.
const la = (local: string) => new Date(new Date(`${local}Z`).getTime() + 8 * 3600_000);
let a: Signed;
let priya: string;

interface Line {
  id: string;
  text: string;
  writtenOn: string;
  tags: { friendId: string; state: string }[];
  unsure: { said: string; friendIds: string[] }[];
  dates: { place: number; on: string; until: string | null; span: string; sure: boolean }[];
}
interface Page {
  day: string;
  version: string | null;
  lines: Line[];
  crisis?: boolean;
}

const page = async (who: Signed, day: string) => (await call(who, "GET", `/v1/notes/${day}`)).json<Page>();
const save = (who: Signed, day: string, version: string | null, lines: { id: string; text: string }[]) =>
  call(who, "PUT", `/v1/notes/${day}`, { version, lines });
const line = (text: string) => ({ id: randomUUID(), text });

beforeAll(async () => {
  accounts = await testAccounts(pool);
});

beforeEach(async () => {
  accounts.clock.now = la("2026-12-21T10:00:00");
  a = await signedUp("America/Los_Angeles");
  priya = await friend(a, "Priya");
  await friend(a, "Noah");
});

afterAll(async () => {
  await accounts.app.close();
  await pool.end();
});

describe("PUT /v1/notes/:day", () => {
  // The app's generated client leaves a nil version out instead of sending null. Break: a 400 for the app's
  // first save, or a left-out version taken as a stale one.
  it("takes a left-out version as null", async () => {
    const first = await call(a, "PUT", "/v1/notes/2026-12-21", { lines: [line("Priya got the Figma job")] });
    expect(first.statusCode).toBe(200);
    expect(first.json<Page>()).toMatchObject({ lines: [{ text: "Priya got the Figma job" }] });
  });

  // Notes have no title since 2026-12-22, but an app installed before then still sends one. Break: its save refused.
  it("ignores the title an older app sends", async () => {
    const old = await call(a, "PUT", "/v1/notes/2026-12-21", { title: "Camping plan", version: null, lines: [line("Bring the tent")] });
    expect(old.statusCode).toBe(200);
    expect(old.json()).not.toHaveProperty("title");
  });

  // Spec: "Write 'Priya got the Figma job' and Priya's tag appears"; each line carries the day it was written. Break:
  // code's tag missing, the page saved under another day, or the written day not today.
  it("saves today's page, tagging names code knows, each line written today", async () => {
    expect(await page(a, "2026-12-21")).toEqual({ day: "2026-12-21", version: null, wontUse: false, lines: [] });
    const job = line("Priya got the Figma job, starts Jan 4");
    const pasta = line("Need to try that lemon pasta recipe");
    const saved = await save(a, "2026-12-21", null, [job, pasta]);
    expect(saved.statusCode).toBe(200);
    expect(saved.json<Page>()).toMatchObject({
      crisis: false,
      lines: [
        { id: job.id, text: job.text, writtenOn: "2026-12-21", tags: [{ friendId: priya, state: "auto" }], unsure: [] },
        { id: pasta.id, text: pasta.text, writtenOn: "2026-12-21", tags: [], unsure: [] },
      ],
    });
    expect(await page(a, "2026-12-21")).toEqual({ ...saved.json<Page>(), crisis: undefined });
  });

  // Spec: "A line added to Monday's page on Wednesday was written Wednesday"; "Editing a line never moves its day".
  // Break: a new line on an old page given the page's day, or an edit moving the written day.
  it("writes a new line on an old page today, and an edit keeps a line's day", async () => {
    const first = line("Noah is sick");
    const monday = (await save(a, "2026-12-21", null, [first])).json<Page>();
    accounts.clock.now = la("2026-12-23T10:00:00");
    const later = line("He's feeling better");
    const wednesday = await save(a, "2026-12-21", monday.version, [{ id: first.id, text: "Noah is sick, flu" }, later]);
    expect(wednesday.json<Page>().lines.map((l) => [l.text, l.writtenOn])).toEqual([
      ["Noah is sick, flu", "2026-12-21"],
      ["He's feeling better", "2026-12-23"],
    ]);
  });

  // Spec: two Sams give "Sam?"; "a removed tag never comes back on that line". Break: one Sam picked, or an edit
  // bringing back a tag you removed.
  it("asks which Sam, and never brings back a removed tag", async () => {
    const samKim = (await call(a, "POST", "/v1/friends", { firstName: "Sam", lastName: "Kim", rhythmDays: 14 })).json<{ id: string }>().id;
    const samOrtiz = (await call(a, "POST", "/v1/friends", { firstName: "Sam", lastName: "Ortiz", rhythmDays: 14 })).json<{ id: string }>().id;
    const tent = line("Sam said he'd bring the tent");
    const dinner = line("Dinner with Priya on Friday");
    const saved = (await save(a, "2026-12-21", null, [tent, dinner])).json<Page>();
    expect(saved.lines[0]?.unsure).toEqual([{ said: "Sam", friendIds: [samKim, samOrtiz] }]);
    await pool.query("update note_tags set state = 'removed' where line_id = $1 and friend_id = $2", [dinner.id, priya]);
    const edited = await save(a, "2026-12-21", saved.version, [tent, { id: dinner.id, text: "Dinner with Priya on Saturday" }]);
    expect(edited.json<Page>().lines[1]?.tags).toEqual([]);
  });

  // Tim, 2026-12-21: code splits pasted text at its line breaks, and a paragraph over 2,000 characters at its last
  // sentence end; a typed paragraph stays one line. Break: a pasted block kept whole, or a 1,500-character paragraph cut.
  it("splits pasted text into lines, and keeps a long typed paragraph as one line", async () => {
    const pasted = line("Priya got the Figma job\nShe's been vegetarian since last year\n\nNoah is moving on Saturday");
    const typed = line("Had coffee with Noah today and he told me all about the move. ".repeat(24).trimEnd());
    const saved = (await save(a, "2026-12-21", null, [pasted, typed])).json<Page>();
    expect(saved.lines.map((l) => l.text)).toEqual([
      "Priya got the Figma job",
      "She's been vegetarian since last year",
      "Noah is moving on Saturday",
      typed.text,
    ]);
    expect(saved.lines[0]?.id).toBe(pasted.id);
    expect(saved.lines[3]?.id).toBe(typed.id);
  });

  // Plan: "409 changed if another phone saved first", "409 note_full", "crisis: true". Break: a stale save
  // overwriting a newer one, a page over 20,000 characters saved, or a crisis line not flagged.
  it("refuses a stale or overfull save, and flags crisis words while saving them", async () => {
    const first = (await save(a, "2026-12-21", null, [line("Noah is sick")])).json<Page>();
    const stale = await save(a, "2026-12-21", null, [line("From the other phone")]);
    expect([stale.statusCode, stale.json()]).toEqual([409, { error: "changed" }]);
    const full = await save(a, "2026-12-21", first.version, Array.from({ length: 11 }, () => line("a".repeat(2000))));
    expect([full.statusCode, full.json()]).toEqual([409, { error: "note_full" }]);
    const crisis = await save(a, "2026-12-21", first.version, [line("Some days I want to end it all")]);
    expect(crisis.json<Page>()).toMatchObject({ crisis: true, lines: [{ text: "Some days I want to end it all" }] });
  });

  // From /code-review: a page whose note is in Recently deleted isn't written into; an edit naming Sam K. in full
  // settles a "Sam?". Break: lines hidden in a deleted note, or the old "Sam?" kept beside the new tag.
  it("refuses a day in Recently deleted, and settles a Sam? the words now name", async () => {
    const samKim = (await call(a, "POST", "/v1/friends", { firstName: "Sam", lastName: "Kim", rhythmDays: 14 })).json<{ id: string }>().id;
    await call(a, "POST", "/v1/friends", { firstName: "Sam", lastName: "Ortiz", rhythmDays: 14 });
    const tent = line("Sam said he'd bring the tent");
    const first = (await save(a, "2026-12-21", null, [tent])).json<Page>();
    const named = (await save(a, "2026-12-21", first.version, [{ id: tent.id, text: "Sam K. said he'd bring the tent" }])).json<Page>();
    expect(named.lines[0]).toMatchObject({ tags: [{ friendId: samKim, state: "auto" }], unsure: [] });
    await pool.query("update notes set deleted_at = now() where user_id = $1", [a.id]);
    const refused = await save(a, "2026-12-21", null, [line("Back again")]);
    expect([refused.statusCode, refused.json()]).toEqual([409, { error: "in_recently_deleted" }]);
  });

  // From the Notes tab's review: Split into lines saves the first piece under the paragraph's id, so it kept every tag
  // Nudge had put on the paragraph. Changed words drop Nudge's own tags (code tags the words again here, the reading
  // call reads the line again); tags you set stay. Break: "Had coffee with Noah." still tagged Priya, or your June
  // tag gone.
  it("drops Nudge's tags from changed words, and keeps the ones you set", async () => {
    const june = await friend(a, "June");
    const coffee = line("Had coffee with Noah. His sister is moving to Denver.");
    await save(a, "2026-12-21", null, [coffee]);
    // As the reading call would: Priya is "his sister", and the line is about you too.
    await pool.query(
      "insert into note_tags (note_id, user_id, line_id, friend_id, state) select note_id, user_id, id, $2, 'auto' from note_lines where id = $1",
      [coffee.id, priya],
    );
    await pool.query("update note_lines set about_me = 'auto', read_at = now() where id = $1", [coffee.id]);
    await call(a, "PATCH", `/v1/notes/lines/${coffee.id}`, { tags: { add: [june] } });
    const version = (await page(a, "2026-12-21")).version;
    const pieces = [{ id: coffee.id, text: "Had coffee with Noah." }, line("His sister is moving to Denver.")];
    const split = (await save(a, "2026-12-21", version, pieces)).json<Page & { lines: (Line & { me: string | null })[] }>();
    const names = new Map([[june, "June"], [priya, "Priya"]]);
    const tags = split.lines[0]?.tags.map((t) => `${names.get(t.friendId) ?? "Noah"} ${t.state}`).sort();
    expect([tags, split.lines[0]?.me, split.lines[1]?.tags]).toEqual([["June you", "Noah auto"], null, []]);
  });

  // From /code-review: the reading call never reads a line with crisis words, so Nudge's tags on it would never come
  // back. Break: the Priya tag gone from the line once it has crisis words, and with it from Priya's notes.
  it("keeps Nudge's tags on a line whose new words have crisis words", async () => {
    const hard = line("She's been struggling");
    await save(a, "2026-12-21", null, [hard]);
    await pool.query(
      "insert into note_tags (note_id, user_id, line_id, friend_id, state) select note_id, user_id, id, $2, 'auto' from note_lines where id = $1",
      [hard.id, priya],
    );
    const version = (await page(a, "2026-12-21")).version;
    const edited = (await save(a, "2026-12-21", version, [{ id: hard.id, text: "She's been struggling, some days I want to end it all" }])).json<Page>();
    expect(edited.lines[0]?.tags).toEqual([{ friendId: priya, state: "auto" }]);
  });

  // Tasks S4: "next week" written Mon Dec 21 is "Week of Dec 28?"; a typo fix keeps the date; changed date words are
  // read against the line's written day, not today. Break: no date written on save, an edit re-reading a confirmed
  // date, or "Wednesday" counted from the day of the edit.
  it("dates a line on save from its written day, and an edit keeps the date", async () => {
    const interview = line("Noah has an interview next week");
    const surgery = line("Priya's surgery Tuesday");
    const first = (await save(a, "2026-12-21", null, [interview, surgery])).json<Page>();
    expect(first.lines.map((l) => l.dates)).toEqual([
      [{ place: 1, on: "2026-12-28", until: "2027-01-03", span: "week", sure: false }],
      [{ place: 1, on: "2026-12-22", until: null, span: "day", sure: true }],
    ]);
    await call(a, "PATCH", `/v1/notes/lines/${interview.id}`, { date: { place: 1, to: "confirm" } });
    accounts.clock.now = la("2026-12-28T10:00:00");
    const version = (await page(a, "2026-12-21")).version;
    const edited = (
      await save(a, "2026-12-21", version, [
        { id: interview.id, text: "Noah has an intervew next week" },
        { id: surgery.id, text: "Priya's surgery Wednesday, then Friday" },
      ])
    ).json<Page>();
    expect(edited.lines.map((l) => l.dates)).toEqual([
      [{ place: 1, on: "2026-12-28", until: "2027-01-03", span: "week", sure: true }],
      [
        { place: 1, on: "2026-12-23", until: null, span: "day", sure: true },
        { place: 2, on: "2026-12-25", until: null, span: "day", sure: true },
      ],
    ]);
  });

  // Tim, 2026-12-21: No date keeps the date as removed, so the same words never bring it back, even without their "on";
  // new date words still date the line. Break: a removed date written again on the next save.
  it("never brings back a date you removed from the same words", async () => {
    const dinner = line("Dinner with Noah on Friday");
    const first = (await save(a, "2026-12-21", null, [dinner])).json<Page>();
    await call(a, "PATCH", `/v1/notes/lines/${dinner.id}`, { date: { place: 1, to: null } });
    const version = (await page(a, "2026-12-21")).version;
    const again = (await save(a, "2026-12-21", version, [{ id: dinner.id, text: "Dinner with Noah, Friday, his pick" }])).json<Page>();
    expect([first.lines[0]?.dates.length, again.lines[0]?.dates]).toEqual([1, []]);
    const moved = (await save(a, "2026-12-21", again.version, [{ id: dinner.id, text: "Dinner with Noah on Friday, then Christmas" }])).json<Page>();
    expect(moved.lines[0]?.dates).toEqual([{ place: 2, on: "2026-12-25", until: null, span: "day", sure: true }]);
  });

  // From /code-review: changed date words are read again ("Jan 1" to "Jan 12", "Tuesday" to "next Tuesday"), chips
  // follow the order of the words, and a free place takes a later date. Break: the old date kept because its words are
  // inside the new ones, Christmas shown before Friday, or a third date skipped while a place is free.
  it("reads changed date words again and keeps chips in word order", async () => {
    const flight = line("Flight Jan 1");
    const surgery = line("Priya's surgery Tuesday");
    const plans = line("Tuesday then Friday");
    const first = (await save(a, "2026-12-21", null, [flight, surgery, plans])).json<Page>();
    await call(a, "PATCH", `/v1/notes/lines/${plans.id}`, { date: { place: 1, to: null } });
    const version = (await page(a, "2026-12-21")).version;
    const edited = (
      await save(a, "2026-12-21", version, [
        { id: flight.id, text: "Flight Jan 12" },
        { id: surgery.id, text: "Priya's surgery next Tuesday" },
        { id: plans.id, text: "Tuesday, Tuesday again, then Christmas" },
      ])
    ).json<Page>();
    expect([first.lines[0]?.dates[0]?.on, ...edited.lines.map((l) => l.dates.map((d) => [d.place, d.on]))]).toEqual([
      "2027-01-01",
      [[1, "2027-01-12"]],
      [[1, "2026-12-29"]],
      [[2, "2026-12-25"]],
    ]);
    const swapped = (await save(a, "2026-12-21", edited.version, [{ id: plans.id, text: "Saturday then Christmas" }])).json<Page>();
    expect(swapped.lines[0]?.dates.map((d) => [d.place, d.on])).toEqual([
      [1, "2026-12-26"],
      [2, "2026-12-25"],
    ]);
  });

  // Two accounts never see each other's pages; no page for a day not yet come. Break: B reading A's lines, or a page
  // saved for tomorrow.
  it("keeps each account's pages its own, and refuses a day after today", async () => {
    await save(a, "2026-12-21", null, [line("Priya got the Figma job")]);
    const b = await signedUp("America/Los_Angeles");
    expect((await page(b, "2026-12-21")).lines).toEqual([]);
    expect((await save(a, "2026-12-22", null, [line("Tomorrow")])).statusCode).toBe(400);
  });
});
