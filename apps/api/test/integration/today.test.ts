import { randomUUID } from "node:crypto";
import pg from "pg";
import { afterAll, afterEach, beforeAll, describe, expect, it } from "vitest";
import { testAccounts, type TestAccounts } from "../support/accounts.js";

// GET /v1/today (specs/004-today, "Proposal 2"). Bubbles are made in F4 and F5, so the tests write them in the
// database directly; the order itself is the rule test's job (src/rules/today.test.ts), so these check what the route
// adds: your own bubbles only, your time zone, the 7 days, done bubbles and the strip's counts.
const pool = new pg.Pool({ connectionString: process.env.DATABASE_URL, max: 2 });
let accounts: TestAccounts;

beforeAll(async () => {
  accounts = await testAccounts(pool);
});

afterEach(() => {
  accounts.clock.now = null;
});

afterAll(async () => {
  await accounts.app.close();
  await pool.end();
});

async function signedUp(timeZone: string): Promise<{ id: string; authorization: string }> {
  const account = await accounts.account();
  await accounts.app.inject({
    method: "PUT",
    url: "/v1/me",
    headers: { authorization: account.authorization },
    payload: { timeZone },
  });
  return account;
}

async function friend(authorization: string, name: string, lastName?: string, contactId?: string): Promise<string> {
  const res = await accounts.app.inject({
    method: "POST",
    url: "/v1/friends",
    headers: { authorization },
    payload: { firstName: name, lastName, contactId, rhythmDays: 14 },
  });
  return res.json<{ id: string }>().id;
}

interface NewBubble {
  kind: "nudge" | "promise";
  nudgeType?: string;
  text: string;
  countsAs?: string;
  day?: string;
  time?: string;
  state?: "open" | "done";
  doneOn?: string;
  // Minutes after a fixed moment: when it arrived.
  at?: number;
}

async function bubble(userId: string, friendId: string, b: NewBubble): Promise<string> {
  const made = await pool.query<{ id: string }>(
    `insert into bubbles (kind, nudge_type, text, counts_as, day, time, created_at, first_day, promised_counts_as, due_on)
     values ($1, $2, $3, $4, $5, $6, timestamptz '2026-12-01T00:00:00Z' + make_interval(mins => $7),
             case when $1 = 'promise' then $5::date end, case when $1 = 'promise' then $4 end,
             case when $2 = 'rhythm' then $5::date end) returning id`,
    [b.kind, b.nudgeType ?? null, b.text, b.countsAs ?? "text", b.day ?? null, b.time ?? null, b.at ?? 0],
  );
  await pool.query(
    "insert into bubble_members (bubble_id, user_id, friend_id, state, done_on) values ($1, $2, $3, $4, $5)",
    [made.rows[0]?.id, userId, friendId, b.state ?? "open", b.doneOn ?? null],
  );
  return made.rows[0]?.id ?? "";
}

interface Shown {
  daysLate?: number;
  text: string;
  state: string;
  keptYourWord: boolean;
  bonusStars: number;
  firstDay: string | null;
  friends: { id: string; shortName: string; contactId?: string; state: string; doneOn: string | null; rhythmDueOn?: string }[];
  label: string;
  line: string | null;
  stars: number;
  friend: { id: string; name: string; contactId?: string };
}
interface Day {
  date: string;
  name: string;
  bubbles: Shown[];
  friends: { id: string; name: string; contactId?: string; count: number }[];
  done: number;
  total: number;
}
interface Answer {
  hasFriends: boolean;
  days: Day[];
}

const open = (day: Day | undefined): string[] =>
  (day?.bubbles ?? []).filter((b) => b.state === "open").map((b) => b.text);
const done = (day: Day | undefined): string[] =>
  (day?.bubbles ?? []).filter((b) => b.state === "done").map((b) => b.text);

const today = async (authorization: string): Promise<Answer> =>
  (await accounts.app.inject({ method: "GET", url: "/v1/today", headers: { authorization } })).json<Answer>();

describe("GET /v1/today", () => {
  it("is 404 before your account exists", async () => {
    const account = await accounts.account();
    const res = await accounts.app.inject({
      method: "GET",
      url: "/v1/today",
      headers: { authorization: account.authorization },
    });
    expect(res.statusCode).toBe(404);
  });

  // Break: Today asking a new user and a friend with a quiet day the same question.
  it("says whether you have friends", async () => {
    const a = await signedUp("Europe/Paris");
    expect((await today(a.authorization)).hasFriends).toBe(false);
    await friend(a.authorization, "Sam");
    expect((await today(a.authorization)).hasFriends).toBe(true);
  });

  // Break: a nudge you can leave alone counted before it's done, so the day never reads finished without it, or left out
  // once it is.
  it("counts Nudge's own bubble only once you've done it", async () => {
    accounts.clock.now = new Date("2026-12-08T09:00:00Z");
    const a = await signedUp("Europe/Paris");
    const sam = await friend(a.authorization, "Sam");
    const mia = await friend(a.authorization, "Mia");
    await bubble(a.id, sam, { kind: "promise", text: "Send the photos", day: "2026-12-08", at: 1 });
    await bubble(a.id, sam, { kind: "promise", text: "Call about the trip", countsAs: "call", day: "2026-12-08", at: 2 });
    const left = { kind: "nudge", nudgeType: "just_in_time", text: "Ask how the interview went", day: "2026-12-08", at: 3 } as const;
    const nudge = await bubble(a.id, mia, left);

    const [before] = (await today(a.authorization)).days;
    expect(open(before)).toContain("Ask how the interview went");
    expect(before?.friends).toContainEqual({ id: mia, name: "Mia", count: 1 });
    expect([before?.done, before?.total]).toEqual([0, 2]);

    const res = await accounts.app.inject({
      method: "POST",
      url: `/v1/bubbles/${nudge}/done`,
      headers: { authorization: a.authorization },
      payload: { actionId: randomUUID() },
    });
    expect(res.statusCode).toBe(200);
    const [after] = (await today(a.authorization)).days;
    expect([after?.done, after?.total]).toEqual([1, 3]);
  });

  // Break: a nudge you promised still counted as optional, so the day reads "1 / 1" with a promise left to keep.
  it("counts Nudge's own bubble from the moment you promise it", async () => {
    accounts.clock.now = new Date("2026-12-08T09:00:00Z");
    const a = await signedUp("Europe/Paris");
    const mia = await friend(a.authorization, "Mia");
    const left = { kind: "nudge", nudgeType: "just_in_time", text: "Ask how the interview went", day: "2026-12-08", at: 1 } as const;
    const nudge = await bubble(a.id, mia, left);

    const res = await accounts.app.inject({
      method: "POST",
      url: `/v1/bubbles/${nudge}/promise`,
      headers: { authorization: a.authorization },
      payload: { actionId: randomUUID(), day: "2026-12-08" },
    });
    expect(res.statusCode).toBe(200);
    const [day] = (await today(a.authorization)).days;
    expect([day?.done, day?.total]).toEqual([0, 1]);
  });

  // Break: a wrong filter (a later promise or yesterday's done bubble on today's board), done bubbles left out of the
  // count, a day missing, or the server's order not reaching the answer.
  it("shows each of the 7 days in order, what you did today, and the strip's counts", async () => {
    // Tuesday 8 December 2026, 10 am in Paris.
    accounts.clock.now = new Date("2026-12-08T09:00:00Z");
    const a = await signedUp("Europe/Paris");
    const sam = await friend(a.authorization, "Sam");
    const leo = await friend(a.authorization, "Leo");
    await bubble(a.id, leo, { kind: "nudge", nudgeType: "rhythm", text: "Ask about the new job", day: "2026-12-08", at: 1 });
    await bubble(a.id, sam, { kind: "promise", text: "Bring some soup", countsAs: "give", day: "2026-12-08", at: 2 });
    await bubble(a.id, sam, {
      kind: "promise",
      text: "Basketball at the park",
      countsAs: "meet_up",
      day: "2026-12-08",
      time: "18:00",
      at: 3,
    });
    await bubble(a.id, sam, { kind: "promise", text: "Call about the trip", countsAs: "call", day: "2026-12-10" });
    await bubble(a.id, leo, { kind: "promise", text: "Send a quick text", day: "2026-12-08", state: "done", doneOn: "2026-12-08" });
    await bubble(a.id, leo, { kind: "promise", text: "Old one", day: "2026-12-07", state: "done", doneOn: "2026-12-07" });

    const { days } = await today(a.authorization);
    expect(days.map((d) => d.date)).toEqual([
      "2026-12-08", "2026-12-09", "2026-12-10", "2026-12-11", "2026-12-12", "2026-12-13", "2026-12-14",
    ]);
    const [tue, , thu] = days;
    expect(tue?.bubbles.filter((b) => b.state === "open").map((b) => [b.text, b.label, b.stars])).toEqual([
      // The spec's star values: meet up 40, give 40, text 10.
      ["Basketball at the park", "Promise · 6 PM", 40],
      ["Bring some soup", "Promise", 40],
      ["Ask about the new job", "Rhythm · due today", 10],
    ]);
    expect(tue?.bubbles[2]?.line).toBe("This, or any catch-up today");
    expect(done(tue)).toEqual(["Send a quick text"]);
    expect(tue && { ...tue, bubbles: [] }).toEqual({
      date: "2026-12-08",
      name: "Tue",
      bubbles: [],
      friends: [
        { id: sam, name: "Sam", count: 2 },
        { id: leo, name: "Leo", count: 2 },
      ],
      done: 1,
      total: 4,
    });
    // A later day: only its promises, nothing done, and its own faces.
    expect(open(thu)).toEqual(["Call about the trip"]);
    expect(done(thu)).toEqual([]);
    expect(thu?.friends).toEqual([{ id: sam, name: "Sam", count: 1 }]);
    expect(open(days[1])).toEqual([]);
  });

  // The nightly job's nudges for tomorrow, made in the hour before 3 AM, wait for their day. Break: the job's early
  // nudge shown ahead of time, on the board or in the pill.
  it("keeps the job's early nudges back until their day", async () => {
    // 2:30 AM on Wednesday in Paris: still Tuesday's board.
    accounts.clock.now = new Date("2026-12-09T01:30:00Z");
    const a = await signedUp("Europe/Paris");
    const leo = await friend(a.authorization, "Leo");
    await bubble(a.id, leo, { kind: "nudge", nudgeType: "rhythm", text: "Call Leo", day: "2026-12-09" });
    const { days } = await today(a.authorization);
    expect(open(days[0])).toEqual([]);
    expect(days[1] && { open: open(days[1]), friends: days[1].friends, total: days[1].total }).toEqual({ open: [], friends: [], total: 0 });
  });

  // Break: "today" taken from the server's clock in UTC instead of your time zone.
  it("follows your time zone", async () => {
    // 11:30 pm on Tuesday in UTC is already Wednesday morning in Tokyo.
    accounts.clock.now = new Date("2026-12-08T23:30:00Z");
    const a = await signedUp("Asia/Tokyo");
    const sam = await friend(a.authorization, "Sam");
    await bubble(a.id, sam, { kind: "promise", text: "Tuesday's", day: "2026-12-08" });
    await bubble(a.id, sam, { kind: "promise", text: "Wednesday's", day: "2026-12-09" });
    const { days } = await today(a.authorization);
    expect(days[0]?.date).toBe("2026-12-09");
    expect(open(days[0]).sort()).toEqual(["Tuesday's", "Wednesday's"]);
    expect(days[0]?.bubbles.find((b) => b.text === "Tuesday's")?.daysLate).toBe(1);
  });

  // specs/003-friends, "Taking a break": no nudges for them; promises you made stay.
  it("leaves out nudges for a friend you're taking a break from", async () => {
    accounts.clock.now = new Date("2026-12-08T09:00:00Z");
    const a = await signedUp("Europe/Paris");
    const sam = await friend(a.authorization, "Sam");
    await bubble(a.id, sam, { kind: "nudge", nudgeType: "rhythm", text: "Ask how it went", day: "2026-12-08" });
    await bubble(a.id, sam, { kind: "promise", text: "Dinner at the new place", day: "2026-12-08" });
    await accounts.app.inject({
      method: "PUT",
      url: `/v1/friends/${sam}/break`,
      headers: { authorization: a.authorization },
      payload: {},
    });
    expect(open((await today(a.authorization)).days[0])).toEqual(["Dinner at the new place"]);
  });

  // Break: Today reading the old joined name, so the chip says "Sam Kim" where the Friends list says "Sam K."
  // (specs/003-friends, "Same first name": the short name shows everywhere a friend is named).
  it("names each friend by their short name, as the Friends list does", async () => {
    accounts.clock.now = new Date("2026-12-08T09:00:00Z");
    const a = await signedUp("Europe/Paris");
    const kim = await friend(a.authorization, "Sam", "Kim");
    const lee = await friend(a.authorization, "Sam", "Lee");
    const priya = await friend(a.authorization, "Priya", "Shah");
    await bubble(a.id, kim, { kind: "promise", text: "Coffee", day: "2026-12-08" });
    await bubble(a.id, lee, { kind: "promise", text: "Lunch", day: "2026-12-08" });
    await bubble(a.id, priya, { kind: "promise", text: "Call", day: "2026-12-08" });
    const day = (await today(a.authorization)).days[0];
    expect(day?.bubbles.map((b) => b.friend.name).sort()).toEqual(["Priya", "Sam K.", "Sam L."]);
    expect(day?.friends.map((f) => f.name).sort()).toEqual(["Priya", "Sam K.", "Sam L."]);
  });

  // Break: Today not reading a friend's contact, so their chip and strip circle show initials although Contacts has
  // their photo (specs/004-today, "The API": contactId, left out when they have none).
  it("gives each friend's contact, for their photo, and leaves it out for a friend without one", async () => {
    accounts.clock.now = new Date("2026-12-08T09:00:00Z");
    const a = await signedUp("Europe/Paris");
    const sam = await friend(a.authorization, "Sam", undefined, "sam-contact");
    const leo = await friend(a.authorization, "Leo");
    await bubble(a.id, sam, { kind: "promise", text: "Coffee", day: "2026-12-08", at: 1 });
    await bubble(a.id, leo, { kind: "promise", text: "Lunch", day: "2026-12-08", at: 2 });
    const day = (await today(a.authorization)).days[0];
    expect(day?.bubbles.map((b) => b.friend)).toEqual([
      { id: sam, name: "Sam", contactId: "sam-contact" },
      { id: leo, name: "Leo" },
    ]);
    expect(day?.friends).toEqual([
      { id: sam, name: "Sam", contactId: "sam-contact", count: 1 },
      { id: leo, name: "Leo", count: 1 },
    ]);
  });

  // specs/005-promises, "A promise reads": one bubble with everyone on it, each with their own answer; F3's `friend`
  // stays as the first still on it until the app reads `friends`. Break: one bubble per row (Basketball twice), a
  // strip face missing for the second friend, or one shown for a friend who cancelled.
  it("shows a promise with several friends once, with each friend's answer", async () => {
    accounts.clock.now = new Date("2026-12-08T09:00:00Z");
    const a = await signedUp("Europe/Paris");
    const sam = await friend(a.authorization, "Sam");
    const priya = await friend(a.authorization, "Priya", undefined, "priya-contact");
    // Both every 2 weeks from Tue Dec 1: due Tue Dec 15.
    await pool.query("update friends set created_at = '2026-12-01T12:00:00Z' where id = any($1::uuid[])", [[sam, priya]]);
    const basketball = await bubble(a.id, sam, { kind: "promise", text: "Basketball", countsAs: "meet_up", day: "2026-12-08", at: 1 });
    await pool.query(
      "insert into bubble_members (bubble_id, user_id, friend_id, created_at) values ($1, $2, $3, now() + interval '1 second')",
      [basketball, a.id, priya],
    );
    // "Sam cancelled", then "I went anyway": done today, though Sam's answer stays friend_cancelled.
    const run = await bubble(a.id, sam, { kind: "promise", text: "Go for a run", day: "2026-12-08", at: 2 });
    await pool.query("update bubble_members set state = 'friend_cancelled', done_on = '2026-12-08' where bubble_id = $1", [run]);
    // Sam cancelled Dinner; Priya's still coming (put on a second later, like Priya on Basketball).
    const dinner = await bubble(a.id, sam, { kind: "promise", text: "Dinner", day: "2026-12-08", at: 3 });
    await pool.query("update bubble_members set state = 'friend_cancelled' where bubble_id = $1", [dinner]);
    await pool.query(
      "insert into bubble_members (bubble_id, user_id, friend_id, created_at) values ($1, $2, $3, now() + interval '1 second')",
      [dinner, a.id, priya],
    );

    const day = (await today(a.authorization)).days[0];
    // An open part carries that friend's due day while this promise alone stands in for it (specs/006-nudges, "A bubble
    // reads"): Priya is on Basketball and Dinner, so neither carries hers. Sam's cancel today renews his as if caught
    // up (nudge-rebuild-spec F5), so he's due Tue Dec 22.
    const samOpen = { id: sam, shortName: "Sam", state: "open", doneOn: null, rhythmDueOn: "2026-12-22", rhythmOverdue: false };
    const priyaOpen = { id: priya, shortName: "Priya", contactId: "priya-contact", state: "open", doneOn: null };
    const samWent = { id: sam, shortName: "Sam", state: "friend_cancelled", doneOn: "2026-12-08" };
    const samCancelled = { id: sam, shortName: "Sam", state: "friend_cancelled", doneOn: null };
    expect(day?.bubbles.map((b) => [b.text, b.state, b.friend.name, b.friends])).toEqual([
      ["Basketball", "open", "Sam", [samOpen, priyaOpen]],
      ["Dinner", "open", "Priya", [samCancelled, priyaOpen]],
      ["Go for a run", "friend_cancelled", "Sam", [samWent]],
    ]);
    expect(day?.friends).toEqual([
      { id: sam, name: "Sam", count: 2 },
      { id: priya, name: "Priya", contactId: "priya-contact", count: 2 },
    ]);
    expect([day?.done, day?.total]).toEqual([1, 3]);
  });

  // specs/005-promises, "A promise reads". Break: the bonus offered on a moved promise, on one made on its day, or on a
  // settled answer (Priya's broken part of a promise Sam's part kept), or the promise's own fields not read.
  it("says whether keeping each promise would still earn Kept your word", async () => {
    accounts.clock.now = new Date("2026-12-08T09:00:00Z");
    const a = await signedUp("Europe/Paris");
    const sam = await friend(a.authorization, "Sam");
    const priya = await friend(a.authorization, "Priya");
    const ahead = await bubble(a.id, sam, { kind: "promise", text: "Basketball", countsAs: "meet_up", day: "2026-12-08", at: 1 });
    const moved = await bubble(a.id, sam, { kind: "promise", text: "Coffee", day: "2026-12-08", at: 2 });
    await bubble(a.id, sam, { kind: "promise", text: "Lunch", day: "2026-12-08", at: 3 });
    const kept = await bubble(a.id, sam, { kind: "promise", text: "Dinner", day: "2026-12-08", state: "done", doneOn: "2026-12-08" });
    await pool.query("insert into bubble_members (bubble_id, user_id, friend_id, state) values ($1, $2, $3, 'missed')", [kept, a.id, priya]);
    // Promised two days ahead, except Lunch (promised today, its day); Coffee counts as moved (a make-up's moved_at).
    await pool.query("update bubble_members set promised_on = '2026-12-06' where bubble_id = any($1)", [[ahead, moved, kept]]);
    await pool.query("update bubble_members set promised_on = '2026-12-08' where promised_on is null and user_id = $1", [a.id]);
    await pool.query("update bubbles set moved_at = created_at where id = $1", [moved]);
    await pool.query("update bubbles set place = 'The park' where id = $1", [ahead]);

    const day = (await today(a.authorization)).days[0];
    expect(day?.bubbles.map((b) => [b.text, b.keptYourWord, b.bonusStars])).toEqual([
      ["Basketball", true, 10],
      ["Coffee", false, 10],
      ["Lunch", false, 10],
      ["Dinner", false, 10],
    ]);
    expect(day?.bubbles[0]).toMatchObject({ place: "The park", firstDay: "2026-12-08", makesUpForBubbleId: null });
    // A sample from the release before has none of F4's fields: read as the migration fills them (made Dec 1 for today,
    // so promised ahead). Break: a null first day, or no bonus offered on it.
    const old = await bubble(a.id, sam, { kind: "promise", text: "Old sample", countsAs: "give", day: "2026-12-08", at: 4 });
    await pool.query("update bubbles set first_day = null, promised_counts_as = null where id = $1", [old]);
    await pool.query("update bubble_members set promised_on = null where bubble_id = $1", [old]);
    const sample = (await today(a.authorization)).days[0]?.bubbles.find((b) => b.text === "Old sample");
    expect(sample).toMatchObject({ firstDay: "2026-12-08", keptYourWord: true, bonusStars: 10 });
    // A nudge never earns the bonus. Break: a bonus shown on a nudge. (Just-in-time: a rhythm nudge for Sam would be
    // hidden behind today's promises with him, specs/006-nudges "Covering".)
    await bubble(a.id, sam, { kind: "nudge", nudgeType: "just_in_time", text: "Ask how it went", countsAs: "meet_up", day: "2026-12-08" });
    const nudge = (await today(a.authorization)).days[0]?.bubbles.find((b) => b.text === "Ask how it went");
    expect([nudge?.keptYourWord, nudge?.bonusStars]).toEqual([false, 0]);
  });

  // Spec F1: account B can't read account A's data.
  it("never shows someone else's bubbles", async () => {
    accounts.clock.now = new Date("2026-12-08T09:00:00Z");
    const a = await signedUp("Europe/Paris");
    const b = await signedUp("Europe/Paris");
    const sam = await friend(a.authorization, "Sam");
    await bubble(a.id, sam, { kind: "promise", text: "A's promise", day: "2026-12-08" });
    await bubble(a.id, sam, { kind: "nudge", nudgeType: "just_in_time", text: "A's nudge" });
    await bubble(a.id, sam, { kind: "promise", text: "A's later promise", day: "2026-12-09" });
    await bubble(a.id, sam, { kind: "promise", text: "A's done", day: "2026-12-08", state: "done", doneOn: "2026-12-08" });

    const { days } = await today(b.authorization);
    expect(days.every((d) => d.bubbles.length === 0 && d.total === 0 && d.friends.length === 0)).toBe(true);
    expect(open((await today(a.authorization)).days[0])).toHaveLength(2);
  });
});

// specs/006-nudges "The nightly job and the AI": the job makes a day's nudges in the hour before it starts, and Today
// shows an open nudge only from its day, so they never sit on the last hour of the day before. Break: the board
// reading every open nudge whatever its day.
describe("a nudge made for the coming day", () => {
  it("waits for 3 AM", async () => {
    const you = await signedUp("America/New_York");
    const priya = await friend(you.authorization, "Priya");
    await bubble(you.id, priya, { kind: "nudge", nudgeType: "birthday", text: "Text happy birthday", day: "2026-12-13" });
    const board = async (iso: string) => {
      accounts.clock.now = new Date(iso);
      const res = await accounts.app.inject({ method: "GET", url: "/v1/today", headers: { authorization: you.authorization } });
      const today = res.json<{ days: { date: string; bubbles: { text: string }[] }[] }>().days[0];
      return { date: today?.date, texts: today?.bubbles.map((b) => b.text) };
    };
    // 2:30 AM Sun Dec 13 in New York is still Saturday's day.
    expect(await board("2026-12-13T07:30:00Z")).toEqual({ date: "2026-12-12", texts: [] });
    expect(await board("2026-12-13T08:00:00Z")).toEqual({ date: "2026-12-13", texts: ["Text happy birthday"] });
  });
});
