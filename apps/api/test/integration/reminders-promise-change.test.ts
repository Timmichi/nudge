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
    const moved = (await change(a, p.id, { time: "10:45" })).bubble;
    // With no ping still to come its row is off, as a new promise's starts (spec "Smaller rules"). Break: a row left
    // on that will never ping.
    expect(moved.reminder).toMatchObject({ on: false, pings: [] });
  });

  // A promise that gains a time has no "as much" to move by: its pings are the default for its new moment, and it
  // turns on by itself (Tim, 2026-12-21: with a time, on, an hour before). "Gym" on Fri starts off with Fri 9 AM kept;
  // at 8 AM it pings Fri 7 AM. Break: a zero shift (it pings an hour after the gym started), or the row left off.
  it("turns on an hour before when it gains a time", async () => {
    const a = await signedUp("America/New_York");
    const gym = (await make(a, { text: "Gym", friendIds: [], day: "2026-12-18" })).json<Bubble>();
    expect(gym.reminder).toMatchObject({ on: false, pings: [{ day: "2026-12-18", time: "09:00" }] });
    expect((await change(a, gym.id, { time: "08:00" })).bubble.reminder).toMatchObject({
      on: true,
      pings: [{ day: "2026-12-18", time: "07:00" }],
    });
  });

  // Tim, 2026-12-21: removing the time turns Remind me back off, keeping 9 AM on its day for when it's switched on.
  // Break: the row left on at 9 AM, pinging for a promise that no longer has a time.
  it("turns off when it loses its time", async () => {
    const a = await signedUp("America/New_York");
    const p = await dinner(a);
    expect((await change(a, p.id, { remove: ["time"] })).bubble.reminder).toMatchObject({
      on: false,
      pings: [{ day: "2026-12-18", time: "09:00" }],
    });
  });

  // Tim, 2026-12-21: a ping picked by hand is never changed by code, so gaining or losing a time leaves it and the
  // switch as they are. Break: Thu 8 PM, picked by hand, replaced by the default or switched off.
  it("leaves a ping picked by hand when it gains or loses a time", async () => {
    const a = await signedUp("America/New_York");
    const picked = { pings: [{ day: "2026-12-17", time: "20:00" }] };
    const timed = (await make(a, { friendIds: [], day: "2026-12-18", time: "19:00", reminder: picked })).json<Bubble>();
    const lost = (await change(a, timed.id, { remove: ["time"] })).bubble;
    expect(lost.reminder).toMatchObject({ on: true, pings: [{ day: "2026-12-17", time: "20:00" }] });
    const untimed = (await make(a, { friendIds: [], day: "2026-12-18", reminder: picked })).json<Bubble>();
    const gained = (await change(a, untimed.id, { time: "19:00" })).bubble;
    expect(gained.reminder).toMatchObject({ on: true, pings: [{ day: "2026-12-17", time: "20:00" }] });
    // From /code-review: "the morning of" picked by hand for a promise 4 days off isn't its default (an hour before),
    // and a row switched off keeps its picks too.
    const morning = { pings: [{ day: "2026-12-18", time: "09:00" }] };
    const dinner = (await make(a, { friendIds: [], day: "2026-12-18", time: "19:00", reminder: morning })).json<Bubble>();
    expect((await change(a, dinner.id, { remove: ["time"] })).bubble.reminder).toMatchObject({ on: true, ...morning });
    const off = (await make(a, { friendIds: [], day: "2026-12-18", time: "19:00", reminder: { on: false, ...picked } })).json<Bubble>();
    expect((await change(a, off.id, { remove: ["time"] })).bubble.reminder).toMatchObject({ on: false, ...picked });
  });

  // Tim, 2026-12-21: a choice the user made themselves is never overwritten, so the switch follows the time only until
  // it's flipped by hand (from the Claude review on #764). Break: Remind me switched off for "Dinner" turning back on
  // when its time comes back, or switched on for "Gym" turning off when its time goes again.
  it("keeps Remind me switched by hand as the time comes and goes", async () => {
    const a = await signedUp("America/New_York");
    type WithId = Bubble & { reminder: { id: string } };
    const dinner = (await make(a, { friendIds: [], day: "2026-12-18", time: "19:00" })).json<WithId>();
    await call(a, "PATCH", `/v1/reminders/${dinner.reminder.id}`, { on: false });
    await change(a, dinner.id, { remove: ["time"] });
    expect((await change(a, dinner.id, { time: "19:00" })).bubble.reminder).toMatchObject({
      on: false,
      pings: [{ day: "2026-12-18", time: "18:00" }],
    });
    const gym = (await make(a, { text: "Gym", friendIds: [], day: "2026-12-18" })).json<WithId>();
    await call(a, "PATCH", `/v1/reminders/${gym.reminder.id}`, { on: true });
    await change(a, gym.id, { time: "08:00" });
    expect((await change(a, gym.id, { remove: ["time"] })).bubble.reminder).toMatchObject({
      on: true,
      pings: [{ day: "2026-12-18", time: "09:00" }],
    });
    // Switched off on the New promise card before saving: the card sends on false for a promise with a time.
    const quiet = (await make(a, { friendIds: [], day: "2026-12-18", time: "19:00", reminder: { on: false } })).json<Bubble>();
    await change(a, quiet.id, { remove: ["time"] });
    expect((await change(a, quiet.id, { time: "19:00" })).bubble.reminder).toMatchObject({ on: false });
    // Left as the card starts it (on with a time), the switch still follows the time. Break: every on read as by hand.
    const asStarted = (await make(a, { friendIds: [], day: "2026-12-18", time: "19:00", reminder: { on: true } })).json<Bubble>();
    expect((await change(a, asStarted.id, { remove: ["time"] })).bubble.reminder).toMatchObject({ on: false });
  });

  // A promise for today made at 10 AM with no time keeps "an hour from now" (11 AM) for switching on: still its
  // default, so a time at 6 PM turns it on at 5 PM (from /code-review). Break: 11 AM taken for a pick by hand.
  it("turns on when today's promise gains a time", async () => {
    const a = await signedUp("America/New_York");
    const gym = (await make(a, { text: "Gym", friendIds: [], day: "2026-12-14" })).json<Bubble>();
    expect(gym.reminder).toMatchObject({ on: false, pings: [{ day: "2026-12-14", time: "11:00" }] });
    expect((await change(a, gym.id, { time: "18:00" })).bubble.reminder).toMatchObject({
      on: true,
      pings: [{ day: "2026-12-14", time: "17:00" }],
    });
  });

  // Undo puts back only pings still to come (acceptance: a reminder's pings are in the future). At 10:29:55, a promise
  // for tomorrow with a ping picked for 10:30 today; moved a day on, the ping goes to tomorrow 10:30; undone 8 s later,
  // today's 10:30 has passed. Break: a past ping restored with the row on.
  it("Undo leaves out a ping that passed meanwhile", async () => {
    const a = await signedUp("America/New_York");
    accounts.clock.now = new Date("2026-12-14T15:29:55Z");
    try {
      const soon = { pings: [{ day: "2026-12-14", time: "10:30" }] };
      const p = (await make(a, { friendIds: [], day: "2026-12-15", time: "11:30", reminder: soon })).json<Bubble>();
      const moved = await change(a, p.id, { day: "2026-12-16", reminder: "move", actionId: randomUUID() });
      expect(pingsOf(moved.bubble)).toEqual([{ day: "2026-12-15", time: "10:30" }]);
      accounts.clock.now = new Date("2026-12-14T15:30:03Z");
      const undone = (await call(a, "POST", `/v1/bubbles/${p.id}/undo`, { changeId: moved.changeId })).json<Bubble>();
      expect(undone.reminder).toMatchObject({ on: false, pings: [] });
    } finally {
      accounts.clock.now = new Date("2026-12-14T15:00:00Z");
    }
  });
});

describe("keeping a promise and its reminder", () => {
  const keep = async (a: Signed, id: string) =>
    (await call(a, "POST", `/v1/bubbles/${id}/done`, { actionId: randomUUID() })).json<{ bubble: Bubble; changeId: string }>();

  // Plan: "done marks it done when no ping is left"; Undo puts the keep back, reminder included. Today at 10:30 AM
  // pings at 10:30 (its hour before had passed at 10); at 10:45 that has passed. Break: a kept promise's reminder left
  // not done (it would sit in the tray), or Undo leaving it done.
  it("is done with the promise when no ping is left, and Undo takes that back", async () => {
    const a = await signedUp("America/New_York");
    const p = (await make(a, { friendIds: [], day: "2026-12-14", time: "10:30" })).json<Bubble>();
    accounts.clock.now = new Date("2026-12-14T15:45:00Z");
    try {
      const kept = await keep(a, p.id);
      expect(kept.bubble.reminder).toMatchObject({ done: true });
      const undone = (await call(a, "POST", `/v1/bubbles/${p.id}/undo`, { changeId: kept.changeId })).json<Bubble>();
      expect(undone.reminder).toMatchObject({ done: false });
    } finally {
      accounts.clock.now = new Date("2026-12-14T15:00:00Z");
    }
  });

  // Spec 4 and 7: kept early with a ping still to come, the app asks "Keep your reminder for Fri 6 PM?"; until then the
  // reminder isn't done. Break: done marking it done anyway, so Keep it could never keep it.
  it("isn't done with a ping still to come", async () => {
    const a = await signedUp("America/New_York");
    const p = await dinner(a);
    expect((await keep(a, p.id)).bubble.reminder).toMatchObject({ done: false, pings: [{ day: "2026-12-18", time: "18:00" }] });
  });
});

describe("calling off a promise and its reminder", () => {
  // Acceptance: "a called-off promise's reminder never pings; Undo of the call-off brings its pings back". Break: the
  // pings left (it would ping for a dinner called off), or Undo leaving them gone.
  it("takes its pings away, and Undo brings them back", async () => {
    const a = await signedUp("America/New_York");
    const p = await dinner(a);
    const off = (await call(a, "POST", `/v1/bubbles/${p.id}/call-off`, { actionId: randomUUID() })).json<{ bubble: Bubble; changeId: string }>();
    expect(off.bubble.reminder).toMatchObject({ on: false, pings: [] });
    const undone = (await call(a, "POST", `/v1/bubbles/${p.id}/undo`, { changeId: off.changeId })).json<Bubble>();
    expect(undone.reminder).toMatchObject({ on: true, pings: [{ day: "2026-12-18", time: "18:00", sent: false }] });
  });

  // Calling off one friend's part leaves the dinner on with the other (specs/005-promises), so it still reminds you.
  // Break: any call-off taking the pings.
  it("keeps them while someone's part is still on", async () => {
    const a = await signedUp("America/New_York");
    const noah = (await call(a, "POST", "/v1/friends", { firstName: "Noah", rhythmDays: 14 })).json<{ id: string }>().id;
    const mia = (await call(a, "POST", "/v1/friends", { firstName: "Mia", rhythmDays: 14 })).json<{ id: string }>().id;
    const p = (await make(a, { friendIds: [noah, mia], day: "2026-12-18", time: "19:00" })).json<Bubble>();
    const off = await call(a, "POST", `/v1/bubbles/${p.id}/call-off`, { actionId: randomUUID(), friendIds: [noah] });
    expect(off.json<{ bubble: Bubble }>().bubble.reminder).toMatchObject({ on: true, pings: [{ day: "2026-12-18", time: "18:00" }] });
  });
});

describe("a Yes in the check-in and the promise's reminder", () => {
  // Plan: "done marks it done when no ping is left", however it's kept. Monday's dinner at 7 PM pinged at 6 PM; kept
  // with Yes on Tuesday, nothing is left to ping. Break: the check-in's keep leaving it not done, so a kept promise's
  // reminder would wait in the tray.
  it("is done with the promise", async () => {
    const a = await signedUp("America/New_York");
    const sam = (await call(a, "POST", "/v1/friends", { firstName: "Sam", rhythmDays: 14 })).json<{ id: string }>().id;
    const p = (await make(a, { friendIds: [sam], day: "2026-12-14", time: "19:00" })).json<Bubble>();
    accounts.clock.now = new Date("2026-12-15T15:00:00Z");
    try {
      await call(a, "GET", "/v1/check-in");
      const answered = await call(a, "POST", "/v1/check-in", { actionId: randomUUID(), answers: [{ bubbleId: p.id, friendId: sam, answer: "yes" }] });
      expect(answered.statusCode).toBe(200);
      const done = await pool.query("select done_at is not null as done from reminders where promise_id = $1", [p.id]);
      expect(done.rows).toEqual([{ done: true }]);
    } finally {
      accounts.clock.now = new Date("2026-12-14T15:00:00Z");
    }
  });
});

describe("the promise's reminder after other answers (from /code-review)", () => {
  // Spec "Smaller rules" and the acceptance: a reminder of a promise that's over never pings. "Sam cancelled" on its
  // day ends the dinner (specs/005-promises), so the 6 PM ping goes, as for a call-off. Break: only the call-off route
  // taking the pings, so it pings for a cancelled dinner.
  it("'Sam cancelled' on its day takes the pings away", async () => {
    const a = await signedUp("America/New_York");
    const sam = (await call(a, "POST", "/v1/friends", { firstName: "Sam", rhythmDays: 14 })).json<{ id: string }>().id;
    const p = (await make(a, { friendIds: [sam], day: "2026-12-14", time: "19:00" })).json<Bubble>();
    const cancelled = await call(a, "POST", `/v1/bubbles/${p.id}/friend-cancelled`, { friendId: sam });
    expect(cancelled.json<Bubble>().reminder).toMatchObject({ on: false, pings: [] });
  });

  // The check-in answers rows one by one; Ann's Yes before Zoe's No still ends the dinner, and its reminder is done
  // (plan.md: "done marks it done when no ping is left"). Break: the reminder checked at Ann's Yes, while Zoe's part
  // was still open, and never again.
  it("a Yes and a No in one check-in", async () => {
    const a = await signedUp("America/New_York");
    const ann = (await call(a, "POST", "/v1/friends", { firstName: "Ann", rhythmDays: 14 })).json<{ id: string }>().id;
    const zoe = (await call(a, "POST", "/v1/friends", { firstName: "Zoe", rhythmDays: 14 })).json<{ id: string }>().id;
    const p = (await make(a, { friendIds: [ann, zoe], day: "2026-12-14", time: "19:00" })).json<Bubble>();
    accounts.clock.now = new Date("2026-12-15T15:00:00Z");
    try {
      await call(a, "GET", "/v1/check-in");
      const answers = [
        { bubbleId: p.id, friendId: ann, answer: "yes" },
        { bubbleId: p.id, friendId: zoe, answer: "no" },
      ];
      expect((await call(a, "POST", "/v1/check-in", { actionId: randomUUID(), answers })).statusCode).toBe(200);
      const done = await pool.query("select done_at is not null as done from reminders where promise_id = $1", [p.id]);
      expect(done.rows).toEqual([{ done: true }]);
    } finally {
      accounts.clock.now = new Date("2026-12-14T15:00:00Z");
    }
  });

  // A keep's Undo un-ticks only what that keep ticked: a reminder deleted since stays as it is. Break: Undo of the keep
  // clearing done on a reminder the user has acted on since.
  it("Undo of a keep leaves a reminder deleted since", async () => {
    const a = await signedUp("America/New_York");
    const p = (await make(a, { friendIds: [], day: "2026-12-14", time: "10:30" })).json<Bubble & { reminder: { id: string } }>();
    accounts.clock.now = new Date("2026-12-14T15:45:00Z");
    try {
      const kept = (await call(a, "POST", `/v1/bubbles/${p.id}/done`, { actionId: randomUUID() })).json<{ changeId: string }>();
      await call(a, "DELETE", `/v1/reminders/${p.reminder.id}`);
      await call(a, "POST", `/v1/bubbles/${p.id}/undo`, { changeId: kept.changeId });
      const done = await pool.query("select done_at is not null as done from reminders where id = $1", [p.reminder.id]);
      expect(done.rows).toEqual([{ done: true }]);
    } finally {
      accounts.clock.now = new Date("2026-12-14T15:00:00Z");
    }
  });

  // The reminder's own Undo (New day, done) ends with a change since (S3, "Undo only with no change since"); a call-off
  // that takes its pings is one. Break: the reminder's Undo putting back pings for a dinner called off.
  it("a call-off ends the reminder's own Undo", async () => {
    const a = await signedUp("America/New_York");
    const p = (await dinner(a)) as Bubble & { reminder: { id: string } };
    const actionId = randomUUID();
    await call(a, "POST", `/v1/reminders/${p.reminder.id}/new-day`, { actionId, day: "2026-12-16" });
    await call(a, "POST", `/v1/bubbles/${p.id}/call-off`, { actionId: randomUUID() });
    const undo = await call(a, "POST", `/v1/reminders/${p.reminder.id}/undo`, { actionId });
    expect(undo.json()).toEqual({ error: "nothing_to_undo" });
  });
});

describe("the tray and a promise's reminder", () => {
  // Spec decision 2: a promise's reminder shows only as its bell, and gets a tray row once the promise is kept and you
  // chose Keep it (the app sends nothing for Keep it). Dinner today at 7 PM pings at 6 PM; kept at 10 AM. Break: a
  // promise's reminder never in the tray (Keep it would lose it), or in it before the promise is kept (listed twice).
  it("has it only once the promise is kept with a ping to come", async () => {
    const a = await signedUp("America/New_York");
    const p = (await make(a, { text: "Dinner with Noah", friendIds: [], day: "2026-12-14", time: "19:00" })).json<Bubble>();
    const tray = async () => (await call(a, "GET", "/v1/today")).json<{ reminders: { what: string }[] }>().reminders;
    expect(await tray()).toEqual([]);
    await call(a, "POST", `/v1/bubbles/${p.id}/done`, { actionId: randomUUID() });
    expect((await tray()).map((r) => r.what)).toEqual(["Dinner with Noah"]);
    // Switched off from its card after Keep it, it leaves the tray (from the Claude review on #591).
    await call(a, "PATCH", `/v1/reminders/${(p as Bubble & { reminder: { id: string } }).reminder.id}`, { on: false });
    expect(await tray()).toEqual([]);
  });

  // From the Claude review on #591: a reminder switched off never pings, so keeping its promise early marks it done,
  // with no "Keep your reminder?" and no tray row. Break: on ignored (a ping still to come keeps it open, and it shows
  // in the tray though it was turned off).
  it("doesn't have one switched off", async () => {
    const a = await signedUp("America/New_York");
    const p = (await make(a, { text: "Lunch with Ava", friendIds: [], day: "2026-12-14", time: "19:00" })).json<
      Bubble & { reminder: { id: string } }
    >();
    await call(a, "PATCH", `/v1/reminders/${p.reminder.id}`, { on: false });
    await call(a, "POST", `/v1/bubbles/${p.id}/done`, { actionId: randomUUID() });
    const done = await pool.query("select done_at is not null as done from reminders where id = $1", [p.reminder.id]);
    const tray = (await call(a, "GET", "/v1/today")).json<{ reminders: { what: string }[] }>().reminders;
    expect([done.rows, tray]).toEqual([[{ done: true }], []]);
  });
});
