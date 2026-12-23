import { randomUUID } from "node:crypto";
import pg from "pg";
import { afterAll, afterEach, beforeAll, describe, expect, it } from "vitest";
import { testAccounts, type TestAccounts } from "../support/accounts.js";
import { promiseHelpers } from "../support/promises.js";

// POST /v1/bubbles (specs/005-promises, "The API"). Every expected answer comes from the spec: a promise's first day,
// each friend promised that day, Kept your word on offer only when made ahead, stars per friend at the doubled values.
const pool = new pg.Pool({ connectionString: process.env.DATABASE_URL, max: 2 });
let accounts: TestAccounts;
const { call, signedUp, friend, make } = promiseHelpers(() => accounts);
const someone = randomUUID();

beforeAll(async () => {
  accounts = await testAccounts(pool);
  // Thursday 10 December 2026, 10 am in Paris.
  accounts.clock.now = new Date("2026-12-10T09:00:00Z");
});

afterEach(() => {
  accounts.clock.now = new Date("2026-12-10T09:00:00Z");
});

afterAll(async () => {
  await accounts.app.close();
  await pool.end();
});

describe("POST /v1/bubbles", () => {
  it("is 404 before your account exists", async () => {
    const account = await accounts.account();
    expect((await make(account, { day: "2026-12-12", friendIds: [someone] })).statusCode).toBe(404);
  });

  // Break: friends missing from the promise, the first day or promised-on date not set (no bonus on offer), or the
  // place dropped.
  it("makes a promise with several friends, each promised today, the bonus on offer", async () => {
    const a = await signedUp("Europe/Paris");
    const sam = await friend(a, "Sam");
    const priya = await friend(a, "Priya");
    const res = await make(a, { day: "2026-12-12", time: "18:00", place: "The park", friendIds: [sam, priya] });
    expect(res.statusCode).toBe(201);
    expect(res.json()).toMatchObject({
      kind: "promise",
      text: "Basketball",
      countsAs: "meet_up",
      stars: 80,
      day: "2026-12-12",
      time: "18:00",
      state: "open",
      place: "The park",
      firstDay: "2026-12-12",
      keptYourWord: true,
      bonusStars: 40,
      makesUpForBubbleId: null,
      friends: [
        { id: sam, shortName: "Sam", state: "open", doneOn: null },
        { id: priya, shortName: "Priya", state: "open", doneOn: null },
      ],
    });
  });

  // "A promise is always for a friend" (Tim, 2026-12-22). Break: a promise with nobody on it saved, by hand or from a
  // chat card, which is saved here too.
  it("refuses a promise with nobody on it, and saves nothing", async () => {
    const a = await signedUp("Europe/Paris");
    const res = await make(a, { text: "Go for a run", countsAs: "play", day: "2026-12-11", friendIds: [] });
    expect([res.statusCode, res.json()]).toEqual([400, { error: "no_friend" }]);
    expect((await call(a, "GET", "/v1/today")).json<{ days: { bubbles: unknown[] }[] }>().days.flatMap((d) => d.bubbles)).toEqual([]);
  });

  // Spec F4: "A promise made on its own day earns the normal stars."
  it("offers no bonus on a promise made on its day", async () => {
    const a = await signedUp("Europe/Paris");
    const res = await make(a, { day: "2026-12-10", friendIds: [await friend(a, "Sam")] });
    expect(res.json()).toMatchObject({ keptYourWord: false });
  });

  // Decision 6. Break: a resend making a second promise, or answering 409 to your own retry.
  it("answers a resend with the promise already made, and makes one", async () => {
    const a = await signedUp("Europe/Paris");
    const sam = await friend(a, "Sam");
    const id = randomUUID();
    const first = await make(a, { id, day: "2026-12-10", friendIds: [sam] });
    const again = await make(a, { id, day: "2026-12-10", friendIds: [sam] });
    expect([first.statusCode, again.statusCode]).toEqual([201, 200]);
    expect(again.json()).toEqual(first.json());
    const today = (await call(a, "GET", "/v1/today")).json<{ days: { bubbles: { id: string }[] }[] }>();
    expect(today.days[0]?.bubbles.map((b) => b.id)).toEqual([id]);
  });

  // Break: "today" taken in UTC. 11:30 pm on Thursday in UTC is Friday in Tokyo, so Thursday is past there.
  it("refuses a day already past in your time zone", async () => {
    accounts.clock.now = new Date("2026-12-10T23:30:00Z");
    const a = await signedUp("Asia/Tokyo");
    expect((await make(a, { day: "2026-12-10" })).json()).toEqual({ error: "past_day" });
    expect((await make(a, { day: "2026-12-11" })).statusCode).toBe(201);
  });

  // Break: a limit from the spec not checked by the server.
  it.each([
    ["six friends", { friendIds: ["a", "b", "c", "d", "e", "f"] }],
    ["the same friend twice", { friendIds: [someone, someone.toUpperCase()] }],
    ["a NUL character", { text: "Basket\u0000ball" }],
    ["a place on a Text", { countsAs: "text", place: "The park" }],
    ["41 characters of text", { text: "a".repeat(41) }],
    ["a time that isn't one", { time: "25:00" }],
    ["no countsAs", { countsAs: undefined }],
  ])("refuses %s", async (_case, body) => {
    const a = await signedUp("Europe/Paris");
    expect((await make(a, { day: "2026-12-12", ...body })).statusCode).toBe(400);
  });

  // Spec F1, two accounts. Break: a friend check not scoped to you, or an id check that reads or changes A's promise.
  it("never lets B name A's friend or take A's promise id", async () => {
    const a = await signedUp("Europe/Paris");
    const b = await signedUp("Europe/Paris");
    const sam = await friend(a, "Sam");
    const id = randomUUID();
    await make(a, { id, day: "2026-12-12", friendIds: [sam] });
    expect((await make(b, { day: "2026-12-12", friendIds: [sam] })).statusCode).toBe(404);
    expect((await make(b, { day: "2026-12-12", friendIds: ["not-an-id"] })).statusCode).toBe(404);
    const taken = await make(b, { id, text: "Mine now", day: "2026-12-12" });
    // Nor is a nudge's id a resend of a promise. Break: answering 200 with the nudge, as if the promise were saved.
    const nudge = await pool.query<{ id: string }>("insert into bubbles (kind, nudge_type, text, counts_as, due_on) values ('nudge', 'rhythm', 'Hi', 'text', '2026-12-14') returning id");
    await pool.query("insert into bubble_members (bubble_id, user_id, friend_id) values ($1, $2, $3)", [nudge.rows[0]?.id, a.id, sam]);
    expect((await make(a, { id: nudge.rows[0]?.id, day: "2026-12-12", friendIds: [sam] })).statusCode).toBe(409);
    expect([taken.statusCode, taken.json()]).toEqual([409, { error: "id_taken" }]);
    const aToday = (await call(a, "GET", "/v1/today")).json<{ days: { bubbles: { text: string }[] }[] }>();
    expect(aToday.days[2]?.bubbles.map((x) => x.text)).toEqual(["Basketball"]);
  });
});
