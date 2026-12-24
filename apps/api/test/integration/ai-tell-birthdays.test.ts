import { randomUUID } from "node:crypto";
import type { Message } from "@anthropic-ai/sdk/resources/messages";
import pg from "pg";
import { afterAll, beforeEach, describe, expect, it } from "vitest";
import type { FriendProfile } from "../../src/modules/ai/friend-profile.js";
import type { Ai } from "../../src/modules/ai/nudges.js";
import { SCREEN_MAX_TOKENS } from "../../src/modules/ai/screen.js";
import { tell, type AboutFriend, type TellAsk, type Told } from "../../src/modules/ai/tell.js";
import { formAnswer } from "../support/tell-form.js";

// Spec 010, "Say what Nudge already does, then ask". Anthropic is faked, ai_calls is the real table. The calls happen in
// December 2037, which only this test uses and clears; its days fall as they do in December 2026.
const pool = new pg.Pool({ connectionString: process.env.DATABASE_URL, max: 2 });
// Wed Dec 23 2037, 3 PM in New York. Mia's birthday is Sun May 16.
const NOW = new Date("2037-12-23T20:00:00Z");
const TODAY = "2037-12-23";
const MIA = randomUUID();
const NOAH = randomUUID();
const MIA_LISTED = { id: MIA, shortName: "Mia", birthday: { month: 5, day: 16, year: null } };

const clearMonth = () => pool.query("delete from ai_calls where created_at >= '2037-12-01' and created_at < '2038-01-01'");
beforeEach(clearMonth);
afterAll(async () => {
  await clearMonth();
  await pool.end();
});

const weekBefore = { day: "2038-05-09", onTheDay: false, onToday: false };
const onTheDay = { day: "2038-05-16", onTheDay: true, onToday: false };
const mia = (more: Partial<FriendProfile> = {}): AboutFriend => ({
  id: MIA,
  shortName: "Mia",
  rhythm: null,
  recent: [],
  notes: [],
  patterns: [],
  profile: { birthday: { month: 5, day: 16, year: null }, birthdayNudges: true, toCome: [weekBefore, onTheDay], nudgesADay: 1, pronouns: null, onBreak: null, rhythmNudge: { none: "no rhythm" }, ...more },
});

// The message answered with `answer`: the app's answer and Nudge's line, or null when the answer was thrown away.
async function told(text: string, answer: unknown, more: Partial<TellAsk> = {}) {
  const user = { id: randomUUID(), timeZone: "America/New_York" };
  await pool.query("insert into users (id, time_zone, agent_consent_at) values ($1, $2, $3)", [user.id, user.timeZone, NOW]);
  const message = (json: unknown): Message =>
    ({ content: [{ type: "text", text: JSON.stringify(json), citations: null }], stop_reason: "end_turn", usage: { input_tokens: 900, output_tokens: 200 } }) as Message;
  const ai: Ai = {
    ask: (request) => Promise.resolve(message(request.max_tokens === SCREEN_MAX_TOKENS ? { harmful: false, self_harm: false } : answer)),
    report: () => undefined,
  };
  const ask: TellAsk = {
    text,
    spoken: false,
    friends: [MIA_LISTED, { id: NOAH, shortName: "Noah" }],
    today: TODAY,
    date: TODAY,
    time: "15:00",
    timeZone: "America/New_York",
    clock: NOW,
    pinned: null,
    turns: [],
    cards: [],
    about: mia(),
    alsoAbout: [],
    me: [],
    saved: [],
    ...more,
  };
  const got: Told = await tell(ai, pool, user, ask, randomUUID(), NOW);
  return got.outcome === "answered" ? { answer: got.answer, line: got.line } : null;
}

// Nudge's reminder for Mia's birthday, two weeks before unless `form` says otherwise.
const reminder = (form: Record<string, unknown> = {}) =>
  formAnswer({
    kind: "cards",
    cards: [
      {
        kind: "reminder", ref: "", what: "Mia's birthday", details: "", friend: { name: "Mia", friend: "f1", between: [] }, happensOn: "Mia's birthday", happensOnAsDate: "2038-05-16",
        dayFromNote: 0, pings: [{ day: "two weeks before", dayAsDate: "2038-05-02", time: "", timeWords: "" }], needed: [], ...form,
      },
    ],
  });

describe("a reminder for a friend's birthday", () => {
  // The spec's table, "Remind me two weeks before Mia's birthday": the card at once, and the line says what's coming
  // anyway. Break: the card asking when, or nothing said about the two nudges she gets already.
  it("is on the birthday, and its line says the nudges coming anyway", async () => {
    const got = await told("Remind me two weeks before Mia's birthday", reminder());
    expect(got?.answer).toMatchObject({ cards: [{ happensOn: "2038-05-16", pings: [{ day: "2038-05-02", time: "09:00" }], friendId: MIA, needed: [] }] });
    expect(got?.line).toBe("Here's a reminder for Mia. You'll also get nudges on Sun, May 9 and Sun, May 16.");
  });

  // Break: a nudge named that isn't coming, or one already on Today said to be coming.
  it("names only the nudges still to come", async () => {
    const line = async (profile: Partial<FriendProfile>) => (await told("Remind me two weeks before Mia's birthday", reminder(), { about: mia(profile) }))?.line;
    expect(await line({ toCome: [onTheDay] })).toBe("Here's a reminder for Mia. You'll also get a nudge on Sun, May 16.");
    expect(await line({ toCome: [{ ...weekBefore, onToday: true }, onTheDay] })).toBe("Here's a reminder for Mia. You'll also get a nudge on Sun, May 16.");
    expect(await line({ toCome: [], birthdayNudges: false })).toBe("Here's a reminder for Mia.");
  });

  // Break: the same two days said twice in a row, or said beside a reminder that isn't for the birthday.
  it("leaves them out when Nudge has said them, or the reminder is for another day", async () => {
    const turns: TellAsk["turns"] = [
      { from: "you", text: "Remind me about Mia's birthday" },
      { from: "nudge", text: "You'll get a nudge on Sun, May 9, a week before Mia's birthday, and another on the day, Sun, May 16. Do you still want a reminder? If so, when?" },
    ];
    expect((await told("yes, two weeks before", reminder(), { turns }))?.line).toBe("Here's a reminder for Mia.");
    const friday = reminder({ what: "Send Mia the photos", happensOn: "Friday", happensOnAsDate: "2037-12-25", pings: [] });
    expect((await told("Remind me Friday to send Mia the photos", friday))?.line).toBe("Here's a reminder for Mia.");
  });

  // Spec 010, "Friends you picked with @": "Sam" on the card is the Sam you picked, whatever label Nudge gives. Break: the
  // other Sam on the card, whose birthday is Jan 3, and no day.
  it("is on the birthday of the friend you picked", async () => {
    const [picked, other] = [randomUUID(), randomUUID()];
    const [may16, jan3] = [{ month: 5, day: 16, year: null }, { month: 1, day: 3, year: null }];
    const friends = [{ id: picked, shortName: "Sam", birthday: may16 }, { id: other, shortName: "Sam L.", birthday: jan3 }];
    const sams = (id: string, shortName: string, birthday: FriendProfile["birthday"]) => ({ ...mia({ birthday, toCome: [] }), id, shortName });
    const got = await told(
      "Remind me about Sam's birthday the day before, and what about Sam L.?",
      reminder({ what: "Sam's birthday", friend: { name: "Sam", friend: "f2", between: [] }, happensOn: "Sam's birthday", pings: [{ day: "the day before", dayAsDate: "", time: "", timeWords: "" }] }),
      { friends, picked: [{ id: picked, fullName: "Sam" }], about: sams(picked, "Sam", may16), alsoAbout: [sams(other, "Sam L.", jan3)] },
    );
    expect(got?.answer).toMatchObject({ cards: [{ happensOn: "2038-05-16", pings: [{ day: "2038-05-15", time: "09:00" }], friendId: picked, needed: [] }] });
  });

  // From /code-review: a friend the chat wasn't sent anything about (a name misspelled, a fourth one picked with @). Break:
  // the card asking when though the message says it.
  it("has its day for any friend of yours, not only those the chat is about", async () => {
    const rachel = { id: randomUUID(), shortName: "Rachel", birthday: { month: 3, day: 9, year: null } };
    const got = await told(
      "Remind me two weeks before Rachl's birthday",
      reminder({ what: "Rachel's birthday", friend: { name: "Rachl", friend: "f3", between: [] }, happensOn: "Rachl's birthday", happensOnAsDate: "2038-03-09", pings: [{ day: "two weeks before", dayAsDate: "2038-02-23", time: "", timeWords: "" }] }),
      { friends: [MIA_LISTED, { id: NOAH, shortName: "Noah" }, rachel], about: null },
    );
    expect(got?.answer).toMatchObject({ cards: [{ happensOn: "2038-03-09", pings: [{ day: "2038-02-23", time: "09:00" }], friendId: rachel.id, needed: [] }] });
  });

  // From /code-review: two Sams, one of them already in the chat. Break: "Which Sam do you mean?" over that one's birthday.
  it("has no day while Nudge asks which of two friends", async () => {
    const [k, l] = [randomUUID(), randomUUID()];
    const got = await told(
      "Remind me two weeks before Sam's birthday",
      reminder({ what: "Sam's birthday", friend: { name: "Sam", friend: "", between: ["f1", "f2"] }, happensOn: "Sam's birthday", happensOnAsDate: "" }),
      {
        friends: [{ id: k, shortName: "Sam K.", birthday: { month: 5, day: 16, year: null } }, { id: l, shortName: "Sam L.", birthday: { month: 1, day: 3, year: null } }],
        about: null,
        alsoAbout: [{ ...mia(), id: k, shortName: "Sam K." }],
      },
    );
    expect(got?.line).toContain("Which Sam");
    expect(got?.answer).toMatchObject({ cards: [{ happensOn: null }] });
  });
});

describe("talk about a birthday", () => {
  const talk = (words: string) => formAnswer({ kind: "talk", talk: words });

  // The spec's table, no birthday saved. Break: "I'll make a reminder", which is only an offer until you say the date,
  // taken as a claim that it's made, so the whole answer is thrown away.
  it("may offer to make a reminder once you say the date", async () => {
    const words = "Ana's birthday isn't saved yet. Add it on Ana's page and you'll get a nudge a week before and on the day. Or tell me the date and I'll make a reminder.";
    expect((await told("Remind me about Ana's birthday", talk(words)))?.line).toBe(words);
  });

  // What the chat is sent about her has every day it says. Break: the days of her nudges taken as made-up numbers.
  it("says the nudges coming, from what it was sent", async () => {
    const words = "You'll get a nudge on Sun, May 9, a week before Mia's birthday, and another on the day, Sun, May 16. Do you still want a reminder? If so, when?";
    expect((await told("Remind me about Mia's birthday", talk(words)))?.line).toBe(words);
  });
});
