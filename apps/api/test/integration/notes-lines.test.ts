import { randomUUID } from "node:crypto";
import pg from "pg";
import { afterAll, beforeAll, beforeEach, describe, expect, it } from "vitest";
import { testAccounts, type TestAccounts } from "../support/accounts.js";
import { promiseHelpers, type Signed } from "../support/promises.js";

// POST /v1/notes/today/lines (specs/007-hold-drop, decision C and "The API"): "Anything to remember about Noah?" saved
// as a line in today's note (made if there's none), tagged to every friend it covered as yours (state you); a resent actionId
// answers the line already saved. The clock is faked; the database and the rest are real.
const pool = new pg.Pool({ connectionString: process.env.DATABASE_URL, max: 2 });

let accounts: TestAccounts;
const { call: request, signedUp, friend } = promiseHelpers(() => accounts);
const remember = (who: Signed, friendIds: string[], text: string, actionId: string = randomUUID()) =>
  request(who, "POST", "/v1/notes/today/lines", { actionId, friendIds, text });

// Los Angeles (UTC-8). Tuesday 15 December 2026, 10 am there.
const la = (local: string) => new Date(new Date(`${local}Z`).getTime() + 8 * 3600_000);
let a: Signed;
let sam: string;
let priya: string;

// Your notes as they're stored: each day's title and lines in order (note_lines, spec 015), and every tag.
const notesOf = async (who: Signed) =>
  (
    await pool.query<{ day: string; title: string; lines: unknown }>(
      `select n.day::text as day, n.title,
              coalesce(json_agg(json_build_object('id', l.id, 'text', l.text, 'writtenOn', l.written_on::text)
                                order by l.position) filter (where l.id is not null), '[]') as lines
       from notes n left join note_lines l on l.note_id = n.id
       where n.user_id = $1 group by n.id order by n.day, n.created_at`,
      [who.id],
    )
  ).rows;
const tagsOf = async (who: Signed) =>
  (
    await pool.query<{ line_id: string; friend_id: string; state: string }>(
      "select line_id, friend_id, state from note_tags where user_id = $1 order by created_at",
      [who.id],
    )
  ).rows;

beforeAll(async () => {
  accounts = await testAccounts(pool);
});

beforeEach(async () => {
  accounts.clock.now = la("2026-12-15T10:00:00");
  a = await signedUp("America/Los_Angeles");
  sam = await friend(a, "Sam");
  priya = await friend(a, "Priya");
});

afterAll(async () => {
  await accounts.app.close();
  await pool.end();
});

describe("POST /v1/notes/today/lines", () => {
  // "Anything to remember about Sam and Priya?" after a meet-up with both: one line in a note of its own, tagged to
  // each. Break: the second line joined to the first's note, a tag missing or suggested, or the line given a new id.
  it("saves each line as its own note for today, tagged to every friend", async () => {
    const first = randomUUID();
    const saved = await remember(a, [sam], "  He has an interview coming up ", first);
    expect([saved.statusCode, saved.json()]).toEqual([201, { id: first, text: "He has an interview coming up", day: "2026-12-15", friendIds: [sam] }]);
    const second = randomUUID();
    expect((await remember(a, [sam, priya], "Both want to try the new ramen place", second)).statusCode).toBe(201);
    expect(await notesOf(a)).toEqual([
      {
        day: "2026-12-15",
        title: "Tue, Dec 15",
        lines: [{ id: first, text: "He has an interview coming up", writtenOn: "2026-12-15" }],
      },
      {
        day: "2026-12-15",
        title: "Tue, Dec 15",
        lines: [
          { id: second, text: "Both want to try the new ramen place", writtenOn: "2026-12-15" },
        ],
      },
    ]);
    expect(await tagsOf(a)).toEqual([
      { line_id: first, friend_id: sam, state: "you" },
      { line_id: second, friend_id: sam, state: "you" },
      { line_id: second, friend_id: priya, state: "you" },
    ]);
  });

  // The note is the Nudge day's, which ends at 3 AM. Break: a line at 1 AM going on the calendar day's note.
  it("puts a line written at 1 AM on the day before's note", async () => {
    accounts.clock.now = la("2026-12-16T01:00:00");
    expect((await remember(a, [sam], "Late call, sounded tired")).json()).toMatchObject({ day: "2026-12-15" });
    expect((await notesOf(a)).map((n) => n.day)).toEqual(["2026-12-15"]);
  });

  // Tasks S4: a line saved from the chat is dated as a typed one is ("Saturday" said on Tue Dec 15 is Sat Dec 19).
  // Break: only pages saved from Notes get dates.
  it("dates the line by its words", async () => {
    await remember(a, [sam], "Sam's party Saturday");
    const page = (await request(a, "GET", "/v1/notes/2026-12-15")).json<{ lines: { dates: unknown[] }[] }>();
    expect(page.lines[0]?.dates).toEqual([{ place: 1, on: "2026-12-19", until: null, span: "day", sure: true }]);
  });

  // "A resent actionId finds that line and saves nothing twice", even after the day turns. Break: a resend adding the
  // line again, or tagging it twice.
  it("answers a resend with the line already saved, once", async () => {
    const actionId = randomUUID();
    await remember(a, [sam], "Loves the new job", actionId);
    accounts.clock.now = la("2026-12-16T09:00:00");
    const again = await remember(a, [sam], "Loves the new job", actionId);
    expect([again.statusCode, again.json()]).toEqual([200, { id: actionId, text: "Loves the new job", day: "2026-12-15", friendIds: [sam] }]);
    expect(await notesOf(a)).toHaveLength(1);
    expect(await tagsOf(a)).toHaveLength(1);
  });

  // "one optional line" of 1 to 500 characters, about at least one friend. Break: a 501-character or empty line
  // saved, or a line about nobody.
  it("refuses an empty or 501-character line, or no friend", async () => {
    expect((await remember(a, [sam], "a".repeat(500))).statusCode).toBe(201);
    for (const reply of [await remember(a, [sam], "a".repeat(501)), await remember(a, [sam], "   "), await remember(a, [], "Hi")]) {
      expect([reply.statusCode, reply.json()]).toEqual([400, { error: "bad_request" }]);
    }
  });

  // Two accounts never see each other's notes. Break: tagging someone else's friend, or a resend of another account's
  // actionId answering their line.
  it("tags only your own friends, and never answers with someone else's line", async () => {
    const b = await signedUp("America/Los_Angeles");
    const leo = await friend(b, "Leo");
    const actionId = randomUUID();
    await remember(b, [leo], "Moving to Lisbon", actionId);
    const refused = await remember(a, [leo], "Moving to Lisbon");
    expect([refused.statusCode, refused.json()]).toEqual([400, { error: "bad_request" }]);
    const mine = await remember(a, [sam], "Sam's own line", actionId);
    expect([mine.statusCode, mine.json()]).toMatchObject([201, { text: "Sam's own line", friendIds: [sam] }]);
    expect((await notesOf(b))[0]?.lines).toEqual([{ id: actionId, text: "Moving to Lisbon", writtenOn: "2026-12-15" }]);
  });
});
