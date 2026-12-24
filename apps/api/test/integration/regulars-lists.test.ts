import { randomUUID } from "node:crypto";
import pg from "pg";
import { afterAll, beforeAll, beforeEach, describe, expect, it } from "vitest";
import { testAccounts, type TestAccounts } from "../support/accounts.js";
import { promiseHelpers, type Signed } from "../support/promises.js";

// A repeating reminder in Today's tray, in Coming up and when it's done (specs/016-repeats, 2 to 4 and 9), on the real
// database. Expected answers from the spec, from Mon Dec 14 2026 at 8 AM in New York.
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
  at("2026-12-14T13:00:00Z");
});
afterAll(async () => {
  await accounts.app.close();
  await pool.end();
});

interface Row {
  id: string;
  what: string;
  day: string;
  happensOn: string | null;
  done: boolean;
  daysLate?: number | null;
  repeat?: { words: string; regularId: string };
  next?: string;
}
const startsOn = "2026-12-14";
// Saves a repeat, "Take vitamins" every day at 9 AM unless it says otherwise, and gives its id.
const repeats = async (who: Signed, body: Record<string, unknown> = {}): Promise<string> => {
  const sent = { actionId: randomUUID(), makes: "reminder", friendIds: [], text: "Take vitamins", time: "09:00", repeat: { every: "day", startsOn }, ...body };
  const made = await call(who, "POST", "/v1/regulars", sent);
  expect(made.statusCode).toBe(201);
  return made.json<{ regular: { id: string } }>().regular.id;
};
const tray = async (who: Signed): Promise<Row[]> => (await call(who, "GET", "/v1/today")).json<{ reminders: Row[] }>().reminders;
const ahead = async (who: Signed): Promise<Row[]> => {
  const { days } = (await call(who, "GET", "/v1/coming-up")).json<{ days: { items: { reminder: Row }[] }[] }>();
  return days.flatMap((day) => day.items.map((item) => item.reminder));
};
const answer = async (who: Signed, id: string, to: "done" | "undo", actionId: string): Promise<Row> => {
  const answered = await call(who, "POST", `/v1/reminders/${id}/${to}`, { actionId });
  expect(answered.statusCode).toBe(200);
  return answered.json<Row>();
};
const today = async (who: Signed): Promise<Row> => {
  const [row] = await tray(who);
  if (row === undefined) throw new Error("nothing in the tray");
  return row;
};
const brief = (rows: Row[]) => rows.map(({ what, day, done }) => `${what} ${day}${done ? " done" : ""}`);

describe("a repeating reminder in the lists", () => {
  // "Not done by 3 AM, that date's reminder leaves the tray, and the next date has its own. No 3 days late, and nothing
  // piles up." Break: a missed one staying beside the next, or marked late.
  it("shows today's only, and a missed one leaves at 3 AM", async () => {
    const a = await signedUp("America/New_York");
    const regularId = await repeats(a);
    expect(await tray(a)).toMatchObject([{ day: "2026-12-14", daysLate: null, repeat: { words: "Every day", regularId } }]);
    at("2026-12-15T07:59:00Z");
    expect(brief(await tray(a))).toEqual(["Take vitamins 2026-12-14"]);
    at("2026-12-15T08:00:00Z");
    expect(brief(await tray(a))).toEqual(["Take vitamins 2026-12-15"]);
    at("2026-12-18T15:00:00Z");
    expect(await tray(a)).toMatchObject([{ day: "2026-12-18", daysLate: null }]);
  });

  // With a ping at 8 PM the evening before, tomorrow's could be in the tray from today. Break: two of one repeat in the
  // tray, or tomorrow's taking the place of the one just done.
  it("never shows tomorrow's beside today's, done or not", async () => {
    const a = await signedUp("America/New_York");
    await repeats(a, { remind: { on: true, pings: [{ daysBefore: 0, time: "11:00" }, { daysBefore: 1, time: "20:00" }] } });
    expect(brief(await tray(a))).toEqual(["Take vitamins 2026-12-14"]);
    await answer(a, (await today(a)).id, "done", randomUUID());
    expect(brief(await tray(a))).toEqual(["Take vitamins 2026-12-14 done"]);
    // Tuesday's, ticked on Monday evening, doesn't hide Wednesday's, which pings on Tuesday evening.
    const b = await signedUp("America/New_York");
    await repeats(b, { repeat: { every: "day", startsOn: "2026-12-15" }, remind: { on: true, pings: [{ daysBefore: 1, time: "20:00" }] } });
    await answer(b, (await today(b)).id, "done", randomUUID());
    at("2026-12-15T15:00:00Z");
    expect(brief(await tray(b))).toEqual(["Take vitamins 2026-12-16"]);
  });

  // "In the next 2 weeks each repeat shows only its next date." Break: one row per date, or one repeat hiding another.
  it("is once in Coming up, on its next date", async () => {
    const a = await signedUp("America/New_York");
    await repeats(a);
    await repeats(a, { text: "Call Mom", repeat: { every: "week", weekdays: [4, 6], startsOn } });
    const rows = await ahead(a);
    expect(brief(rows)).toEqual(["Take vitamins 2026-12-15", "Call Mom 2026-12-17"]);
    expect(rows[1]?.repeat?.words).toBe("Thu, Sat");
    // Tomorrow's, ticked early while today's is open: the next one is the day after.
    expect((await answer(a, rows[0]?.id ?? "", "done", randomUUID())).next).toBe("2026-12-16");
    expect(brief(await ahead(a))).toEqual(["Take vitamins 2026-12-16", "Call Mom 2026-12-17"]);
  });

  // "Done · Next one tomorrow at 9 AM · Undo", and only "Done · Undo" when the repeat has ended. The next Jan 14 isn't
  // made yet. Break: `next` as the date just done, missing for a date not made, or sent after the last one.
  it("answers Done with its next date, and Undo opens only that one", async () => {
    const a = await signedUp("America/New_York");
    const nextAfterDone = async (repeat: object) => {
      const who = await signedUp("America/New_York");
      await repeats(who, { repeat });
      return (await answer(who, (await today(who)).id, "done", randomUUID())).next;
    };
    expect(await nextAfterDone({ every: "week", weekdays: [1], startsOn })).toBe("2026-12-21");
    expect(await nextAfterDone({ every: "month", monthDay: 14, startsOn })).toBe("2027-01-14");
    expect(await nextAfterDone({ every: "day", startsOn, endsOn: startsOn })).toBeUndefined();

    await repeats(a);
    const [{ id }, actionId] = [await today(a), randomUUID()];
    expect(await answer(a, id, "done", actionId)).toMatchObject({ done: true, next: "2026-12-15" });
    expect(await answer(a, id, "done", actionId)).toMatchObject({ done: true, next: "2026-12-15" });
    expect(await answer(a, id, "undo", actionId)).toMatchObject({ day: "2026-12-14", done: false });
    expect(brief([...(await tray(a)), ...(await ahead(a))])).toEqual(["Take vitamins 2026-12-14", "Take vitamins 2026-12-15"]);
  });

  // Monday's, moved to Friday and done on Monday: Thursday's is next. Break: `next` counted from the day it was moved to.
  it("answers with the date after its own when it was moved", async () => {
    const a = await signedUp("America/New_York");
    await repeats(a, { repeat: { every: "week", weekdays: [1, 4], startsOn } });
    const { id } = await today(a);
    expect((await call(a, "POST", `/v1/reminders/${id}/new-day`, { actionId: randomUUID(), day: "2026-12-18" })).statusCode).toBe(200);
    expect((await answer(a, id, "done", randomUUID())).next).toBe("2026-12-17");
  });

  // Next Monday's was moved to the Wednesday after it. Break: "Next one Monday" for a day with nothing on it.
  it("answers with the day the next one was moved to", async () => {
    const a = await signedUp("America/New_York");
    await repeats(a, { repeat: { every: "week", weekdays: [1], startsOn } });
    const { id } = await today(a);
    const [next] = await ahead(a);
    expect((await call(a, "POST", `/v1/reminders/${next?.id ?? ""}/new-day`, { actionId: randomUUID(), day: "2026-12-23" })).statusCode).toBe(200);
    expect((await answer(a, id, "done", randomUUID())).next).toBe("2026-12-23");
  });

  // Monday's was changed to Just me and missed; then Sam, and the repeat with them, is deleted for good. Break: the
  // missed one coming back days late once its repeat is gone.
  it("keeps a missed one out of the tray after its repeat is gone", async () => {
    const a = await signedUp("America/New_York");
    const sam = await friend(a, "Sam");
    await repeats(a, { friendIds: [sam] });
    const { id } = await today(a);
    expect((await call(a, "PATCH", `/v1/reminders/${id}`, { remove: ["friend"] })).statusCode).toBe(200);
    at("2026-12-18T15:00:00Z");
    expect((await call(a, "DELETE", `/v1/friends/${sam}`)).statusCode).toBeLessThan(300);
    expect((await call(a, "DELETE", `/v1/recently-deleted/friends/${sam}`)).statusCode).toBe(204);
    expect(await tray(a)).toEqual([]);
  });
});

describe("one date of a repeat", () => {
  const change = (who: Signed, id: string, body: object) => call(who, "PATCH", `/v1/reminders/${id}`, body);
  const newDay = async (who: Signed, id: string, day?: string) => {
    const answered = await call(who, "POST", `/v1/reminders/${id}/new-day`, { actionId: randomUUID(), day });
    return answered.statusCode === 200 ? answered.json<Row>().day : answered.json<{ error: string }>().error;
  };

  // "A repeating reminder has no WHEN IT HAPPENS and no No day yet." Break: its day worked out again from its pings, so
  // one with none left never leaves the tray, or a day of its own set beside the repeat's.
  it("keeps its day when its pings change, and has no WHEN IT HAPPENS or No day yet", async () => {
    const a = await signedUp("America/New_York");
    await repeats(a);
    const { id } = await today(a);
    expect((await change(a, id, { pings: [] })).json()).toMatchObject({ day: "2026-12-14", pings: [] });
    expect((await change(a, id, { happensOn: "2026-12-16" })).statusCode).toBe(400);
    expect(await newDay(a, id)).toBe("bad_request");
    expect(await tray(a)).toMatchObject([{ day: "2026-12-14", happensOn: null }]);
    at("2026-12-15T15:00:00Z");
    expect(brief(await tray(a))).toEqual(["Take vitamins 2026-12-15"]);
  });

  // "Moving a date onto a day that already has a date of the same rule isn't allowed." Mondays and Thursdays: not onto
  // Thursday, nor a Thursday not made yet, nor the Wednesday another was moved to; its own Monday is fine. Break: two of
  // one repeat on a day, where the tray shows one and hides the other.
  it("moves to a free day, never onto another date of its repeat", async () => {
    const a = await signedUp("America/New_York");
    await repeats(a, { repeat: { every: "week", weekdays: [1, 4], startsOn } });
    const [monday, thursday] = [await today(a), (await ahead(a))[0]];
    expect(await newDay(a, monday.id, "2026-12-17")).toBe("same_rule_day");
    expect(await newDay(a, monday.id, "2026-12-24")).toBe("same_rule_day");
    expect(await newDay(a, monday.id, "2026-12-16")).toBe("2026-12-16");
    expect(await newDay(a, thursday?.id ?? "", "2026-12-16")).toBe("same_rule_day");
    expect(await newDay(a, monday.id, "2026-12-14")).toBe("2026-12-14");
    expect(await tray(a)).toMatchObject([{ day: "2026-12-14", happensOn: null }]);
  });
});
