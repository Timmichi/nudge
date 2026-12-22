import { randomUUID } from "node:crypto";
import pg from "pg";
import { afterAll, beforeAll, beforeEach, describe, expect, it } from "vitest";
import { testAccounts, type TestAccounts } from "../support/accounts.js";
import { promiseHelpers, type Signed } from "../support/promises.js";

// One line (specs/015-notes, tasks S3; plan "Routes"): PATCH /v1/notes/lines/:id on the real database. Tags added and
// removed by hand, "Sam?" and "Who?" answered, the Me tag, and a date confirmed, fixed or removed. The clock is faked.
const pool = new pg.Pool({ connectionString: process.env.DATABASE_URL, max: 2 });

let accounts: TestAccounts;
const { call, signedUp, friend } = promiseHelpers(() => accounts);

// Los Angeles (UTC-8). Monday 21 December 2026, 10 am there.
const la = (local: string) => new Date(new Date(`${local}Z`).getTime() + 8 * 3600_000);
let a: Signed;
let priya: string;
let noah: string;

interface Line {
  id: string;
  text: string;
  tags: { friendId: string; state: string }[];
  unsure: { said: string; friendIds: string[] }[];
  me: string | null;
  dates: { place: number; on: string; until: string | null; span: string; sure: boolean }[];
}
interface Page {
  version: string | null;
  lines: Line[];
}

const save = async (who: Signed, version: string | null, lines: { id: string; text: string }[]) =>
  (await call(who, "PUT", "/v1/notes/2026-12-21", { title: null, version, lines })).json<Page>();
const line = (text: string) => ({ id: randomUUID(), text });
const patch = (who: Signed, id: string, body: object) => call(who, "PATCH", `/v1/notes/lines/${id}`, body);
const changed = async (who: Signed, id: string, body: object) => (await patch(who, id, body)).json<Page>();
const sams = async (who: Signed) => [
  (await call(who, "POST", "/v1/friends", { firstName: "Sam", lastName: "Kim", rhythmDays: 14 })).json<{ id: string }>().id,
  (await call(who, "POST", "/v1/friends", { firstName: "Sam", lastName: "Ortiz", rhythmDays: 14 })).json<{ id: string }>().id,
];
// "Who?" rows as the reading call (S5) leaves them: one per likely friend, with the words and its key for the person.
const who = async (lineId: string, said: string, person: string, friendIds: string[]) => {
  for (const [i, friendId] of friendIds.entries()) {
    await pool.query(
      `insert into note_tags (note_id, user_id, line_id, friend_id, state, said, person, created_at)
       select note_id, user_id, id, $2, 'unsure', $3, $4, now() + $5 * interval '1 millisecond' from note_lines where id = $1`,
      [lineId, friendId, said, person, i],
    );
  }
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

describe("PATCH /v1/notes/lines/:id", () => {
  // Spec item 2: "Tap a tag to remove or change it. Tap the empty tag spot ... to add one"; "a removed tag never comes
  // back on that line". Break: a hand tag not saved as yours, or a removed tag back after an edit.
  it("adds and removes tags by hand, and a removed one stays removed", async () => {
    const dinner = line("Dinner with Priya on Friday");
    const saved = await save(a, null, [dinner]);
    const added = await changed(a, dinner.id, { tags: { add: [noah] } });
    expect(added.lines[0]?.tags).toEqual([
      { friendId: priya, state: "auto" },
      { friendId: noah, state: "you" },
    ]);
    expect(added.version).toBe(saved.version);
    expect((await changed(a, dinner.id, { tags: { remove: [priya] } })).lines[0]?.tags).toEqual([{ friendId: noah, state: "you" }]);
    const edited = await save(a, saved.version, [{ id: dinner.id, text: "Dinner with Priya on Saturday" }]);
    expect(edited.lines[0]?.tags).toEqual([{ friendId: noah, state: "you" }]);
  });

  // Tasks S3: "a hand tag "Pri" saves Pri for Priya and tags the next line". Break: the name not learned, or the next
  // line with "Pri" left untagged.
  it("learns a name from a hand tag, and tags the next line by it", async () => {
    const job = line("Pri got the Figma job");
    const saved = await save(a, null, [job]);
    expect(saved.lines[0]?.tags).toEqual([]);
    await changed(a, job.id, { tags: { add: [priya] } });
    const next = await save(a, saved.version, [job, line("Lunch with Pri on Friday")]);
    expect(next.lines[1]?.tags).toEqual([{ friendId: priya, state: "auto" }]);
    // Taking the tag off keeps the name: only you remove one, on the friend's card (a name you typed there too).
    await pool.query("update friends set other_names = array_append(other_names, 'Pip') where id = $1", [priya]);
    await changed(a, job.id, { tags: { remove: [priya] } });
    const after = await save(a, next.version, [
      ...next.lines.map((l) => ({ id: l.id, text: l.text })),
      line("Pri is moving"),
      line("Pip is coming"),
    ]);
    expect(after.lines[2]?.tags).toEqual([{ friendId: priya, state: "auto" }]);
    expect(after.lines[3]?.tags).toEqual([{ friendId: priya, state: "auto" }]);
    const names = await pool.query<{ other_names: string[] }>("select other_names from friends where id = $1", [priya]);
    expect(names.rows[0]?.other_names).toEqual(["Pri", "Pip"]);
  });

  // From /code-review: an answered "Sam?" stays answered when the line is edited. Break: the other Sam asked again.
  it("keeps a Sam? answered after an edit", async () => {
    const [samKim] = await sams(a);
    const tent = line("Sam said he'd bring the tent");
    const saved = await save(a, null, [tent]);
    await changed(a, tent.id, { who: { said: "Sam", answer: samKim } });
    const edited = await save(a, saved.version, [{ id: tent.id, text: "Sam said he'd bring the big tent" }]);
    expect(edited.lines[0]).toMatchObject({ tags: [{ friendId: samKim, state: "you" }], unsure: [] });
  });

  // Plan: "Answering `who` answers every `unsure` row on the page with the same `person`: the friend picked becomes
  // `you`, the other choices `removed`"; spec: Not a friend "drops the "Who?" and keeps the line's other tags". Break:
  // one line answered and its twin left waiting, another person's "Who?" answered too, or Not a friend dropping tags.
  it("answers a Who? on every line about the same person", async () => {
    const [moving, vegetarian, sister] = [line("Priya is moving Saturday"), line("She's been vegetarian since last year"), line("She lands at 6")];
    const other = line("Noah says she is lovely");
    await save(a, null, [moving, vegetarian, sister, other]);
    await who(vegetarian.id, "She", "p1", [priya, noah]);
    await who(sister.id, "She", "p1", [priya, noah]);
    await who(other.id, "she", "p2", [priya]);
    const answered = await changed(a, vegetarian.id, { who: { said: "She", answer: priya } });
    expect(answered.lines.map((l) => [l.tags, l.unsure])).toEqual([
      [[{ friendId: priya, state: "auto" }], []],
      [[{ friendId: priya, state: "you" }], []],
      [[{ friendId: priya, state: "you" }], []],
      [[{ friendId: noah, state: "auto" }], [{ said: "she", friendIds: [priya] }]],
    ]);
    const none = await changed(a, other.id, { who: { said: "she", answer: "not_a_friend" } });
    expect(none.lines[3]).toMatchObject({ tags: [{ friendId: noah, state: "auto" }], unsure: [] });
  });

  // Spec: "Code's two Sams work the same way ("Sam?", menu 'Which Sam?', the two Sams, Someone else…, Not a friend)".
  // Break: Someone else (a friend not on the list) refused, or the Sams left waiting.
  it("answers a Sam? with someone else", async () => {
    await sams(a);
    const tent = line("Sam said he'd bring the tent");
    await save(a, null, [tent]);
    expect((await changed(a, tent.id, { who: { said: "Sam", answer: noah } })).lines[0]).toMatchObject({
      tags: [{ friendId: noah, state: "you" }],
      unsure: [],
    });
  });

  // From /code-review: code can't tell two lines' Sams are the same Sam, so each "Sam?" is its own; a hand tag for one
  // of a "Who?"'s friends answers it; an answer never brings back a tag removed by hand on another line; and a friend
  // turned down as "she" is still tagged when a later edit names them. Break: line 2's Sam answered by line 1's, a
  // "Who?" left with one choice fewer, a removed tag back, or the edit's Priya tag blocked.
  it("answers each Sam? on its own, and never blocks or brings back a tag", async () => {
    const [samKim] = await sams(a);
    const [tent, birthday] = [line("Sam said he'd bring the tent"), line("Sam's birthday is Friday")];
    const lands = line("She lands at 6");
    const [vegetarian, coffee] = [line("She's been vegetarian since last year"), line("Coffee with her soon")];
    const saved = await save(a, null, [tent, birthday, lands, vegetarian, coffee]);
    expect((await changed(a, tent.id, { who: { said: "Sam", answer: samKim } })).lines[1]?.unsure).toHaveLength(1);

    await who(vegetarian.id, "She", "p1", [priya, noah]);
    await who(coffee.id, "her", "p1", [noah]);
    // Priya removed from the coffee line by hand earlier.
    await pool.query("insert into note_tags (note_id, user_id, line_id, friend_id, state) select note_id, user_id, id, $2, 'removed' from note_lines where id = $1", [
      coffee.id,
      priya,
    ]);
    const added = await changed(a, vegetarian.id, { tags: { add: [priya] } });
    expect(added.lines.slice(3).map((l) => [l.tags, l.unsure])).toEqual([
      [[{ friendId: priya, state: "you" }], []],
      [[], []],
    ]);

    await who(lands.id, "She", "p2", [priya, noah]);
    await changed(a, lands.id, { who: { said: "She", answer: "not_a_friend" } });
    const edited = await save(a, saved.version, [tent, birthday, { id: lands.id, text: "She lands at 6, Priya will pick her up" }, vegetarian, coffee]);
    expect(edited.lines[2]?.tags).toEqual([{ friendId: priya, state: "auto" }]);
  });

  // Plan: the Me tag is yours, Nudge's or removed. Break: Me not saved, or removing it leaving it on.
  it("sets and removes the Me tag", async () => {
    const away = line("Away Jan 3 to 10");
    await save(a, null, [away]);
    expect((await changed(a, away.id, { me: "you" })).lines[0]?.me).toBe("you");
    expect((await changed(a, away.id, { me: "removed" })).lines[0]?.me).toBeNull();
  });

  // Spec item 3: "Tap either for That's right, another day, or No date"; "Confirming or fixing the date takes the "?"
  // away". Break: confirm leaving the "?", a fix keeping the old span, or No date leaving the chip.
  it("confirms, fixes or removes a date by its place", async () => {
    const interview = line("Noah has an interview next week, then moves sometime next month");
    // Saving dates it by code (S4): "Week of Dec 28?" and "January?".
    await save(a, null, [interview]);
    const sure = await changed(a, interview.id, { date: { place: 1, to: "confirm" } });
    expect(sure.lines[0]?.dates[0]).toEqual({ place: 1, on: "2026-12-28", until: "2027-01-03", span: "week", sure: true });
    const fixed = await changed(a, interview.id, { date: { place: 2, to: { on: "2027-01-09" } } });
    expect(fixed.lines[0]?.dates[1]).toEqual({ place: 2, on: "2027-01-09", until: null, span: "day", sure: true });
    expect((await changed(a, interview.id, { date: { place: 1, to: null } })).lines[0]?.dates.map((d) => d.place)).toEqual([2]);
    expect((await patch(a, interview.id, { date: { place: 1, to: "confirm" } })).statusCode).toBe(400);
  });

  // The app's generated client never sends null, so No date goes as "remove". Break: "remove" refused, or kept as a
  // date.
  it("removes a date sent as remove, as the app sends No date", async () => {
    const interview = line("Noah has an interview next week, then moves sometime next month");
    await save(a, null, [interview]);
    expect((await changed(a, interview.id, { date: { place: 2, to: "remove" } })).lines[0]?.dates.map((d) => d.place)).toEqual([1]);
  });

  // Tasks S3: "B can't patch A's line"; a deleted page's lines can't be changed; a friend of another account or in
  // Recently deleted can't be tagged. Break: B changing A's line, a hidden line changed, or someone else's friend tagged.
  it("changes only your own lines, with your own friends", async () => {
    const job = line("Priya got the Figma job");
    await save(a, null, [job]);
    const b = await signedUp("America/Los_Angeles");
    expect((await patch(b, job.id, { me: "you" })).statusCode).toBe(404);
    const bFriend = await friend(b, "Lena");
    expect((await patch(a, job.id, { tags: { add: [bFriend] } })).statusCode).toBe(400);
    await call(a, "DELETE", `/v1/friends/${noah}`);
    expect((await patch(a, job.id, { tags: { add: [noah] } })).statusCode).toBe(400);
    expect((await patch(a, job.id, { who: { said: "Sam", answer: priya } })).statusCode).toBe(400);
    await call(a, "DELETE", "/v1/notes/2026-12-21");
    expect((await patch(a, job.id, { me: "you" })).statusCode).toBe(404);
  });
});
