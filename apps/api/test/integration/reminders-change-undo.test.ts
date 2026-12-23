import { randomUUID } from "node:crypto";
import pg from "pg";
import { afterAll, beforeAll, beforeEach, describe, expect, it } from "vitest";
import { testAccounts, type TestAccounts } from "../support/accounts.js";
import { promiseHelpers, type Signed } from "../support/promises.js";

// Undo of a change sent with an actionId (specs/012-reminders, "Change it in the row"), on the real database: the pill
// after a reminder is moved from its row. Made Mon Dec 14 2026, pinged Tue at 5 PM, moved Wed Dec 16 at 10 AM New York.
const pool = new pg.Pool({ connectionString: process.env.DATABASE_URL, max: 2 });
let accounts: TestAccounts;
const { call, make, signedUp } = promiseHelpers(() => accounts);
const MON_10AM = new Date("2026-12-14T15:00:00Z");
const WED_10AM = new Date("2026-12-16T15:00:00Z");

beforeAll(async () => {
  accounts = await testAccounts(pool);
});
beforeEach(() => {
  accounts.clock.now = MON_10AM;
});
afterAll(async () => {
  await accounts.app.close();
  await pool.end();
});

const afterMove = (seconds: number) => {
  accounts.clock.now = new Date(WED_10AM.getTime() + seconds * 1000);
};
const TUE = { day: "2026-12-15", happensOn: null, pings: [{ day: "2026-12-15", time: "17:00", sent: true }] };
const on = (day: string) => ({ day, happensOn: day, pings: [{ day, time: "17:00", sent: false }] });
const THU = on("2026-12-17");
const FRI = on("2026-12-18");

// "Return the library book", pinged Tue at 5 PM. It's now Wed, 10 AM.
async function book(who: Signed): Promise<string> {
  const made = await call(who, "POST", "/v1/reminders", {
    actionId: randomUUID(),
    what: "Return the library book",
    pings: [{ day: "2026-12-15", time: "17:00" }],
  });
  const { id } = made.json<{ id: string }>();
  await pool.query("update reminder_pings set sent_at = '2026-12-15T22:00:00Z' where reminder_id = $1", [id]);
  afterMove(0);
  return id;
}
const change = (who: Signed, id: string, body: object) => call(who, "PATCH", `/v1/reminders/${id}`, body);
const move = (who: Signed, id: string, to: typeof THU, actionId?: string) =>
  change(who, id, { happensOn: to.day, pings: [{ day: to.day, time: "17:00" }], ...(actionId ? { actionId } : {}) });
const undo = (who: Signed, id: string, actionId: string) => call(who, "POST", `/v1/reminders/${id}/undo`, { actionId });

describe("Undo of a change sent with an actionId", () => {
  // Spec: "Undo gives back the old day and the pings not sent yet, also when the old day has gone by", with Tuesday's
  // sent ping showing again. Break: Undo refusing a day gone by, or leaving Tuesday's ping hidden as it is once moved.
  it("puts a reminder moved on Wed from Tue to Thu back on Tue, with Tue's sent ping", async () => {
    const a = await signedUp("America/New_York");
    const id = await book(a);
    const actionId = randomUUID();
    expect((await move(a, id, THU, actionId)).json()).toMatchObject(THU);
    afterMove(9);
    const back = await undo(a, id, actionId);
    expect([back.statusCode, back.json()]).toEqual([200, expect.objectContaining(TUE)]);
    // The pings on the row itself: Thursday's is gone, so it never rings.
    const pings = await pool.query("select day::text from reminder_pings where reminder_id = $1", [id]);
    expect(pings.rows).toEqual([{ day: "2026-12-15" }]);
  });

  // A ping still to come goes back to its time. Break: Undo giving back the day alone.
  it("gives back WHEN IT HAPPENS and a ping still to come", async () => {
    const a = await signedUp("America/New_York");
    const id = await book(a);
    await move(a, id, THU);
    const actionId = randomUUID();
    await move(a, id, FRI, actionId);
    expect((await undo(a, id, actionId)).json()).toMatchObject(THU);
  });

  // The phone sends a save again when its answer never came. Break: the resend saved as a new change, so Undo gives back
  // Thursday, starts its 10 seconds again, or the resend after Undo moves it once more.
  it("answers a resend as it is, before and after its Undo", async () => {
    const a = await signedUp("America/New_York");
    const id = await book(a);
    const actionId = randomUUID();
    await move(a, id, THU, actionId);
    afterMove(5);
    expect((await move(a, id, THU, actionId)).json()).toMatchObject(THU);
    expect((await undo(a, id, actionId)).json()).toMatchObject(TUE);
    const again = await move(a, id, THU, actionId);
    expect([again.statusCode, again.json()]).toEqual([200, expect.objectContaining(TUE)]);
    expect((await undo(a, id, actionId)).json()).toMatchObject(TUE);
  });

  // Break: no time limit, or one counted from a resend.
  it("is too late after 10 seconds, also when it was sent again since", async () => {
    const a = await signedUp("America/New_York");
    const id = await book(a);
    const actionId = randomUUID();
    await move(a, id, THU, actionId);
    afterMove(9);
    await move(a, id, THU, actionId);
    afterMove(11);
    const late = await undo(a, id, actionId);
    expect([late.statusCode, late.json()]).toEqual([409, { error: "too_late" }]);
    expect((await change(a, id, {})).json()).toMatchObject(THU);
  });

  // Spec: "moved to Thu, then to Fri, Undo gives back Thu". Break: the first change's Undo still working over the second,
  // or the second's giving back Tuesday.
  it("takes back only the last of two quick changes", async () => {
    const a = await signedUp("America/New_York");
    const id = await book(a);
    const [first, second] = [randomUUID(), randomUUID()];
    await move(a, id, THU, first);
    afterMove(2);
    await move(a, id, FRI, second);
    expect((await undo(a, id, first)).json()).toEqual({ error: "nothing_to_undo" });
    expect((await undo(a, id, second)).json()).toMatchObject(THU);
  });

  // A save without an actionId is as before: no Undo of its own, and it ends the last one's, so Undo never puts back
  // what it replaced. Break: Undo moving it back to Tuesday over the later change, or its new words lost.
  it("is over once a change without an actionId is saved, and that one has none", async () => {
    const a = await signedUp("America/New_York");
    const id = await book(a);
    const actionId = randomUUID();
    await move(a, id, THU, actionId);
    await change(a, id, { what: "Return the two library books" });
    const none = await undo(a, id, actionId);
    expect([none.statusCode, none.json()]).toEqual([409, { error: "nothing_to_undo" }]);
    expect((await change(a, id, {})).json()).toMatchObject({ ...THU, what: "Return the two library books" });
  });

  // Break: a change that wasn't saved taking the last one's Undo with it, or having one itself.
  it("is still there after a change that was refused", async () => {
    const a = await signedUp("America/New_York");
    const id = await book(a);
    const [saved, refused] = [randomUUID(), randomUUID()];
    await move(a, id, THU, saved);
    const past = await change(a, id, { actionId: refused, pings: [{ day: "2026-12-16", time: "09:00" }] });
    expect([past.statusCode, past.json()]).toEqual([400, { error: "past_ping" }]);
    expect((await undo(a, id, refused)).json()).toEqual({ error: "nothing_to_undo" });
    expect((await undo(a, id, saved)).json()).toMatchObject(TUE);
  });

  // From /code-review: Undo gives back days and pings, not Remind me, so a row switched on over a ping gone by would stay
  // on with that ping back and never ring. The tray never lists a promise's reminder, so it needs no Undo here. Break:
  // the change saved with an Undo.
  it("refuses an actionId on a promise's own reminder, and saves nothing", async () => {
    const a = await signedUp("America/New_York");
    const gym = await make(a, { text: "Gym", day: "2026-12-18", reminder: { on: false } });
    const { id } = gym.json<{ reminder: { id: string } }>().reminder;
    const refused = await change(a, id, { actionId: randomUUID(), on: true });
    expect([refused.statusCode, refused.json()]).toEqual([400, { error: "bad_request" }]);
    const row = await pool.query("select switched_off_at is null as on from reminders where id = $1", [id]);
    expect(row.rows).toEqual([{ on: false }]);
  });

  // From /code-review: one done with its promise is never under the tray's Done. Break: a change's Undo written over
  // that mark, so it shows there.
  it("keeps one done with its promise out of the tray", async () => {
    const a = await signedUp("America/New_York");
    const id = await book(a);
    await call(a, "POST", `/v1/reminders/${id}/done`, { actionId: randomUUID(), withPromise: true });
    const actionId = randomUUID();
    await change(a, id, { actionId, details: "The blue one" });
    const done = async () => (await call(a, "GET", "/v1/today")).json<{ reminders: { id: string }[] }>().reminders;
    expect(await done()).toEqual([]);
    await undo(a, id, actionId);
    expect(await done()).toEqual([]);
  });

  // Acceptance: "B can't read, change, tick, move, delete or restore A's reminders (404, per route)". Break: either call
  // not by the caller's own user_id.
  it("gives B a 404 for A's reminder, and A's Undo still works", async () => {
    const a = await signedUp("America/New_York");
    const b = await signedUp("America/New_York");
    const id = await book(a);
    const actionId = randomUUID();
    await move(a, id, THU, actionId);
    expect((await move(b, id, FRI, randomUUID())).statusCode).toBe(404);
    expect((await undo(b, id, actionId)).statusCode).toBe(404);
    expect((await undo(a, id, actionId)).json()).toMatchObject(TUE);
  });
});
