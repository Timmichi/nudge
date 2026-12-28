import { randomUUID } from "node:crypto";
import pg from "pg";
import { afterAll, beforeAll, beforeEach, describe, expect, it } from "vitest";
import type { Apns, Note } from "../../src/modules/reminders/apns.js";
import { sendPings } from "../../src/modules/reminders/pings.js";
import { testAccounts, type TestAccounts } from "../support/accounts.js";
import { promiseHelpers, type Signed } from "../support/promises.js";

// A promise for a part of the day (specs/012-reminders, point 7 and "Smaller rules"), on the real database. Expected
// answers from the spec, on Mon Dec 14 2026 at 10 AM in New York.
const pool = new pg.Pool({ connectionString: process.env.DATABASE_URL, max: 4 });
let accounts: TestAccounts;
const { call, signedUp, make } = promiseHelpers(() => accounts);

beforeAll(async () => {
  accounts = await testAccounts(pool);
});
beforeEach(() => {
  accounts.clock.now = new Date("2026-12-14T15:00:00Z");
});
afterAll(async () => {
  await accounts.app.close();
  await pool.end();
});

interface Bubble {
  id: string;
  day: string;
  time: string | null;
  partOfDay: string | null;
  label: string;
  reminder: { id: string; on: boolean; pings: { day: string; time: string }[]; byHand?: { times: boolean; switch: boolean } } | null;
}
const FRI = "2026-12-18";
// "evening, on: 18 17:00"
const said = ({ time, partOfDay, reminder }: Bubble) =>
  `${time ?? partOfDay ?? "any time"}, ${reminder?.on ? "on" : "off"}:${(reminder?.pings ?? []).map((p) => ` ${p.day.slice(8)} ${p.time}`).join("")}`;
const dinner = async (who: Signed, body: object = { partOfDay: "evening" }): Promise<Bubble> => {
  const made = await make(who, { text: "Dinner with Noah", day: FRI, ...body });
  expect(made.statusCode).toBe(201);
  return made.json<Bubble>();
};
const change = async (who: Signed, id: string, body: object) => {
  const answer = await call(who, "PATCH", `/v1/bubbles/${id}`, { actionId: randomUUID(), ...body });
  expect(answer.statusCode).toBe(200);
  return answer.json<{ bubble: Bubble; changeId?: string }>();
};
const undo = async (who: Signed, id: string, changeId: string | undefined) => (await call(who, "POST", `/v1/bubbles/${id}/undo`, { changeId })).json<Bubble>();
const pickReminder = async (who: Signed, promise: Bubble, body: object) => { expect((await call(who, "PATCH", `/v1/reminders/${promise.reminder?.id ?? ""}`, body)).statusCode).toBe(200); };

describe("a promise for a part of the day", () => {
  // Break: the part not saved, or its reminder left at 9 AM or off.
  it("is saved with its reminder at that part's time", async () => {
    const a = await signedUp("America/New_York");
    const made = await dinner(a);
    expect(made).toMatchObject({ time: null, partOfDay: "evening", label: "Promise · Evening" });
    expect(said(made)).toBe("evening, on: 18 17:00");
    expect(said(await dinner(a, { partOfDay: "morning" }))).toBe("morning, on: 18 09:00");
    // One with neither, as every promise made before this and every one from an older app: no reminder to come.
    expect(await dinner(a, {})).toMatchObject({ partOfDay: null, label: "Promise", reminder: { on: false } });
  });

  // Break: both saved (the database would refuse it with a 500), or one of them picked quietly.
  it("refuses a time and a part of the day together", async () => {
    const a = await signedUp("America/New_York");
    const both = { time: "19:00", partOfDay: "evening" };
    expect((await make(a, { day: FRI, ...both })).json()).toEqual({ error: "bad_request" });
    const { id } = await dinner(a);
    expect((await call(a, "PATCH", `/v1/bubbles/${id}`, both)).json()).toEqual({ error: "bad_request" });
    expect((await call(a, "PATCH", `/v1/bubbles/${id}`, { partOfDay: "morning", remove: ["partOfDay"] })).statusCode).toBe(400);
    expect((await make(a, { day: FRI, partOfDay: "night" })).statusCode).toBe(400);
  });

  // "A time and a part of the day replace each other", and the reminder follows. Break: stuck on Evening once it's
  // picked, or the reminder left where the last choice had it.
  it("changes between a part, a time and neither, and its reminder follows", async () => {
    const a = await signedUp("America/New_York");
    const { id } = await dinner(a);
    const after = async (body: object) => said((await change(a, id, body)).bubble);
    expect(await after({ time: "19:30" })).toBe("19:30, on: 18 18:30");
    expect(await after({ partOfDay: "afternoon" })).toBe("afternoon, on: 18 13:00");
    expect(await after({ partOfDay: "morning" })).toBe("morning, on: 18 09:00");
    expect(await after({ remove: ["partOfDay"] })).toBe("any time, off: 18 09:00");
    expect(await after({ partOfDay: "evening" })).toBe("evening, on: 18 17:00");
  });

  // An app from before parts knows only the time. Break: changing the words, or saying there's no time, wiping the evening.
  it("keeps the evening when an older app changes something else", async () => {
    const a = await signedUp("America/New_York");
    const { id } = await dinner(a);
    expect(said((await change(a, id, { text: "Dinner at Noah's" })).bubble)).toBe("evening, on: 18 17:00");
    expect(said((await change(a, id, { remove: ["time"] })).bubble)).toBe("evening, on: 18 17:00");
    expect(said((await change(a, id, { time: "20:00" })).bubble)).toBe("20:00, on: 18 19:00");
  });

  // "A reminder you changed by hand is never changed by code." Break: Fri 6 PM, or the switch, put back by a new choice.
  it("leaves a reminder changed by hand", async () => {
    const a = await signedUp("America/New_York");
    const picked = await dinner(a);
    await pickReminder(a, picked, { pings: [{ day: FRI, time: "18:00" }] });
    expect(said((await change(a, picked.id, { partOfDay: "morning" })).bubble)).toBe("morning, on: 18 18:00");
    expect(said((await change(a, picked.id, { remove: ["partOfDay"] })).bubble)).toBe("any time, on: 18 18:00");
    // Put back to its usual time, it's the usual one again (Tim, 2026-12-27).
    const back = await dinner(a);
    await pickReminder(a, back, { pings: [{ day: FRI, time: "18:00" }] });
    await pickReminder(a, back, { pings: [{ day: FRI, time: "17:00" }] });
    expect(said((await change(a, back.id, { partOfDay: "morning" })).bubble)).toBe("morning, on: 18 09:00");
    const off = await dinner(a);
    await pickReminder(a, off, { on: false });
    expect((await change(a, off.id, { partOfDay: "afternoon" })).bubble.reminder?.on).toBe(false);
  });

  // The card says a new time of day's reminder before it's saved, from what you changed yourself. Break: a reminder that is
  // off only because its time had gone by read as switched off by you, so the card says "No reminder" for Evening's 5 PM.
  it("says whether you changed the reminder's times or its switch", async () => {
    const a = await signedUp("America/New_York");
    const promise = await dinner(a);
    expect(promise.reminder?.byHand).toEqual({ times: false, switch: false });
    const changed = async (body: object) =>
      (await call(a, "PATCH", `/v1/reminders/${promise.reminder?.id ?? ""}`, body)).json<Bubble["reminder"]>()?.byHand;
    expect(await changed({ pings: [{ day: FRI, time: "18:00" }] })).toEqual({ times: true, switch: false });
    expect(await changed({ pings: [{ day: FRI, time: "17:00" }] })).toEqual({ times: false, switch: false });
    expect(await changed({ on: false })).toEqual({ times: false, switch: true });
    // Morning, promised at 2 PM the same day: 9 AM has gone by and there is nothing to come.
    accounts.clock.now = new Date("2026-12-14T19:00:00Z");
    const late = await dinner(a, { day: "2026-12-14", partOfDay: "morning" });
    expect(late.reminder).toMatchObject({ on: false, pings: [], byHand: { times: false, switch: false } });
    const evening = (await change(a, late.id, { partOfDay: "evening" })).bubble;
    expect(said(evening)).toBe("evening, on: 14 17:00");
    expect(evening.reminder?.byHand).toEqual({ times: false, switch: false });
    // An hour from when it was made, 3 PM, is still nobody's pick at 2:30 PM.
    const anyTime = await dinner(a, { day: "2026-12-14", partOfDay: undefined });
    accounts.clock.now = new Date("2026-12-14T19:30:00Z");
    const [read] = (await call(a, "GET", "/v1/today")).json<{ days: { bubbles: Bubble[] }[] }>().days.flatMap((d) => d.bubbles).filter((b) => b.id === anyTime.id);
    expect(read?.reminder).toMatchObject({ pings: [{ time: "15:00" }], byHand: { times: false, switch: false } });
    // One made by hand belongs to no promise, so it has nothing to say.
    const own = await call(a, "POST", "/v1/reminders", { actionId: randomUUID(), what: "Buy milk" });
    expect(own.statusCode).toBe(201);
    expect(own.json()).not.toHaveProperty("byHand");
  });

  // "Evening on another day reminds you at 5 PM that day", a week before too when it's over 7 days ahead; one you picked
  // moves by as many days. Break: one moved to tonight after 5 PM left with none, one moved far ahead without its week
  // before, or Undo losing the old one.
  it("reminds at its own time on the day it moves to, and Undo puts it back", async () => {
    const a = await signedUp("America/New_York");
    accounts.clock.now = new Date("2026-12-15T01:00:00Z"); // Monday 8 PM
    const tonight = await dinner(a, { day: "2026-12-15", partOfDay: "evening" });
    const toFriday = await change(a, tonight.id, { day: FRI });
    expect(said(toFriday.bubble)).toBe("evening, on: 18 17:00");
    expect(said(await undo(a, tonight.id, toFriday.changeId))).toBe("evening, on: 15 17:00");
    expect(said((await change(a, tonight.id, { day: "2026-12-28" })).bubble)).toBe("evening, on: 21 09:00 28 17:00");
    expect(said((await change(a, tonight.id, { day: "2026-12-14" })).bubble)).toBe("evening, on: 14 21:00");
    const picked = await dinner(a);
    await pickReminder(a, picked, { pings: [{ day: FRI, time: "22:00" }] });
    expect(said((await change(a, picked.id, { day: "2026-12-16" })).bubble)).toBe("evening, on: 16 22:00");
  });

  // Break: a moved promise's Undo giving back its day without its evening, when the same change set a time.
  it("comes back with its evening after Undo", async () => {
    const a = await signedUp("America/New_York");
    const { id } = await dinner(a);
    const moved = await change(a, id, { day: "2026-12-19", time: "20:00" });
    expect(said(moved.bubble)).toBe("20:00, on: 19 19:00");
    const back = await undo(a, id, moved.changeId);
    expect(back.day).toBe(FRI);
    expect(said(back)).toBe("evening, on: 18 17:00");
  });

  // Break: a promise restored from Recently deleted without its evening or its reminder.
  it("comes back from Recently deleted as it was", async () => {
    const a = await signedUp("America/New_York");
    const { id } = await dinner(a);
    expect((await call(a, "DELETE", `/v1/bubbles/${id}`)).statusCode).toBe(204);
    expect(said((await call(a, "POST", `/v1/bubbles/${id}/restore`)).json<Bubble>())).toBe("evening, on: 18 17:00");
  });

  // Break: promising a nudge for an evening without its reminder, or the nudge Undo gives back still holding the evening
  // (the database refuses a nudge with one).
  it("is what a nudge can be promised for, and Undo gives the nudge back", async () => {
    const a = await signedUp("America/New_York");
    const friendId = (await call(a, "POST", "/v1/friends", { firstName: "Leo" })).json<{ id: string }>().id;
    const nudge = await pool.query<{ id: string }>(
      "insert into bubbles (kind, nudge_type, text, counts_as, day) values ('nudge', 'just_in_time', 'Ask Leo how the race went', 'text', '2026-12-14') returning id",
    );
    const id = nudge.rows[0]?.id ?? "";
    await pool.query("insert into bubble_members (bubble_id, user_id, friend_id) values ($1, $2, $3)", [id, a.id, friendId]);
    const promise = (body: object) => call(a, "POST", `/v1/bubbles/${id}/promise`, { day: FRI, actionId: randomUUID(), ...body });
    expect((await promise({ time: "19:00", partOfDay: "evening" })).statusCode).toBe(400);
    const promised = (await promise({ partOfDay: "evening" })).json<Bubble & { changeId: string }>();
    expect(said(promised)).toBe("evening, on: 18 17:00");
    expect(await undo(a, id, promised.changeId)).toMatchObject({ kind: "nudge", partOfDay: null });
  });

  // Break: Pick a new day ignoring the evening, or saving both.
  it("is what a missed one's new day can have", async () => {
    const a = await signedUp("America/New_York");
    const { id } = await dinner(a, { day: "2026-12-14", partOfDay: "evening" });
    expect((await call(a, "POST", `/v1/bubbles/${id}/call-off`, { actionId: randomUUID(), countsAsBroken: true })).statusCode).toBe(200);
    const newDay = (body: object) => call(a, "POST", `/v1/bubbles/${id}/new-day`, { id: randomUUID(), day: FRI, ...body });
    expect((await newDay({ time: "19:00", partOfDay: "evening" })).json()).toEqual({ error: "bad_request" });
    const made = await newDay({ partOfDay: "afternoon" });
    expect(made.statusCode).toBe(201);
    expect(said(made.json<Bubble>())).toBe("afternoon, on: 18 13:00");
  });

  // "A part of the day goes where its reminder comes." Break: Coming up listing Friday evening under Friday 6 PM.
  it("sits among the day's times in Coming up", async () => {
    const a = await signedUp("America/New_York");
    await dinner(a, { text: "Any time" });
    await dinner(a, { text: "At 6", time: "18:00" });
    await dinner(a, { text: "Evening", partOfDay: "evening" });
    const { days } = (await call(a, "GET", "/v1/coming-up")).json<{ days: { items: { promise?: { text: string } }[] }[] }>();
    expect(days[0]?.items.flatMap((item) => (item.promise ? [item.promise.text] : []))).toEqual(["Evening", "At 6", "Any time"]);
  });

  // Break: the notification saying only "Today" when you said Evening, or a time you never picked.
  it("says the part of the day in its notification", async () => {
    const a = await signedUp("America/New_York");
    const notes: Note[] = [];
    const phone: Apns = { send: (_device, note) => Promise.resolve(void notes.push(note)).then(() => ({ status: "sent" as const })), close: () => undefined };
    expect((await call(a, "POST", "/v1/devices", { token: randomUUID().replaceAll("-", "").repeat(2), environment: "sandbox" })).statusCode).toBe(204);
    await pool.query("update reminder_pings set sent_at = coalesce(sent_at, now())");
    const today = await dinner(a, { day: "2026-12-14" });
    await pickReminder(a, today, { on: true, pings: [{ day: "2026-12-14", time: "17:00" }] });
    await dinner(a, { partOfDay: "evening", reminder: { pings: [{ day: "2026-12-14", time: "17:00" }] } });
    await change(a, today.id, { partOfDay: "evening" });
    await sendPings(pool, phone, new Date("2026-12-14T22:00:20Z"));
    expect(notes.map((note) => note.body).sort()).toEqual(["Fri evening", "This evening"]);
  });
});

describe("GET /v1/reminders/default-pings with a part of the day", () => {
  // The card shows it before saving. Break: the part ignored (9 AM shown, 5 PM saved), or taken for a reminder card.
  it("answers that part's time", async () => {
    const a = await signedUp("America/New_York");
    const ask = (query: string) => call(a, "GET", `/v1/reminders/default-pings?${query}`);
    expect((await ask(`for=promise&day=${FRI}&partOfDay=evening`)).json()).toEqual({ pings: [{ day: FRI, time: "17:00" }] });
    expect((await ask(`for=promise&day=${FRI}&partOfDay=evening&time=19:00`)).statusCode).toBe(400);
    expect((await ask(`for=reminder&day=${FRI}&partOfDay=evening`)).statusCode).toBe(400);
  });
});
