import { randomUUID } from "node:crypto";
import pg from "pg";
import { afterAll, beforeAll, beforeEach, describe, expect, it } from "vitest";
import { testAccounts, type TestAccounts } from "../support/accounts.js";
import { promiseHelpers, type Signed } from "../support/promises.js";

// A friend's "Nudges about Sam a day" and birthday nudges switch (specs/006-nudges, 7, "Birthday" and 5e). Expected
// from the spec: 1, 2 or 3 a day, 1 by default; birthday nudges on by default; off hides their open birthday nudges
// (still open, needing no answer); on again before the birthday brings them back; once the birthday has passed while
// off, they end not_needed.
const pool = new pg.Pool({ connectionString: process.env.DATABASE_URL, max: 2 });
let accounts: TestAccounts;
const { call, signedUp, friend } = promiseHelpers(() => accounts);

// Los Angeles (UTC-8). Thursday 10 December 2026, 10 am there. Sam's birthday is Saturday Dec 12.
const la = (local: string) => new Date(new Date(`${local}Z`).getTime() + 8 * 3600_000);
let a: Signed;
let sam: string;

const change = (body: object) => call(a, "PATCH", `/v1/friends/${sam}`, body);
// Sam's open nudge from Nudge, shown from `day`, with its key.
async function nudge(type: "birthday" | "just_in_time", day: string, key: string | null): Promise<string> {
  const made = await pool.query<{ id: string }>(
    "insert into bubbles (kind, nudge_type, text, counts_as, day, written_by) values ('nudge', $1, 'Plan something special', 'think_of_them', $2, 'nudge') returning id",
    [type, day],
  );
  const id = made.rows[0]?.id ?? "";
  await pool.query("insert into bubble_members (bubble_id, user_id, friend_id, nudge_key) values ($1, $2, $3, $4)", [
    id,
    a.id,
    sam,
    key,
  ]);
  return id;
}
const onToday = async (): Promise<string[]> =>
  (await call(a, "GET", "/v1/today")).json<{ days: { bubbles: { id: string }[] }[] }>().days[0]?.bubbles.map((b) => b.id) ??
  [];
const stateOf = async (id: string): Promise<string | undefined> =>
  (await pool.query<{ state: string }>("select state from bubble_members where bubble_id = $1", [id])).rows[0]?.state;

beforeAll(async () => {
  accounts = await testAccounts(pool);
});

beforeEach(async () => {
  accounts.clock.now = la("2026-12-10T10:00:00");
  a = await signedUp("America/Los_Angeles");
  sam = await friend(a, "Sam");
  await change({ birthday: { month: 12, day: 12 } });
});

afterAll(async () => {
  await accounts.app.close();
  await pool.end();
});

describe("a friend's nudge settings", () => {
  // Break: either field not read back, not saved, or a value outside 1 to 3 accepted.
  it("starts at 1 a day with birthday nudges on, and saves 1 to 3 and the switch", async () => {
    expect((await call(a, "GET", `/v1/friends/${sam}`)).json()).toMatchObject({ nudgesADay: 1, birthdayNudges: true });
    const changed = await change({ nudgesADay: 3, birthdayNudges: false });
    expect(changed.json()).toMatchObject({ nudgesADay: 3, birthdayNudges: false });
    expect((await call(a, "GET", `/v1/friends/${sam}`)).json()).toMatchObject({ nudgesADay: 3, birthdayNudges: false });
    expect((await change({ nudgesADay: 4 })).statusCode).toBe(400);
    expect((await change({ nudgesADay: 0 })).statusCode).toBe(400);
  });
});

describe("switching birthday nudges off and on", () => {
  // Spec 5e: off hides an open birthday nudge, never ends it; on again before the day, it's back. Break: the switch
  // not hiding it, hiding Sam's other nudges too, letting a hidden one be answered, or ending it at once.
  it("hides Sam's open birthday nudge, and brings it back before the birthday", async () => {
    const plan = await nudge("birthday", "2026-12-10", `birthday:${sam}:2026:before`); // today: an earlier day's waits in the check-in (F7)
    const offer = await nudge("just_in_time", "2026-12-10", null);
    await change({ birthdayNudges: false });
    expect(await onToday()).toEqual([offer]);
    expect(await stateOf(plan)).toBe("open");
    expect((await call(a, "POST", `/v1/bubbles/${plan}/skip`, { actionId: randomUUID() })).json()).toEqual({
      error: "not_open",
    });
    await change({ birthdayNudges: true });
    expect(await onToday()).toEqual([plan, offer]);
  });

  // Spec 5e: on again once the birthday has passed, they end not_needed. Break: a birthday nudge coming back after the
  // birthday it was for.
  it("ends one whose birthday passed while off", async () => {
    const plan = await nudge("birthday", "2026-12-05", `birthday:${sam}:2026:before`);
    await change({ birthdayNudges: false });
    accounts.clock.now = la("2026-12-13T10:00:00");
    await change({ birthdayNudges: true });
    expect(await onToday()).toEqual([]);
    expect(await stateOf(plan)).toBe("not_needed");
  });

  // Spec 5e: "and so do all of them when the friend has no birthday any more". Break: a nudge for a birthday Sam no
  // longer has coming back.
  // A staging sample has no key; it ends too. Break: one of them back for a birthday Sam no longer has.
  it("ends them all when the birthday was removed while off", async () => {
    const plan = await nudge("birthday", "2026-12-05", `birthday:${sam}:2026:before`);
    const sample = await nudge("birthday", "2026-12-10", null);
    await change({ birthdayNudges: false });
    await change({ removeBirthday: true });
    await change({ birthdayNudges: true });
    expect(await onToday()).toEqual([]);
    expect([await stateOf(plan), await stateOf(sample)]).toEqual(["not_needed", "not_needed"]);
  });
});

// Sam's birthday nudges: their days and states.
const birthdayNudgesOf = async (): Promise<{ key: string; day: string; state: string; text: string }[]> =>
  (
    await pool.query<{ key: string; day: string; state: string; text: string }>(
      `select p.nudge_key as key, b.day::text as day, p.state, b.text from bubble_members p join bubbles b on b.id = p.bubble_id
       where p.friend_id = $1 and b.nudge_type = 'birthday' order by p.nudge_key`,
      [sam],
    )
  ).rows.map(({ key, day, state, text }) => ({ key: key.replace(sam, "sam"), day, state, text }));

describe("changing a birthday", () => {
  // Spec: "Changing a birthday re-dates that year's open birthday nudges"; one whose new day has passed ends
  // not_needed; a later change giving it a day still to come re-dates that same row and reopens it. Break: a nudge
  // left on the old date, kept after its day passed, or a second row made instead of reopening.
  it("moves the week-before nudge with it, ends it once its day has passed, and reopens it", async () => {
    await nudge("birthday", "2026-12-05", `birthday:${sam}:2026:before`);
    await change({ birthday: { month: 12, day: 20 } });
    expect(await birthdayNudgesOf()).toEqual([
      { key: "birthday:sam:2026:before", day: "2026-12-13", state: "open", text: "Plan something special" },
    ]);
    // Tomorrow: under 2 days away, too late to plan (5c).
    await change({ birthday: { month: 12, day: 11 } });
    expect((await birthdayNudgesOf())[0]?.state).toBe("not_needed");
    await change({ birthday: { month: 12, day: 25 } });
    expect(await birthdayNudgesOf()).toEqual([
      { key: "birthday:sam:2026:before", day: "2026-12-18", state: "open", text: "Plan something special" },
    ]);
  });

  // Spec: "Clearing a birthday … ends that open birthday nudge (not_needed)". Break: a nudge for a birthday Sam no
  // longer has.
  it("ends the open one when the birthday is cleared", async () => {
    await nudge("birthday", "2026-12-05", `birthday:${sam}:2026:before`);
    await change({ removeBirthday: true });
    expect((await birthdayNudgesOf())[0]?.state).toBe("not_needed");
    expect(await onToday()).toEqual([]);
  });

  // A birthday moved across New Year: the row for next January's birthday isn't for the birthday now coming. Break: it
  // re-dated to a year away (Dec 7 2027), off Today, with nothing for this month's birthday.
  it("ends one for a birthday that's no longer the next", async () => {
    await change({ birthday: { month: 1, day: 3 } });
    await nudge("birthday", "2026-12-27", `birthday:${sam}:2027:before`);
    await change({ birthday: { month: 12, day: 14 } });
    expect(await birthdayNudgesOf()).toEqual([
      { key: "birthday:sam:2027:before", day: "2026-12-27", state: "not_needed", text: "Plan something special" },
    ]);
  });

  // Only the date moves a nudge: the year only says how old they turn. Break: a week-before nudge made late (5c)
  // moved off the day it was made.
  it("moves nothing when only the year changes", async () => {
    await nudge("birthday", "2026-12-08", `birthday:${sam}:2026:before`);
    await change({ birthday: { month: 12, day: 12, year: 1996 } });
    expect((await birthdayNudgesOf())[0]).toMatchObject({ day: "2026-12-08", state: "open" });
  });
});

describe("a birthday saved on the day", () => {
  // Spec: "Saving a birthday that falls today … makes that day's 'Text happy birthday' at once". Break: nothing until
  // next year, because tonight's run has already prepared today; or one made twice.
  it("makes today's birthday nudge at once, and only once", async () => {
    await change({ birthday: { month: 12, day: 10 } });
    await change({ birthday: { month: 12, day: 10, year: 1996 } });
    expect(await birthdayNudgesOf()).toEqual([
      { key: "birthday:sam:2026:day", day: "2026-12-10", state: "open", text: "Text happy birthday" },
    ]);
    expect(await onToday()).toHaveLength(1);
  });

  // The same for a friend added with today's birthday. Break: adding skipping the rule.
  it("makes one for a friend added today with today's birthday", async () => {
    const added = await call(a, "POST", "/v1/friends", { firstName: "Priya", birthday: { month: 12, day: 10 } });
    const priya = added.json<{ id: string }>().id;
    const made = await pool.query("select 1 from bubble_members where friend_id = $1 and nudge_key like 'birthday:%:day'", [
      priya,
    ]);
    expect(made.rowCount).toBe(1);
  });

  // Spec: "or on a coming day already prepared". Break: a birthday tomorrow saved after tomorrow's nudges were made
  // getting none.
  it("makes it for a coming day already prepared, on its own day", async () => {
    await pool.query("update users set nudges_made_for = '2026-12-11' where id = $1", [a.id]);
    await change({ birthday: { month: 12, day: 11 } });
    expect(await birthdayNudgesOf()).toEqual([
      { key: "birthday:sam:2026:day", day: "2026-12-11", state: "open", text: "Text happy birthday" },
    ]);
    expect(await onToday()).toEqual([]);
  });

  // Spec: "switching birthday nudges on, or a break ending, does the same". Break: the night skipped Sam that day, so
  // switching on or ending the break on his birthday brings no nudge at all.
  it("makes it when the switch goes on, or a break ends, on the day", async () => {
    await change({ birthdayNudges: false });
    await change({ birthday: { month: 12, day: 10 } });
    await change({ birthdayNudges: true });
    expect((await birthdayNudgesOf()).map((n) => n.key)).toEqual(["birthday:sam:2026:day"]);

    const priya = (await call(a, "POST", "/v1/friends", { firstName: "Priya" })).json<{ id: string }>().id;
    await call(a, "PUT", `/v1/friends/${priya}/break`, {});
    await call(a, "PATCH", `/v1/friends/${priya}`, { birthday: { month: 12, day: 10 } });
    const keys = async () =>
      (await pool.query("select 1 from bubble_members where friend_id = $1 and nudge_key like 'birthday:%'", [priya])).rowCount;
    expect(await keys()).toBe(0);
    await call(a, "DELETE", `/v1/friends/${priya}/break`);
    expect(await keys()).toBe(1);
  });

  // "None … with birthday nudges off" (One set of rules). Break: the switch ignored when saving a birthday.
  it("makes none with birthday nudges off", async () => {
    await change({ birthdayNudges: false });
    await change({ birthday: { month: 12, day: 10 } });
    expect(await birthdayNudgesOf()).toEqual([]);
  });
});
