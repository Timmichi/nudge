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
  regular: { id: string; friendIds: string[]; words: string; time: string | null; next: string | null; repeat: { startsOn: string } };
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
  // "One you moved by itself keeps its day." Break: every day up to it worked out, which blocks the server for seconds.
  it("answers in time with one moved thousands of years ahead", async () => {
    const a = await signedUp("America/New_York");
    const id = await repeats(a, { repeat: { every: "week", weekdays: [2, 4], startsOn } });
    const moved = await idOf(a, 17);
    await answer(a, moved, "new-day", "9998-12-30");
    await changed(a, id, { repeat: { every: "day", startsOn } });
    expect((await rows(a)).at(-1)?.id).toBe(moved);
  });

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
    expect(weekdays.regular).toMatchObject({ words: "Weekdays", next: "2026-12-15", repeat: { startsOn } });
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

  // Monday's moved to Wednesday; on Tuesday at 3 PM, after that day's time, Tuesdays are added. Break: the moved one
  // deleted because its own Monday has gone by.
  it("keeps one you moved when its own date has gone by", async () => {
    const a = await signedUp("America/New_York");
    const id = await repeats(a, { repeat: { every: "week", weekdays: [1], startsOn } });
    const moved = await idOf(a, 14);
    await answer(a, moved, "new-day", "2026-12-16");
    at("2026-12-15T20:00:00Z");
    await changed(a, id, { repeat: { every: "week", weekdays: [1, 2], startsOn } });
    expect(await lines(a)).toEqual([16, 21, 22].map((day) => `${String(day)} Take vitamins 11:00`));
    expect(await idOf(a, 16)).toBe(moved);
  });

  // Monday's moved to today, a Tuesday, then every day. Break: today's gone after its time, or a second one today, open
  // or beside the one you finished ("Done is done").
  it.each([
    { name: "still open after its time", done: false, now: "2026-12-15T20:00:00Z", today: "15 Take vitamins 11:00" },
    { name: "done before its time", done: true, now: "2026-12-15T15:00:00Z", today: "15 Take vitamins 11:00 done" },
  ])("has one reminder today when you moved it here: $name", async ({ done, now, today }) => {
    const a = await signedUp("America/New_York");
    const id = await repeats(a, { repeat: { every: "week", weekdays: [1], startsOn } });
    const moved = await idOf(a, 14);
    await answer(a, moved, "new-day", "2026-12-15");
    at(now);
    if (done) await answer(a, moved, "done");
    await changed(a, id, { repeat: { every: "day", startsOn } });
    expect(await lines(a)).toEqual([today, ...[16, 17, 18, 19, 20, 21, 22].map((day) => `${String(day)} Take vitamins 11:00`)]);
    expect(await idOf(a, 15)).toBe(moved);
  });

  // Tuesdays and Thursdays: the 15th's moved to the 19th and deleted, the 17th's moved there too, the first one restored.
  // Break: both taking the 19th as their date, which the database refuses (a 500).
  it("changes to every day with two moved onto one day", async () => {
    const a = await signedUp("America/New_York");
    const id = await repeats(a, { repeat: { every: "week", weekdays: [2, 4], startsOn } });
    const first = await idOf(a, 15);
    await answer(a, first, "new-day", "2026-12-19");
    expect((await call(a, "DELETE", `/v1/reminders/${first}`)).statusCode).toBe(204);
    await answer(a, await idOf(a, 17), "new-day", "2026-12-19");
    expect((await call(a, "POST", `/v1/reminders/${first}/restore`)).statusCode).toBe(200);
    await changed(a, id, { repeat: { every: "day", startsOn } });
    // The first is now the 19th's, so the 15th has its own again; the second is still the 17th's, moved.
    expect(await lines(a)).toEqual([14, 15, 16, 18, 19, 19, 20, 21].map((day) => `${String(day)} Take vitamins 11:00`));
  });

  // Monday's moved to Wednesday; at 3 PM on Monday, after its time, every day. "Saved after today's last ping starts on
  // its next date." Break: Monday's made again, with no ping.
  it("doesn't make today's again after its time when you moved it away", async () => {
    const a = await signedUp("America/New_York");
    const id = await repeats(a, { repeat: { every: "week", weekdays: [1], startsOn } });
    await answer(a, await idOf(a, 14), "new-day", "2026-12-16");
    at("2026-12-14T20:00:00Z");
    await changed(a, id, { repeat: { every: "day", startsOn } });
    expect(await lines(a)).toEqual([15, 16, 17, 18, 19, 20, 21].map((day) => `${String(day)} Take vitamins 11:00`));
  });

  // Break: a moved one still pinging after the repeat's new end.
  it("lets a moved one go when the repeat now ends before it", async () => {
    const a = await signedUp("America/New_York");
    const id = await repeats(a, { repeat: { every: "week", weekdays: [1, 4], startsOn } });
    await answer(a, await idOf(a, 17), "new-day", "2026-12-18");
    await changed(a, id, { repeat: { every: "week", weekdays: [1, 4], startsOn, endsOn: "2026-12-16" } });
    expect(await lines(a)).toEqual(["14 Take vitamins 11:00"]);
  });

  // Tuesdays since Dec 8, changed on Monday the 14th to weekdays at 9 AM, an hour late for that day; the answer is lost,
  // so the phone sends it again. Break: the second one refused, or the dates made twice.
  it("answers a new repeat sent twice the same both times", async () => {
    const a = await signedUp("America/New_York");
    at("2026-12-08T15:00:00Z");
    const id = await repeats(a, { repeat: { every: "week", weekdays: [2], startsOn: "2026-12-08" } });
    at("2026-12-14T15:00:00Z");
    const body = { time: "09:00", repeat: { every: "week", weekdays: [1, 2, 3, 4, 5], startsOn: "2026-12-08" } };
    const first = await changed(a, id, body);
    expect(first.dates).toEqual(["2026-12-15", "2026-12-16", "2026-12-17", "2026-12-18", "2026-12-21"]);
    expect(await changed(a, id, body)).toEqual(first);
  });

  // Who it's for, in the words of docs/copy.md ("Read poems with Ingrid"). Break: a change to the words clearing the friend, or the friend changing only the dates to come.
  it("changes who it's for", async () => {
    const a = await signedUp("America/New_York");
    const sam = await friend(a, "Sam");
    const id = await repeats(a, { text: "Read poems", repeat: { every: "week", weekdays: [1], startsOn } });
    const first = async () => (await call(a, "GET", "/v1/today")).json<{ reminders: { sentence: string }[] }>().reminders[0]?.sentence;
    expect((await changed(a, id, { friendIds: [sam] })).regular.friendIds).toEqual([sam]);
    expect(await first()).toBe("Read poems with Sam");
    await changed(a, id, { text: "Dinner" });
    expect(await first()).toBe("Dinner with Sam");
    await changed(a, id, { friendIds: [] });
    expect(await first()).toBe("Dinner");
  });

  // Changed from a second phone after its friend was deleted, as saving one for them is refused. Break: the change
  // answered as saved, and the old words back when the friend is restored.
  it("can't be changed while its friend is in Recently deleted", async () => {
    const a = await signedUp("America/New_York");
    const sam = await friend(a, "Sam");
    const id = await repeats(a, { friendIds: [sam], repeat: { every: "week", weekdays: [1], startsOn } });
    const before = await lines(a);
    expect((await call(a, "DELETE", `/v1/friends/${sam}`)).statusCode).toBe(204);
    expect((await change(a, id, { text: "Dinner" })).statusCode).toBe(404);
    expect((await change(a, id, { friendIds: [] })).statusCode).toBe(404);
    expect((await call(a, "POST", `/v1/friends/${sam}/restore`)).statusCode).toBe(200);
    expect(await lines(a)).toEqual(before);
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
