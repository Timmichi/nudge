import { randomUUID } from "node:crypto";
import pg from "pg";
import { afterAll, beforeAll, beforeEach, describe, expect, it } from "vitest";
import { testAccounts, type TestAccounts } from "../support/accounts.js";
import { promiseHelpers, type Signed } from "../support/promises.js";

// A nudge from your note ends when its line goes (specs/015-notes, "How you see and fix what Nudge used"): deleting the
// line, deleting its page, removing its tag or fixing its date ends the open nudge (not_needed: nothing earned or
// lost), and a line that's gone empties the nudge's from_line. Real database, faked clock; the nudges are saved the
// way the nightly job saves them (S8), with their key and line.
const pool = new pg.Pool({ connectionString: process.env.DATABASE_URL, max: 2 });

let accounts: TestAccounts;
const { call, signedUp, friend } = promiseHelpers(() => accounts);

// Los Angeles (UTC-8). Monday 21 December 2026, 10 am there.
const la = (local: string) => new Date(new Date(`${local}Z`).getTime() + 8 * 3600_000);
let a: Signed;
let noah: string;
let priya: string;

interface Page {
  version: string | null;
  lines: { id: string; text: string }[];
}
const line = (text: string) => ({ id: randomUUID(), text });
const save = async (who: Signed, version: string | null, lines: { id: string; text: string }[]) =>
  (await call(who, "PUT", "/v1/notes/2026-12-21", { title: null, version, lines })).json<Page>();

// A nudge from `lineId` for one friend, open on Tue Dec 22, keyed by that date or undated.
async function noteNudge(who: Signed, friendId: string, lineId: string, on: string | null): Promise<string> {
  const made = await pool.query<{ id: string }>(
    `insert into bubbles (kind, nudge_type, text, counts_as, day, written_by, from_line)
     values ('nudge', 'just_in_time', 'Bring Noah some soup', 'give', '2026-12-22', 'nudge', $1) returning id`,
    [lineId],
  );
  const id = made.rows[0]?.id ?? "";
  await pool.query("insert into bubble_members (bubble_id, user_id, friend_id, nudge_key) values ($1, $2, $3, $4)", [
    id,
    who.id,
    friendId,
    `note:${friendId}:${lineId}:${on ?? "undated"}`,
  ]);
  return id;
}
const nudge = async (id: string) =>
  (
    await pool.query<{ state: string; from_line: string | null }>(
      "select m.state, b.from_line from bubbles b join bubble_members m on m.bubble_id = b.id where b.id = $1",
      [id],
    )
  ).rows;

beforeAll(async () => {
  accounts = await testAccounts(pool);
});

beforeEach(async () => {
  accounts.clock.now = la("2026-12-21T10:00:00");
  a = await signedUp("America/Los_Angeles");
  noah = await friend(a, "Noah");
  priya = await friend(a, "Priya");
});

afterAll(async () => {
  await accounts.app.close();
  await pool.end();
});

describe("a nudge from a note line", () => {
  // Break: the save deleting a dropped line without ending its nudge, or leaving from_line pointing at nothing.
  it("ends when its line is deleted from the page, and forgets the line", async () => {
    const sick = line("Noah is sick");
    const other = line("Priya got the job");
    const saved = await save(a, null, [sick, other]);
    const open = await noteNudge(a, noah, sick.id, null);
    const kept = await noteNudge(a, priya, other.id, null);
    await save(a, saved.version, [other]);
    expect(await nudge(open)).toEqual([{ state: "not_needed", from_line: null }]);
    expect(await nudge(kept)).toEqual([{ state: "open", from_line: other.id }]);
  });

  // Break: ending a nudge you already answered, which would undo its stars.
  it("leaves a done nudge done when its line goes", async () => {
    const sick = line("Noah is sick");
    const saved = await save(a, null, [sick]);
    const done = await noteNudge(a, noah, sick.id, null);
    await pool.query("update bubble_members set state = 'done', done_on = '2026-12-22' where bubble_id = $1", [done]);
    await save(a, saved.version, []);
    expect(await nudge(done)).toEqual([{ state: "done", from_line: null }]);
  });

  // Promising a nudge keeps its bubble, now a promise. Break: deleting the line, or removing its tag, ending a
  // promise you made, with no notice and no Undo.
  it("leaves a promise made from the nudge open when its line or tag goes", async () => {
    const sick = line("Noah is sick");
    const other = line("Noah and Priya are moving");
    const saved = await save(a, null, [sick, other]);
    const fromSick = await noteNudge(a, noah, sick.id, null);
    const fromOther = await noteNudge(a, priya, other.id, null);
    await pool.query("update bubbles set kind = 'promise' where id = any($1::uuid[])", [[fromSick, fromOther]]);
    await pool.query("update bubble_members set promised_on = '2026-12-21' where bubble_id = any($1::uuid[])", [[fromSick, fromOther]]);
    await save(a, saved.version, [other]);
    expect((await call(a, "PATCH", `/v1/notes/lines/${other.id}`, { tags: { remove: [priya] } })).statusCode).toBe(200);
    expect(await nudge(fromSick)).toEqual([{ state: "open", from_line: null }]);
    expect(await nudge(fromOther)).toEqual([{ state: "open", from_line: other.id }]);
  });

  // Spec item 9: "Its lines stop going to the AI at once, and open nudges made from them end." Break: Delete leaving
  // the page's nudges on Today.
  it("ends when its page is deleted, and stays ended after Restore", async () => {
    const sick = line("Noah is sick");
    await save(a, null, [sick]);
    const open = await noteNudge(a, noah, sick.id, null);
    expect((await call(a, "DELETE", "/v1/notes/2026-12-21")).statusCode).toBe(204);
    expect(await nudge(open)).toEqual([{ state: "not_needed", from_line: sick.id }]);
    expect((await call(a, "POST", "/v1/notes/2026-12-21/restore")).statusCode).toBe(200);
    expect(await nudge(open)).toEqual([{ state: "not_needed", from_line: sick.id }]);
    // Delete now: the line goes for good, and so does the link to it.
    await call(a, "DELETE", "/v1/notes/2026-12-21");
    expect((await call(a, "DELETE", "/v1/recently-deleted/notes/2026-12-21")).statusCode).toBe(204);
    expect(await nudge(open)).toEqual([{ state: "not_needed", from_line: null }]);
  });

  // Break: removing a tag ending every friend's nudge from the line, or none.
  it("ends for the friend whose tag you remove, and only for them", async () => {
    const both = line("Noah and Priya are moving");
    await save(a, null, [both]);
    const noahs = await noteNudge(a, noah, both.id, null);
    const priyas = await noteNudge(a, priya, both.id, null);
    expect((await call(a, "PATCH", `/v1/notes/lines/${both.id}`, { tags: { remove: [noah] } })).statusCode).toBe(200);
    expect(await nudge(noahs)).toEqual([{ state: "not_needed", from_line: both.id }]);
    expect(await nudge(priyas)).toEqual([{ state: "open", from_line: both.id }]);
  });

  // "Fixing its date ends that open nudge"; That's right keeps it. Break: confirming a date ending the nudge, or a
  // fixed date leaving the old day's nudge on Today.
  it("ends when you fix or remove the date it came from, not when you confirm it", async () => {
    const interview = line("Noah has an interview on Tuesday");
    await save(a, null, [interview]);
    const open = await noteNudge(a, noah, interview.id, "2026-12-22");
    const patch = (date: object) => call(a, "PATCH", `/v1/notes/lines/${interview.id}`, { date });
    expect((await patch({ place: 1, to: "confirm" })).statusCode).toBe(200);
    expect(await nudge(open)).toEqual([{ state: "open", from_line: interview.id }]);
    expect((await patch({ place: 1, to: { on: "2026-12-23" } })).statusCode).toBe(200);
    expect(await nudge(open)).toEqual([{ state: "not_needed", from_line: interview.id }]);

    const party = line("Noah's party on Saturday");
    const page = await call(a, "GET", "/v1/notes/2026-12-21");
    await save(a, page.json<Page>().version, [interview, party]);
    const saturday = await noteNudge(a, noah, party.id, "2026-12-26");
    expect((await call(a, "PATCH", `/v1/notes/lines/${party.id}`, { date: { place: 1, to: null } })).statusCode).toBe(200);
    expect(await nudge(saturday)).toEqual([{ state: "not_needed", from_line: party.id }]);
  });
});

describe("the note key", () => {
  // 0033: each line brings each friend's nudge once, ever. Break: a missing or open-only unique index, so a skipped
  // nudge comes back the next night.
  it("is unique among all rows, answered ones included", async () => {
    const sick = line("Noah is sick");
    await save(a, null, [sick]);
    const first = await noteNudge(a, noah, sick.id, null);
    await pool.query("update bubble_members set state = 'skipped' where bubble_id = $1", [first]);
    await expect(noteNudge(a, noah, sick.id, null)).rejects.toThrow(/bubble_members_note_key/);
  });

  // Break: a check that lets a note key name another friend than its row's.
  it("names the row's own friend", async () => {
    const sick = line("Noah is sick");
    await save(a, null, [sick]);
    const made = await pool.query<{ id: string }>(
      "insert into bubbles (kind, nudge_type, text, counts_as, day) values ('nudge', 'just_in_time', 'Soup', 'give', '2026-12-22') returning id",
    );
    await expect(
      pool.query("insert into bubble_members (bubble_id, user_id, friend_id, nudge_key) values ($1, $2, $3, $4)", [
        made.rows[0]?.id,
        a.id,
        priya,
        `note:${noah}:${sick.id}:undated`,
      ]),
    ).rejects.toThrow(/bubble_members_nudge_key/);
  });
});
