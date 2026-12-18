import { randomUUID } from "node:crypto";
import pg from "pg";
import { afterAll, beforeAll, describe, expect, it } from "vitest";
import { testAccounts, type TestAccounts } from "../support/accounts.js";
import { promiseHelpers, type Signed } from "../support/promises.js";

// A promise's reminder when the promise changes (specs/012-reminders, spec 7 and acceptance; tasks S4), on the real
// database. Expected answers from the spec, on Mon Dec 14 2026 at 10 AM in New York.
const pool = new pg.Pool({ connectionString: process.env.DATABASE_URL, max: 2 });
let accounts: TestAccounts;
const { call, signedUp, make } = promiseHelpers(() => accounts);

beforeAll(async () => {
  accounts = await testAccounts(pool);
  accounts.clock.now = new Date("2026-12-14T15:00:00Z");
});
afterAll(async () => {
  await accounts.app.close();
  await pool.end();
});

interface Bubble {
  id: string;
  reminder: { on: boolean; done: boolean; pings: { day: string; time: string; sent: boolean }[] } | null;
}
const pingsOf = (bubble: Bubble) => bubble.reminder?.pings.map(({ day, time }) => ({ day, time }));

// "Dinner with Noah, Fri 7 PM": its default ping is Fri 6 PM (spec 7).
async function dinner(a: Signed): Promise<Bubble> {
  return (await make(a, { text: "Dinner with Noah", friendIds: [], day: "2026-12-18", time: "19:00" })).json<Bubble>();
}
const change = async (a: Signed, id: string, body: object) =>
  (await call(a, "PATCH", `/v1/bubbles/${id}`, body)).json<{ bubble: Bubble; changeId?: string }>();

describe("PATCH /v1/bubbles/:id and the promise's reminder", () => {
  // Acceptance: "'Move it too' shifts every ping by the same amount". Fri 7 PM to Sat 8 PM is a day and an hour, so
  // Fri 6 PM goes to Sat 7 PM; Undo of the move puts it back. Break: the pings left behind on a move, or Undo leaving
  // them on Saturday while the promise goes back to Friday.
  it("Move it too, and its Undo", async () => {
    const a = await signedUp("America/New_York");
    const p = await dinner(a);
    const moved = await change(a, p.id, { day: "2026-12-19", time: "20:00", reminder: "move", actionId: randomUUID() });
    expect(pingsOf(moved.bubble)).toEqual([{ day: "2026-12-19", time: "19:00" }]);
    const undone = (await call(a, "POST", `/v1/bubbles/${p.id}/undo`, { changeId: moved.changeId })).json<Bubble>();
    expect(pingsOf(undone)).toEqual([{ day: "2026-12-18", time: "18:00" }]);
  });

  // Acceptance: "'Keep it as it is' changes none". Break: keep ignored, so the ping moves anyway.
  it("Keep it as it is", async () => {
    const a = await signedUp("America/New_York");
    const p = await dinner(a);
    const kept = await change(a, p.id, { day: "2026-12-19", reminder: "keep", actionId: randomUUID() });
    expect(pingsOf(kept.bubble)).toEqual([{ day: "2026-12-18", time: "18:00" }]);
  });

  // A time change alone moves it too (spec 7: "Moving it asks"; a promise's time is part of when it is). An app that
  // doesn't ask yet sends no answer: the pings follow the promise rather than ring for a time it no longer has. Break:
  // only a new day moving the pings, or nothing sent read as keep.
  it("moves with a new time, and when the app doesn't say", async () => {
    const a = await signedUp("America/New_York");
    const p = await dinner(a);
    expect(pingsOf((await change(a, p.id, { time: "20:30" })).bubble)).toEqual([{ day: "2026-12-18", time: "19:30" }]);
  });

  // A ping shifted into the past isn't kept (acceptance: a reminder's pings are still to come). Today at 11:30 AM
  // (ping 10:30 AM) moved to 10:45 AM would ping at 9:45 AM, already passed at 10 AM. Break: a past ping saved, which
  // the job would never send.
  it("drops a ping the move puts in the past", async () => {
    const a = await signedUp("America/New_York");
    const p = (await make(a, { friendIds: [], day: "2026-12-14", time: "11:30" })).json<Bubble>();
    expect(pingsOf(p)).toEqual([{ day: "2026-12-14", time: "10:30" }]);
    expect(pingsOf((await change(a, p.id, { time: "10:45" })).bubble)).toEqual([]);
  });
});
