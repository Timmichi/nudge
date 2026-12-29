import { randomUUID } from "node:crypto";
import pg from "pg";
import { afterAll, beforeAll, beforeEach, describe, expect, it } from "vitest";
import { topUpDates } from "../../src/modules/regulars/dates.js";
import { testAccounts, type TestAccounts } from "../support/accounts.js";
import { promiseHelpers, type Signed } from "../support/promises.js";

// Stop repeating a promise, and its Undo (specs/016-repeats, 8), on the real database: the dates after today go, today's
// and earlier stay and still count. Expected answers from the spec, on Tue Dec 15 2026 at 10 AM in New York, for "Gym
// with June, every Mon, Tue, Wed and Thu" saved the day before.
const pool = new pg.Pool({ connectionString: process.env.DATABASE_URL, max: 4 });
let accounts: TestAccounts;
const { call, signedUp, friend } = promiseHelpers(() => accounts);
const at = (iso: string) => {
  accounts.clock.now = new Date(iso);
};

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

const MON_TO_THU = { every: "week", weekdays: [1, 2, 3, 4], startsOn: "2026-12-14" };
// Saved on Monday, so made for Dec 14 to 17 and 21; it's Tuesday. The repeat's id.
const gym = async (who: Signed, friendIds: string[], repeat: object = MON_TO_THU): Promise<string> => {
  const sent = { actionId: randomUUID(), makes: "promise", friendIds, text: "Gym", countsAs: "meet_up", time: "18:00", repeat };
  const made = await call(who, "POST", "/v1/regulars", sent);
  expect(made.statusCode).toBe(201);
  at("2026-12-15T15:00:00Z");
  return made.json<{ regular: { id: string } }>().regular.id;
};
const end = (who: Signed, id: string) => call(who, "POST", `/v1/regulars/${id}/end`);
const undo = (who: Signed, id: string) => call(who, "POST", `/v1/regulars/${id}/undo`);
interface Shown {
  id: string;
  day: string;
  repeat?: object;
}
const shown = async (who: Signed): Promise<Shown[]> =>
  (await call(who, "GET", "/v1/today")).json<{ days: { bubbles: Shown[] }[] }>().days.flatMap((day) => day.bubbles);
// Monday's, never ticked off, stays on Today as late (specs/008-stars-streak), and stopping never touches it.
const days = async (who: Signed) => (await shown(who)).map((bubble) => Number(bubble.day.slice(8))).sort((x, y) => x - y);
const idOn = async (who: Signed, day: number) => (await shown(who)).find((b) => b.day.endsWith(String(day)))?.id ?? "";
// The job's run at 2:05 AM that day of December, an hour before the day starts.
const job = async (day: number): Promise<void> => {
  await topUpDates(pool, new Date(`2026-12-${String(day)}T07:05:00Z`), { pretendDays: false, onError: () => undefined });
};

describe("POST /v1/regulars/:id/end, for a promise", () => {
  // Break: a later date left behind or made again, today's gone (a way out of a promise on its day), or yesterday's never
  // asked about.
  it("removes the dates after today, and today's and earlier still count", async () => {
    const a = await signedUp("America/New_York");
    const [june, noah] = [await friend(a, "June"), await friend(a, "Noah")];
    const id = await gym(a, [june]);
    const other = await gym(a, [noah], { every: "week", weekdays: [3], startsOn: "2026-12-16" });
    const ended = await end(a, id);
    expect(ended.statusCode).toBe(200);
    expect(ended.json()).toMatchObject({ regular: { next: null, endedAt: "2026-12-15T15:00:00.000Z" }, dates: ["2026-12-15"] });
    expect(await days(a)).toEqual([14, 15, 16]);
    const today = (await shown(a)).find((bubble) => bubble.day === "2026-12-15");
    expect(today).not.toHaveProperty("repeat");
    // They aren't deleted promises you'd look for, a week of them at once.
    expect((await call(a, "GET", "/v1/recently-deleted")).json()).toMatchObject({ promises: [] });
    // Sent again because its answer never came: the same.
    at("2026-12-15T15:00:05Z");
    expect((await end(a, id)).json()).toMatchObject({ regular: { endedAt: "2026-12-15T15:00:00.000Z" } });
    const kept = await call(a, "POST", `/v1/bubbles/${today?.id ?? ""}/done`, { actionId: randomUUID() });
    expect([kept.statusCode, kept.json<{ stars: { kind: number } }>().stars.kind]).toEqual([200, 40]);
    const waiting = (await call(a, "GET", "/v1/check-in")).json<{ days: { day: string; rows: { title: string }[] }[] }>().days;
    expect(waiting.map((day) => [day.day, day.rows.map((row) => row.title)])).toEqual([["2026-12-14", ["Gym"]]]);
    // The other one goes on, so the job still comes by.
    await job(16);
    at("2026-12-16T15:00:00Z");
    expect(await days(a)).toEqual([14, 16]);
    expect((await call(a, "GET", `/v1/regulars?friendId=${noah}`)).json()).toMatchObject({ regulars: [{ id: other }] });
  });

  // What you've answered stays, also Leo's part while he's in Recently deleted, and what's left of that date is called
  // off, so nothing of it can still ping or become a miss ("the dates after today go"). Break: June's part of Wednesday
  // still waiting after you stopped it, Leo's finished part gone, or Undo leaving June called off.
  it("calls off what's left of a later date you've answered part of, and Undo puts it back", async () => {
    const a = await signedUp("America/New_York");
    const [june, leo] = [await friend(a, "June"), await friend(a, "Leo")];
    const id = await gym(a, [june, leo]);
    const [wed, thu] = [await idOn(a, 16), await idOn(a, 17)];
    const leos = () => ({ actionId: randomUUID(), friendIds: [leo] });
    expect((await call(a, "POST", `/v1/bubbles/${wed}/call-off`, leos())).statusCode).toBe(200);
    expect((await call(a, "POST", `/v1/bubbles/${thu}/done`, leos())).statusCode).toBe(200);
    // Undo finds what stopping called off by its time, so your own call-off of Leo needs an earlier one.
    at("2026-12-15T15:00:05Z");
    const parts = async () => {
      const found = await pool.query<{ day: string; name: string; state: string }>(
        `select b.day::text as day, f.name, m.state
         from bubbles b join bubble_members m on m.bubble_id = b.id join friends f on f.id = m.friend_id
         where b.id = any($1::uuid[]) and b.deleted_at is null order by b.day, f.name desc`,
        [[wed, thu]],
      );
      return found.rows.map(({ day, name, state }) => `${day.slice(8)} ${name} ${state}`);
    };
    const before = ["16 Leo cancelled", "16 June open", "17 Leo done", "17 June open"];
    expect(await parts()).toEqual(before);
    expect((await end(a, id)).statusCode).toBe(200);
    expect(await parts()).toEqual(["16 Leo cancelled", "16 June cancelled", "17 Leo done", "17 June cancelled"]);
    expect((await undo(a, id)).statusCode).toBe(200);
    expect(await parts()).toEqual(before);
    expect((await call(a, "DELETE", `/v1/friends/${leo}`)).statusCode).toBe(204);
    expect((await end(a, id)).statusCode).toBe(200);
    expect((await call(a, "POST", `/v1/friends/${leo}/restore`)).statusCode).toBe(200);
    expect(await parts()).toEqual(["16 Leo cancelled", "16 June cancelled", "17 Leo done", "17 June cancelled"]);
  });

  // Break: a date with only Leo on it back once he's restored, though you stopped it while he was deleted.
  it("removes a later date hidden with its friend", async () => {
    const a = await signedUp("America/New_York");
    const [june, leo] = [await friend(a, "June"), await friend(a, "Leo")];
    const id = await gym(a, [june, leo]);
    const onlyLeo = { actionId: randomUUID(), friendIds: [leo] };
    expect((await call(a, "PATCH", `/v1/bubbles/${await idOn(a, 17)}`, onlyLeo)).statusCode).toBe(200);
    expect((await call(a, "DELETE", `/v1/friends/${leo}`)).statusCode).toBe(204);
    expect(await days(a)).toEqual([14, 15, 16, 21]);
    expect((await end(a, id)).statusCode).toBe(200);
    expect((await call(a, "POST", `/v1/friends/${leo}/restore`)).statusCode).toBe(200);
    expect(await days(a)).toEqual([14, 15]);
  });

  // As changing it: June still on it is enough, and with everyone in Recently deleted it isn't found. Break: a repeat you
  // can't stop because Noah is deleted, or a week of promises back with a friend you've deleted.
  it("stops while one friend on it is deleted, but not while everyone is", async () => {
    const a = await signedUp("America/New_York");
    const [june, noah] = [await friend(a, "June"), await friend(a, "Noah")];
    const id = await gym(a, [june, noah]);
    await call(a, "DELETE", `/v1/friends/${noah}`);
    expect((await end(a, id)).statusCode).toBe(200);
    expect((await undo(a, id)).statusCode).toBe(200);
    await call(a, "DELETE", `/v1/friends/${june}`);
    expect((await end(a, id)).statusCode).toBe(404);
    expect((await undo(a, id)).statusCode).toBe(404);
    await call(a, "POST", `/v1/friends/${june}/restore`);
    expect(await days(a)).toEqual([14, 15, 16, 17, 21]);
  });
});

describe("POST /v1/regulars/:id/undo, for a promise", () => {
  // "Undo for 10 s". Break: one back on its old day, with the repeat's words, time or friends in place of its own
  // or without its reminder, or one you had deleted by itself back too.
  it("brings every one back as it was, for 10 seconds", async () => {
    const a = await signedUp("America/New_York");
    const [june, noah] = [await friend(a, "June"), await friend(a, "Noah")];
    const id = await gym(a, [june]);
    await job(15);
    const change = async (day: number, body: object) => {
      const changed = await call(a, "PATCH", `/v1/bubbles/${await idOn(a, day)}`, { actionId: randomUUID(), ...body });
      expect(changed.statusCode).toBe(200);
    };
    await change(16, { text: "Swim", time: "20:00", friendIds: [june, noah] });
    await change(17, { day: "2026-12-18" });
    const monday = await idOn(a, 21);
    const own = await pool.query<{ id: string }>("select id from reminders where promise_id = $1", [monday]);
    expect((await call(a, "PATCH", `/v1/reminders/${own.rows[0]?.id ?? ""}`, { on: false })).statusCode).toBe(200);
    const tuesday = await pool.query<{ id: string }>("select id from bubbles where regular_id = $1 and day = '2026-12-22'", [id]);
    expect((await call(a, "DELETE", `/v1/bubbles/${tuesday.rows[0]?.id ?? ""}`)).statusCode).toBe(204);
    const before = await shown(a);
    expect(before.map((bubble) => bubble.day.slice(8)).sort()).toEqual(["14", "15", "16", "18", "21"]);
    at("2026-12-15T15:00:01Z");
    await end(a, id);
    expect(await days(a)).toEqual([14, 15]);
    at("2026-12-15T15:00:11Z");
    const undone = await undo(a, id);
    expect(undone.statusCode).toBe(200);
    expect(undone.json()).toMatchObject({ regular: { next: "2026-12-15", endedAt: null } });
    expect(undone.json<{ dates: string[] }>().dates).toEqual([15, 16, 18, 21].map((day) => `2026-12-${String(day)}`));
    expect(await shown(a)).toEqual(before);
    // Sent again: answered as it is.
    expect((await undo(a, id)).statusCode).toBe(200);
    await end(a, id);
    at("2026-12-15T15:00:22Z");
    const late = await undo(a, id);
    expect([late.statusCode, late.json()]).toEqual([409, { error: "too_late" }]);
    expect(await days(a)).toEqual([14, 15]);
  });

  // Two accounts. Break: B stopping A's promises, or bringing them back.
  it("refuses what isn't yours", async () => {
    const [a, b] = [await signedUp("America/New_York"), await signedUp("America/New_York")];
    const id = await gym(a, [await friend(a, "June")]);
    expect((await end(b, id)).statusCode).toBe(404);
    expect(await days(a)).toEqual([14, 15, 16, 17, 21]);
    expect((await end(a, id)).statusCode).toBe(200);
    expect((await undo(b, id)).statusCode).toBe(404);
    expect(await days(a)).toEqual([14, 15]);
  });
});
