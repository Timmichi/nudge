import { randomUUID } from "node:crypto";
import pg from "pg";
import { afterAll, beforeAll, beforeEach, describe, expect, it } from "vitest";
import { testAccounts, type TestAccounts } from "../support/accounts.js";
import { promiseHelpers, type Signed } from "../support/promises.js";

// Changing a repeating reminder (specs/016-repeats, 7), on the real database: the rule changes, and with it today's
// reminder if it's still open and every later one. Expected answers from the spec, from Mon Dec 14 2026 at 10 AM in New
// York.
const pool = new pg.Pool({ connectionString: process.env.DATABASE_URL, max: 4 });
let accounts: TestAccounts;
const at = (iso: string) => {
  accounts.clock.now = new Date(iso);
};
const { call, friend, signedUp } = promiseHelpers(() => accounts);

beforeAll(async () => {
  accounts = await testAccounts(pool);
});
beforeEach(() => {
  at("2026-12-14T15:00:00Z");
});
afterAll(async () => {
  await accounts.app.close();
  await pool.end();
});

const startsOn = "2026-12-14";
interface Answer {
  regular: { id: string; words: string; time: string | null; next: string | null; repeat: { startsOn: string } };
  dates: string[];
}
// "Take vitamins" every day at 11 AM unless it says otherwise: its id.
const repeats = async (who: Signed, body: Record<string, unknown> = {}): Promise<string> => {
  const sent = { actionId: randomUUID(), makes: "reminder", friendIds: [], text: "Take vitamins", time: "11:00", repeat: { every: "day", startsOn }, ...body };
  return (await call(who, "POST", "/v1/regulars", sent)).json<Answer>().regular.id;
};
const change = (who: Signed, id: string, body: object) => call(who, "PATCH", `/v1/regulars/${id}`, body);
const changed = async (who: Signed, id: string, body: object): Promise<Answer> => {
  const answered = await change(who, id, body);
  expect(answered.statusCode).toBe(200);
  return answered.json<Answer>();
};
const answer = async (who: Signed, id: string, to: string, day?: string) => {
  expect((await call(who, "POST", `/v1/reminders/${id}/${to}`, { actionId: randomUUID(), day })).statusCode).toBe(200);
};

// Every reminder there is, not in Recently deleted: "14 Take vitamins 11:00", with its unsent pings, and "done".
interface Row {
  id: string;
  line: string;
}
const rows = async (who: Signed): Promise<Row[]> =>
  (
    await pool.query<Row>(
      `select r.id, concat_ws(' ', to_char(r.day, 'FMDD'), r.what,
         (select string_agg(case when p.day <> r.day then to_char(p.day, 'FMDD') || ' ' else '' end || to_char(p.time, 'HH24:MI'), ', ' order by p.day, p.time)
          from reminder_pings p where p.reminder_id = r.id and p.sent_at is null),
         case when r.done_at is not null then 'done' end) as line
       from reminders r where r.user_id = $1 and r.deleted_at is null order by r.day`,
      [who.id],
    )
  ).rows;
const lines = async (who: Signed) => (await rows(who)).map((row) => row.line);
const idOf = async (who: Signed, day: number): Promise<string> => {
  const row = (await rows(who)).find(({ line }) => line.startsWith(`${String(day)} `));
  if (row === undefined) throw new Error(`no reminder on ${String(day)}`);
  return row.id;
};

describe("PATCH /v1/regulars/:id", () => {
  // "Changing a repeating reminder changes the rule, so today's reminder if it's still open and every later one, with no
  // question; finished ones keep what they said." Break: only the dates not made yet changing, or a done one rewritten.
  it("changes today's open one and every later one, never a finished one", async () => {
    const a = await signedUp("America/New_York");
    const id = await repeats(a);
    await answer(a, await idOf(a, 14), "done");
    at("2026-12-15T15:00:00Z");
    const answered = await changed(a, id, { text: "Take iron", time: "20:00" });
    expect(answered.regular).toMatchObject({ time: "20:00", words: "Every day", next: "2026-12-15" });
    expect(await lines(a)).toEqual([
      "14 Take vitamins 11:00 done",
      ...[15, 16, 17, 18, 19, 20, 21, 22].map((day) => `${String(day)} Take iron 20:00`),
    ]);
    // Sent again because its answer never came: the same reminders.
    expect((await changed(a, id, { text: "Take iron", time: "20:00" })).dates).toHaveLength(8);
    expect(await lines(a)).toHaveLength(9);
    // A time already gone by: today's stays, still to do, and pings from tomorrow.
    await changed(a, id, { time: "09:00" });
    expect((await lines(a)).slice(1, 3)).toEqual(["15 Take iron", "16 Take iron 09:00"]);
    // No time: no pings.
    expect((await changed(a, id, { remove: ["time"] })).regular.time).toBeNull();
    expect((await lines(a))[2]).toBe("16 Take iron");
  });

  // "A new repeat remakes the dates." Every day to Thursdays, on a Monday: today's goes too. Then to weekdays at 9 AM, at
  // 10 AM: today has none yet and its ping has passed, so it starts tomorrow. Break: old dates left beside the new ones.
  it("remakes the dates for a new repeat", async () => {
    const a = await signedUp("America/New_York");
    const id = await repeats(a);
    const thursdays = await changed(a, id, { repeat: { every: "week", weekdays: [4], startsOn } });
    expect(thursdays).toMatchObject({ regular: { words: "Every Thu", next: "2026-12-17" }, dates: ["2026-12-17"] });
    expect(await lines(a)).toEqual(["17 Take vitamins 11:00"]);
    const weekdays = await changed(a, id, { time: "09:00", repeat: { every: "week", weekdays: [1, 2, 3, 4, 5], startsOn } });
    expect(weekdays.regular).toMatchObject({ words: "Weekdays", next: "2026-12-15", repeat: { startsOn: "2026-12-15" } });
    expect(await lines(a)).toEqual([15, 16, 17, 18, 21].map((day) => `${String(day)} Take vitamins 09:00`));
    expect((await changed(a, id, { repeat: { every: "day", startsOn: "2026-12-15", endsOn: "2026-12-16" } })).dates).toEqual(["2026-12-15", "2026-12-16"]);
    expect(await lines(a)).toHaveLength(2);
  });

  // "A date you moved by itself keeps its day and takes the other changes", unless the new repeat has a date that day;
  // one deleted with "Just today's" stays deleted. Break: a moved one jumping back or doubled, a deleted one back.
  it("keeps a moved date's day and leaves a deleted one deleted", async () => {
    const a = await signedUp("America/New_York");
    const id = await repeats(a, { repeat: { every: "week", weekdays: [1, 4], startsOn } });
    await answer(a, await idOf(a, 17), "new-day", "2026-12-18");
    expect((await call(a, "DELETE", `/v1/reminders/${await idOf(a, 14)}`)).statusCode).toBe(204);
    await changed(a, id, { text: "Take iron", time: "20:00" });
    expect(await lines(a)).toEqual(["18 Take iron 20:00", "21 Take iron 20:00"]);
    await changed(a, id, { repeat: { every: "day", startsOn } });
    expect(await lines(a)).toEqual([15, 16, 17, 18, 19, 20, 21].map((day) => `${String(day)} Take iron 20:00`));
  });

  // Who it's for, in the words of docs/copy.md ("Read bible with Rachel"). Break: a change to the words clearing the friend, or the friend changing only the dates to come.
  it("changes who it's for", async () => {
    const a = await signedUp("America/New_York");
    const sam = await friend(a, "Sam");
    const id = await repeats(a, { text: "Read bible", repeat: { every: "week", weekdays: [1], startsOn } });
    const first = async () => (await call(a, "GET", "/v1/today")).json<{ reminders: { sentence: string }[] }>().reminders[0]?.sentence;
    await changed(a, id, { friendIds: [sam] });
    expect(await first()).toBe("Read bible with Sam");
    await changed(a, id, { text: "Dinner" });
    expect(await first()).toBe("Dinner with Sam");
    await changed(a, id, { friendIds: [] });
    expect(await first()).toBe("Dinner");
  });

  // Two accounts, and what can't be saved. Break: B changing A's repeat or using A's friend, or a refused change half made.
  it("refuses what isn't yours and what has no date", async () => {
    const [a, b] = [await signedUp("America/New_York"), await signedUp("America/New_York")];
    const id = await repeats(a);
    const before = await lines(a);
    expect((await change(b, id, { text: "Mine" })).statusCode).toBe(404);
    expect((await change(a, "nope", { text: "Mine" })).statusCode).toBe(404);
    expect((await change(a, id, { friendIds: [await friend(b, "Robin")] })).statusCode).toBe(404);
    const refused = async (body: object) => (await change(a, id, body)).json<{ error: string }>().error;
    expect(await refused({ text: "Late", repeat: { every: "day", startsOn: "2026-12-13" } })).toBe("past_day");
    expect(await refused({ text: "Late", repeat: { every: "day", startsOn: "2026-12-16", endsOn: "2026-12-15" } })).toBe("bad_request");
    expect(await refused({ time: "09:00", remove: ["time"] })).toBe("bad_request");
    expect(await lines(a)).toEqual(before);
  });
});
