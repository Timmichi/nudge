import pg from "pg";
import { afterAll, beforeAll, beforeEach, describe, expect, it } from "vitest";
import { testAccounts, type TestAccounts } from "../support/accounts.js";
import { NOW, look, promised, sentWith } from "../support/look-ups.js";
import { promiseHelpers, type Signed } from "../support/promises.js";

// The chat's find_promises look-up (specs/010-nudge-agent/tools.md), on the real database. Expected answers from the spec, on
// Tuesday Dec 22 2026 at 10 AM in Los Angeles.
const pool = new pg.Pool({ connectionString: process.env.DATABASE_URL, max: 2 });
let accounts: TestAccounts;
const { call, signedUp, friend } = promiseHelpers(() => accounts);
let a: Signed;
let noah: string;
let priya: string;

interface Found {
  when?: object;
  counts: object;
  by: object[];
  of: number;
  promises: { ref: string; line: string; state: string; friends: string[] }[];
}
const find = async (who: Signed, asked: object = {}, sent = sentWith()) =>
  (await look(pool, who, "find_promises", { friends: [], when: "", states: [], kinds: [], words: "", count_by: "none", ...asked }, sent)) as Found;
const counts = (some: object) => ({ made: 0, kept: 0, calledOff: 0, broken: 0, theyCancelled: 0, open: 0, ...some });

beforeAll(async () => {
  accounts = await testAccounts(pool);
});
beforeEach(async () => {
  accounts.clock.now = NOW;
  a = await signedUp("America/Los_Angeles");
  noah = await friend(a, "Noah");
  priya = await friend(a, "Priya");
});
afterAll(async () => {
  await accounts.app.close();
  await pool.end();
});

describe("find_promises", () => {
  // Break: a promise that ran out counted as called off, or "Noah cancelled" held against you.
  it("counts each state, and lists the newest first as Coming up says them", async () => {
    await promised(pool, a, "2026-12-01", "Lunch", [[noah, "done"]]);
    await promised(pool, a, "2026-12-02", "Call", [[noah, "cancelled"]]);
    await promised(pool, a, "2026-12-03", "Run", [[noah, "missed"]]);
    await promised(pool, a, "2026-12-04", "Hike", [[noah, "expired"]]);
    await promised(pool, a, "2026-12-05", "Tea", [[noah, "friend_cancelled"]]);
    await promised(pool, a, "2026-12-26", "Dinner", [[noah, "open"]]);
    const found = await find(a, {}, sentWith(["Noah", noah]));
    expect(found.counts).toEqual({ made: 6, kept: 1, calledOff: 1, broken: 2, theyCancelled: 1, open: 1 });
    expect(found.promises.map((p) => p.state)).toEqual(["open", "they_cancelled", "broken", "broken", "called_off", "kept"]);
    expect(found.promises[0]).toEqual({ ref: "p1", day: "2026-12-26", time: "", line: "Dinner with Noah", countsAs: "meet_up", state: "open", friends: ["f1"] });
  });

  // Break: a promise with two friends counted twice, or Noah's part taken for Priya's.
  it("counts a promise with two friends once, and by the friend asked about", async () => {
    const theo = await friend(a, "Theo");
    await promised(pool, a, "2026-12-01", "Lunch", [[noah, "done"], [priya, "friend_cancelled"]]);
    await promised(pool, a, "2026-12-02", "Gym", [[theo, "done"]]);
    const sent = () => sentWith(["Noah", noah], ["Priya", priya], ["Theo", theo]);
    expect((await find(a)).counts).toEqual(counts({ made: 2, kept: 2 }));
    expect((await find(a, { friends: ["f2"] }, sent())).counts).toEqual(counts({ made: 1, theyCancelled: 1 }));
    expect((await find(a, { friends: ["f3"] }, sent())).promises.map((p) => [p.line, p.friends])).toEqual([["Gym with Theo", ["f3"]]]);
    // Break: "who cancelled" saying Priya did once, and 0 in all, because Noah's part was kept.
    const one = counts({ made: 1, theyCancelled: 1 });
    expect(await find(a, { count_by: "friend", states: ["they_cancelled"] }, sent())).toMatchObject({ counts: one, of: 1, by: [{ friend: "f2", name: "Priya", ...one }], promises: [{ state: "they_cancelled" }] });
  });

  // Break: the counts covering only the 20 listed, or "last month" on Dec 22 being anything but November.
  it("lists 20 and counts the whole range, by month, state and kind too", async () => {
    for (let i = 1; i <= 23; i++) await promised(pool, a, `2026-11-${String(i).padStart(2, "0")}`, "Run", [[noah, i === 1 ? "missed" : "done"]]);
    await promised(pool, a, "2026-12-01", "Call", [[noah, "done"]], { countsAs: "call" });
    await promised(pool, a, "2026-10-31", "Run", [[noah, "done"]]);
    const november = await find(a, { when: "last month" });
    expect(november).toMatchObject({ when: { from: "2026-11-01", to: "2026-11-30" }, counts: { made: 23, kept: 22, broken: 1 }, of: 23 });
    expect(november.promises).toHaveLength(20);
    expect((await find(a, { count_by: "month" })).by).toMatchObject([{ month: "2026-11", made: 23 }, { month: "2026-12", made: 1 }, { month: "2026-10", made: 1 }].sort((x, y) => y.made - x.made));
    expect((await find(a, { count_by: "state" })).by).toMatchObject([{ state: "kept", made: 24 }, { state: "broken", made: 1 }]);
    expect((await find(a, { count_by: "kind", kinds: ["call"] })).by).toMatchObject([{ kind: "call", made: 1 }]);
  });

  // specs/022-ways-to-catch-up: Nudge's AI has no Pray for them to ask for, so Think of them finds both (from
  // /code-review). Break: a promise you counted as Pray for them missing from what you thought of.
  it("finds Pray for them with Think of them", async () => {
    await promised(pool, a, "2026-12-01", "Evening prayer", [[noah, "done"]], { countsAs: "pray_for_them" });
    await promised(pool, a, "2026-12-02", "Call", [[noah, "done"]], { countsAs: "call" });
    const found = await find(a, { count_by: "kind", kinds: ["think_of_them"] });
    expect(found.by).toMatchObject([{ kind: "pray_for_them", made: 1 }]);
    // "for", as with Help: "Evening prayer with Noah" would be praying together.
    expect(found.promises.map((p) => p.line)).toEqual(["Evening prayer for Noah"]);
  });

  // Break: a word that must be typed as the title has it, or a friend's name (never in a title) finding nothing.
  it("finds by words in the title, and moved ones", async () => {
    await promised(pool, a, "2026-12-01", "Birthday dinners", [[noah, "done"]]);
    await promised(pool, a, "2026-12-02", "Run", [[noah, "done"]], { moved: true });
    expect((await find(a, { friends: ["f1"], words: "dinner with Noah" }, sentWith(["Noah", noah]))).of).toBe(1);
    expect((await find(a, { words: "RU" })).of).toBe(1);
    // Break: "run" counting Brunch, or a "(" searched for ending the look-up in an error.
    await promised(pool, a, "2026-12-03", "Brunch (late)", [[noah, "done"]]);
    expect((await find(a, { words: "run" })).promises.map((p) => p.line)).toEqual(["Run with Noah"]);
    expect((await find(a, { words: "(late" })).of).toBe(1);
    expect((await find(a, { states: ["moved"] })).promises.map((p) => p.line)).toEqual(["Run with Noah"]);
  });
});

describe("what never comes back", () => {
  // Break: a query that forgets whose rows they are.
  it("gives B none of A's, even with A's friend named", async () => {
    await promised(pool, a, "2026-12-26", "Dinner", [[noah, "open"]]);
    const b = await signedUp("America/Los_Angeles");
    expect((await find(b)).of).toBe(0);
    expect(await find(b, { friends: ["f1"], count_by: "friend" }, sentWith(["Noah", noah]))).toMatchObject({ of: 0, by: [] });
  });

  // Break: a promise in Recently deleted, or with a friend who is, counted as still made.
  it("leaves out what's in Recently deleted", async () => {
    const dinner = await promised(pool, a, "2026-12-26", "Dinner", [[noah, "open"]]);
    await promised(pool, a, "2026-12-27", "Lunch", [[priya, "open"]]);
    expect((await call(a, "DELETE", `/v1/bubbles/${dinner}`)).statusCode).toBeLessThan(300);
    expect((await call(a, "DELETE", `/v1/friends/${priya}`)).statusCode).toBeLessThan(300);
    expect(await find(a, { count_by: "friend" })).toMatchObject({ of: 0, by: [] });
  });

  // Break: a phone number in a title, or a promise's details or place, sent to Anthropic.
  it("masks numbers, and never sends details or the place", async () => {
    const id = await promised(pool, a, "2026-12-26", "Call 415-555-0142", [[noah, "open"]]);
    await pool.query("update bubbles set details = 'gate code 4411', place = '12 Oak Street' where id = $1", [id]);
    const said = JSON.stringify(await find(a));
    expect(said).toContain("[phone 1]");
    expect(said).not.toMatch(/0142|4411|Oak/);
  });
});
