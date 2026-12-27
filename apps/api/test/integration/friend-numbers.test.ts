import pg from "pg";
import { afterAll, beforeAll, beforeEach, describe, expect, it } from "vitest";
import { testAccounts, type TestAccounts } from "../support/accounts.js";
import { NOW, look, promised, sentWith } from "../support/look-ups.js";
import { promiseHelpers, type Signed } from "../support/promises.js";

// The chat's friend_numbers look-up (specs/010-nudge-agent/tools.md), on the real database. Expected answers from the
// spec, on Tuesday Dec 22 2026 at 10 AM in Los Angeles; the counting itself is rules/friend-numbers.test.ts.
const pool = new pg.Pool({ connectionString: process.env.DATABASE_URL, max: 2 });
let accounts: TestAccounts;
const { call, signedUp, friend } = promiseHelpers(() => accounts);
let a: Signed;

interface Found {
  since: string;
  of: number;
  friends: Record<string, unknown>[];
  byPronouns?: object;
}
const numbers = async (who: Signed, asked: object = {}, sent = sentWith()) =>
  (await look(pool, who, "friend_numbers", { friends: [], pronouns: [], days: 90, sort: "most_done", most: 10, count_by: "none", ...asked }, sent)) as Found;

beforeAll(async () => {
  accounts = await testAccounts(pool);
});
beforeEach(async () => {
  accounts.clock.now = NOW;
  a = await signedUp("America/Los_Angeles");
});
afterAll(async () => {
  await accounts.app.close();
  await pool.end();
});

describe("friend_numbers", () => {
  // Break: a nudge or catch-up you did left out, or a promise with two friends giving one the other's state.
  it("counts everything done with each friend, and their own part of a promise", async () => {
    const noah = await friend(a, "Noah");
    const priya = await friend(a, "Priya");
    await promised(pool, a, "2026-12-01", "Lunch", [[noah, "done"], [priya, "friend_cancelled"]]);
    await promised(pool, a, "2026-12-05", "Text Noah", [[noah, "done"]], { kind: "nudge", countsAs: "text", nudgeType: "rhythm" });
    // The database stamps them with its own clock, not the test's. Noah was due Dec 19: three days late is Far away, and with the lunch and the text on time that's 2 of 3.
    // Priya's cancelled lunch counts in neither; her due day, Dec 15, was missed.
    await pool.query("update friends set created_at = '2026-12-01T18:00:00Z' where user_id = $1", [a.id]);
    const found = await numbers(a, {}, sentWith(["Priya", priya]));
    expect(found).toMatchObject({ since: "2026-09-24", of: 2 });
    expect(found.friends).toMatchObject([
      { friend: "f2", name: "Noah", rhythm: "every 2 weeks", lastDid: "2026-12-05", lastDidDaysAgo: 17, lastMetUp: "2026-12-01", lastMetUpDaysAgo: 21, done: 2, metUp: 1, promises: { made: 1, kept: 1 }, tag: "Far away", onTime: { good: 2, of: 3 }, onBreak: false },
      { friend: "f1", name: "Priya", lastDid: null, lastDidDaysAgo: null, done: 0, promises: { made: 1, theyCancelled: 1 }, onTime: { good: 0, of: 1 } },
    ]);
    expect((await numbers(a, { friends: ["f1"] }, sentWith(["Priya", priya]))).friends.map((f) => f.name)).toEqual(["Priya"]);
    expect((await numbers(a, { most: 1 })).friends).toHaveLength(1);
  });

  // specs/008-stars-streak "On time, last 90 days": one number a friend. Break: the chat counting its own way, or only over the
  // days asked about, so it says one thing and the friend's page another.
  it("has the tag and the on time number of the friend's page, whatever days are asked about", async () => {
    const leo = await friend(a, "Leo");
    await promised(pool, a, "2026-10-10", "Call Leo", [[leo, "done"]], { countsAs: "call" });
    await promised(pool, a, "2026-12-15", "Text Leo", [[leo, "done"]], { countsAs: "text" });
    await promised(pool, a, "2026-12-20", "Lunch", [[leo, "open"]]);
    await pool.query("update friends set created_at = '2026-10-01T18:00:00Z' where id = $1", [leo]);
    const found = await numbers(a, { days: 7, sort: "on_time" });
    // Ten weeks with nothing after Oct 10: one due day missed. Dec 20's lunch is 2 days late: Drifting.
    expect(found).toMatchObject({ since: "2026-12-16", onTimeSince: "2026-09-24", friends: [{ tag: "Drifting", onTime: { good: 2, of: 4 } }] });
    const page = (await call(a, "GET", `/v1/friends/${leo}`)).json<{ onTime: object; standing: { tag: string } }>();
    expect([page.standing.tag, page.onTime]).toEqual(["drifting", found.friends[0]?.onTime]);
  });

  // The spec's own example. Break: only the listed friends counted, a guess for a friend with none set, or a friend's
  // pronouns sent on their row.
  it("counts by pronouns over everyone, and filters by them, never saying a friend's own", async () => {
    const set = [...Array<string>(9).fill("she"), ...Array<string>(7).fill("he"), "they", "they", ...Array<null>(5).fill(null)];
    for (const [i, pronouns] of set.entries()) await pool.query("update friends set pronouns = $2 where id = $1", [await friend(a, `Friend${String(i)}`), pronouns]);
    const all = await numbers(a, { count_by: "pronouns", most: 3 });
    expect(all.byPronouns).toEqual({ she: 9, he: 7, they: 2, notSet: 5 });
    expect(all.friends).toHaveLength(3);
    const he = await numbers(a, { pronouns: ["he"], most: 20 });
    expect(he.of).toBe(7);
    expect(he.friends.map((f) => f.name).sort()).toEqual(["Friend10", "Friend11", "Friend12", "Friend13", "Friend14", "Friend15", "Friend9"]);
    expect(JSON.stringify(he)).not.toMatch(/pronoun/i);
    expect((await numbers(a, { pronouns: ["not_set"] })).of).toBe(5);
  });
});

describe("what never comes back", () => {
  // Break: a query that forgets whose friends or rows they are.
  it("gives B none of A's, even with A's friend named", async () => {
    const noah = await friend(a, "Noah");
    await promised(pool, a, "2026-12-01", "Lunch", [[noah, "done"]]);
    const b = await signedUp("America/Los_Angeles");
    expect(await numbers(b, { count_by: "pronouns" })).toMatchObject({ of: 0, friends: [], byPronouns: { she: 0, he: 0, they: 0, notSet: 0 } });
    expect((await numbers(b, { friends: ["f1"] }, sentWith(["Noah", noah]))).of).toBe(0);
  });

  // Break: a friend or a promise in Recently deleted still counted.
  it("leaves out what's in Recently deleted", async () => {
    const noah = await friend(a, "Noah");
    const priya = await friend(a, "Priya");
    const lunch = await promised(pool, a, "2026-12-01", "Lunch", [[noah, "done"]]);
    await pool.query("update bubbles set deleted_at = now() where id = $1", [lunch]);
    expect((await call(a, "DELETE", `/v1/friends/${priya}`)).statusCode).toBeLessThan(300);
    expect(await numbers(a)).toMatchObject({ of: 1, friends: [{ name: "Noah", done: 0, lastDid: null, promises: { made: 0 } }] });
  });

  // Break: a number saved in a name, a birthday or the phone's contact id sent to Anthropic.
  it("masks numbers in names, and never sends birthdays, contacts or pip history", async () => {
    const id = await friend(a, "Sam 415-555-0142");
    await pool.query("update friends set birthday_month = 3, birthday_day = 9, contact_id = 'CONTACT-1' where id = $1", [id]);
    const found = await numbers(a);
    expect(Object.keys(found.friends[0] ?? {}).sort()).toEqual(["done", "friend", "lastDid", "lastDidDaysAgo", "lastMetUp", "lastMetUpDaysAgo", "metUp", "name", "onBreak", "onTime", "promises", "rhythm", "tag"]);
    expect(JSON.stringify(found)).not.toMatch(/0142|CONTACT/);
  });
});
