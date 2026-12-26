import { randomUUID } from "node:crypto";
import type { Message, MessageCreateParamsNonStreaming } from "@anthropic-ai/sdk/resources/messages";
import pg from "pg";
import { afterAll, beforeAll, describe, expect, it } from "vitest";
import type { Ai } from "../../src/modules/ai/nudges.js";
import { SCREEN_MAX_TOKENS } from "../../src/modules/ai/screen.js";
import { testAccounts, type TestAccounts } from "../support/accounts.js";
import { allowAi } from "../support/consent.js";
import { promiseHelpers, type Signed } from "../support/promises.js";
import { formAnswer } from "../support/tell-form.js";

// No second copy of a saved promise (specs/010-nudge-agent): someone promised "Call Ingrid about garden layout" from the
// chat, asked for a reminder on it, and got a new promise card with the same words, which he saved (staging,
// 2026-12-22). POST /v1/agent/messages with Anthropic faked and the real database. Tue Sep 13 2033, 11 AM in Los
// Angeles: a month only this test's calls use.
const pool = new pg.Pool({ connectionString: process.env.DATABASE_URL, max: 2 });
let accounts: TestAccounts;
const { call, signedUp, friend, make } = promiseHelpers(() => accounts);
const TODAY = "2033-09-13";

const reply = (json: unknown): Message =>
  ({ content: [{ type: "text", text: JSON.stringify(json), citations: null }], stop_reason: "end_turn", usage: { input_tokens: 900, output_tokens: 200 } }) as Message;
// The answer the model gives next: the cards it writes, as Tim's staging answer had them ("Here's the updated plan.").
const next = { cards: [] as unknown[], talk: null as string | null };
// The chat requests sent, newest last (not the safety checks).
const sent: MessageCreateParamsNonStreaming[] = [];
const ai: Ai = {
  ask: (request) => {
    if (request.max_tokens === SCREEN_MAX_TOKENS) return Promise.resolve(reply({ harmful: false, self_harm: false }));
    sent.push(request);
    return Promise.resolve(reply(formAnswer(next.talk === null ? { kind: "cards", cards: next.cards } : { kind: "talk", talk: next.talk, cards: next.cards })));
  },
  report: () => undefined,
};
// What the last chat request told Nudge, besides the notes.
const lastSent = (): Record<string, unknown> =>
  JSON.parse((sent.at(-1)?.messages[0]?.content as { text: string }[])[0]?.text ?? "{}") as Record<string, unknown>;
// A promise card as the model writes one: Ingrid is the account's first friend (f1).
const promiseCard = (what: string, day = TODAY) => ({
  kind: "promise",
  ref: "",
  what,
  details: "Ingrid is in Miami, so before midnight her time.",
  day,
  dayAsDate: "",
  dayFromNote: 0,
  time: "",
  timeWords: "",
  friends: [{ name: "Ingrid", friend: "f1", between: [] }],
  countsAs: "call",
  pings: [],
  needed: [],
});
const reminderCard = {
  kind: "reminder",
  ref: "",
  what: "Read page 22",
  details: "",
  friend: null,
  happensOn: "",
  happensOnAsDate: "",
  dayFromNote: 0,
  pings: [{ day: TODAY, dayAsDate: TODAY, time: "17:00", timeWords: "5pm" }],
  needed: [],
};

const clearMonth = () => pool.query("delete from ai_calls where created_at >= '2033-09-01' and created_at < '2033-10-01'");
beforeAll(async () => {
  await clearMonth();
  accounts = await testAccounts(pool, { ai });
  accounts.clock.now = new Date("2033-09-13T18:00:00Z");
});
afterAll(async () => {
  await clearMonth();
  await accounts.app.close();
  await pool.end();
});

// An account in California with Ingrid, and a promise saved: "Call Ingrid about garden layout", today, no time.
async function timWithIngrid(): Promise<{ who: Signed; ingrid: string; promise: string }> {
  const who = await signedUp("America/Los_Angeles");
  await allowAi(pool, who.id);
  const ingrid = await friend(who, "Ingrid");
  const made = await make(who, { friendIds: [ingrid], day: TODAY, text: "Call Ingrid about garden layout", countsAs: "call" });
  expect(made.statusCode).toBe(201);
  return { who, ingrid, promise: made.json<{ id: string }>().id };
}
// Tim's chat so far, as the app sends it back: his ask, then Nudge's line and the card it showed, saved since.
const TURNS = [
  { from: "you", text: "Could you create a promise for today, where I have to call Ingrid about our garden layout?" },
  { from: "nudge", text: `Here's a plan for Ingrid.\npromise: "Call Ingrid about garden layout", with Ingrid, on ${TODAY}, counts as call` },
];
const tell = (who: Signed, text: string) =>
  call(who, "POST", "/v1/agent/messages", { actionId: randomUUID(), text, spoken: false, turns: TURNS });
const ASKS_REMINDER = "could you also remind me 4 hours ahead of that call?";
const ALREADY = `You already have "Call Ingrid about garden layout" today. You can change its time or reminder, or make it repeat, from the promise itself.`;

describe("an answer about a saved promise", () => {
  // Golden set #62, answered with no look-up. Break: Nudge offers to set a time the chat can't set, or cuts an offer to
  // remind you of something new.
  it("loses a closing offer to change it, and no other", async () => {
    const { who } = await timWithIngrid();
    const said = async (talk: string): Promise<string> => {
      next.cards = [];
      next.talk = talk;
      const sentBack = await call(who, "POST", "/v1/agent/messages", { actionId: randomUUID(), text: "What have I got planned with Ingrid?", spoken: false, turns: [] });
      next.talk = null;
      return sentBack.json<{ line: string }>().line;
    };
    const plan = "You have one plan with Ingrid: Call Ingrid about garden layout, today.";
    expect(await said(`${plan} Do you want to set a time for it or add a reminder?`)).toBe(plan);
    const offer = "Tomorrow works too. Do you want a reminder to text Ingrid?";
    expect(await said(offer)).toBe(offer);
  });
});

describe("words saying something is saved", () => {
  // Reviews of 2026-12-23. Basketball with Noah is saved for Friday, with a 4 PM reminder. Break: asking for something new
  // answered as if it were saved, because something else was.
  it("never show, true or not, and plain words about the promise do", async () => {
    const who = await signedUp("America/Los_Angeles");
    await allowAi(pool, who.id);
    const noah = await friend(who, "Noah");
    const reminder = { on: true, pings: [{ day: "2033-09-16", time: "16:00" }] };
    const made = await make(who, { friendIds: [noah], day: "2033-09-16", time: "18:00", text: "Basketball", countsAs: "meet_up", reminder });
    expect(made.statusCode).toBe(201);
    const said = async (text: string, talk: string) => {
      next.cards = [];
      next.talk = talk;
      const back = await call(who, "POST", "/v1/agent/messages", { actionId: randomUUID(), text, spoken: false, turns: [{ from: "you", text: "Basketball with Noah" }] });
      next.talk = null;
      return back.json<{ line?: string }>().line ?? null;
    };
    const at4 = "Your reminder is set for 4 PM.";
    expect(await said("When's my reminder for basketball with Noah?", at4)).toBeNull();
    expect(await said("Is there a way to get a reminder at 4 PM on Saturday?", at4)).toBeNull();
    expect(await said("Basketball with Ana on Friday", "Your promise is saved for Friday: basketball with Ana.")).toBeNull();
    for (const plain of ["You have a reminder at 4 PM.", "You have basketball with Noah on Friday at 6 PM."]) {
      expect(await said("When's my reminder for basketball with Noah?", plain)).toBe(plain);
    }
  });
});

describe("a promise card at about the time of a saved promise", () => {
  // Tim, golden set #2: dinner at 8 with dinner at 7 already saved. Break: the card shown with no word about it, the
  // card itself lost, or its save refused because the answer talks.
  it("comes with a line naming the one you have, and can still be saved", async () => {
    const { who, ingrid } = await timWithIngrid();
    await make(who, { friendIds: [ingrid], day: "2033-09-16", time: "19:00", text: "Dinner", countsAs: "meet_up" });
    await friend(who, "Noah");
    const dinner = { ...promiseCard("Dinner with Noah", "2033-09-16"), friends: [{ name: "Noah", friend: "f2", between: [] }], countsAs: "meet_up" };
    next.cards = [{ ...dinner, time: "20:00" }];
    const actionId = randomUUID();
    const message = { actionId, text: "dinner with Noah on Friday at 8pm", spoken: false, turns: [] };
    expect((await call(who, "POST", "/v1/agent/messages", message)).json()).toMatchObject({
      line: `You already have "Dinner" with Ingrid on Fri at 7 PM. Do you still want to make this one?`,
      answer: { kind: "talk", cards: [{ kind: "promise", what: "Dinner with Noah", time: "20:00" }] },
    });
    expect((await call(who, "POST", "/v1/agent/saved", { actionId, card: 0, kind: "promise", edited: [] })).statusCode).toBeLessThan(300);
    next.cards = [{ ...dinner, time: "21:00" }];
    expect((await tell(who, "dinner with Noah on Friday at 9pm")).json()).toMatchObject({ line: "Here's a plan for Noah.", answer: { kind: "cards" } });
  });
});

describe("what a line about a clash says", () => {
  const two = async () => {
    const { who, ingrid } = await timWithIngrid();
    await make(who, { friendIds: [ingrid], day: "2033-09-16", time: "19:00", text: "Call 555-123-4567", countsAs: "call" });
    await make(who, { friendIds: [ingrid], day: "2033-09-17", time: "11:00", text: "Brunch", countsAs: "meet_up" });
    return who;
  };
  const drinks = (over: object) => ({ ...promiseCard("Drinks", "2033-09-16"), friends: [], countsAs: "meet_up", time: "20:00", ...over });

  // Break: only the first of two clashes named, so the second is double-booked; or a saved title's phone number kept in
  // the log (from /code-review).
  it("names every saved plan in the way, and logs no phone number", async () => {
    const who = await two();
    next.cards = [drinks({}), drinks({ what: "Lunch", day: "2033-09-17", dayAsDate: "2033-09-17", time: "11:30" })];
    const { line } = (await tell(who, "drinks Friday at 8 and lunch Saturday at 11:30")).json<{ line: string }>();
    expect(line).toBe(`You already have "Call 555-123-4567" with Ingrid on Fri at 7 PM and "Brunch" with Ingrid on Sat at 11 AM. Do you still want to make these?`);
    const { rows } = await pool.query<{ output_text: string }>("select output_text from ai_calls where user_id = $1 and purpose = 'tell'", [who.id]);
    expect(rows[0]?.output_text).toContain("Brunch");
    expect(rows[0]?.output_text).not.toContain("555-123-4567");
  });

  // From a review. Break: "$$" or "$'" in a saved title, or in your own email, read as a code, so the kept answer is
  // broken and a resend answers with other words or an error.
  it("answers a resend with the same words when a title or an email has a dollar sign", async () => {
    const { who, ingrid } = await timWithIngrid();
    await make(who, { friendIds: [ingrid], day: "2033-09-16", time: "19:00", text: "Dinner $$ at Joe$'s", countsAs: "meet_up" });
    next.cards = [drinks({ details: "Write to [email 1]" })];
    const message = { actionId: randomUUID(), text: "drinks Friday at 8, write to a$$b@example.com", spoken: false, turns: [] };
    const first = await call(who, "POST", "/v1/agent/messages", message);
    expect(first.json()).toMatchObject({
      line: `You already have "Dinner $$ at Joe$'s" with Ingrid on Fri at 7 PM. Do you still want to make this one?`,
      answer: { cards: [{ details: "Write to a$$b@example.com" }] },
    });
    const again = await call(who, "POST", "/v1/agent/messages", message);
    expect(again.statusCode).toBe(200);
    expect(again.json()).toEqual(first.json());
  });

  // Break: no warning for a new card at the same time as another open one (from /code-review).
  it("warns about a new card, whatever else is open, and not again for a change that keeps the time", async () => {
    const who = await two();
    const open = { ref: "card-1", kind: "promise", what: "Movie", details: "", day: "2033-09-16", time: "20:00", friendIds: [], countsAs: "meet_up", pings: [] };
    const line = async (ref: string) => {
      next.cards = [drinks({ ref })];
      const sentBack = await call(who, "POST", "/v1/agent/messages", { actionId: randomUUID(), text: "drinks Friday at 8", spoken: false, turns: [], cards: [open] });
      return sentBack.json<{ line: string }>().line;
    };
    expect(await line("")).toContain("You already have");
    expect(await line("1")).not.toContain("You already have");
  });

  // Break: "Who is Sam?" with two Sams, or the question cut from a long reply (from /code-review).
  it("still asks which friend you mean, however long the talk was", async () => {
    const who = await two();
    await friend(who, "Sam K.");
    await friend(who, "Sam L.");
    next.cards = [];
    await tell(who, "hi");
    const listed = (sent.at(-1)?.system as { text: string }[])[1]?.text.split("\n")[1] ?? "[]";
    const sams = (JSON.parse(listed) as { ref: string; name: string }[]).filter((f) => f.name.startsWith("Sam")).map((f) => f.ref);
    next.cards = [drinks({ friends: [{ name: "Sam", friend: "", between: sams }] })];
    const asks = /^You already have "Call 555-123-4567" with Ingrid on Fri at 7 PM\. .*Which Sam do you mean, Sam K\. or Sam L\.\?$/;
    expect((await tell(who, "drinks with Sam Friday at 8")).json<{ line: string }>().line).toMatch(asks);
    next.talk = "That sounds like a good night out. ".repeat(10).trim();
    expect((await tell(who, "drinks with Sam Friday at 8, what do you think")).json<{ line: string }>().line).toMatch(asks);
    next.talk = null;
  });
});

describe("a promise card repeating a saved promise", () => {
  // Tim's answer on staging: the same title, day and friend came back as a new card. Break: the guard missing, so the
  // card is shown again with Promise it.
  it("isn't shown: the answer says it's already saved and where to change it", async () => {
    const { who } = await timWithIngrid();
    next.cards = [promiseCard("Call Ingrid about garden layout")];
    const answer = await tell(who, ASKS_REMINDER);
    expect(answer.statusCode).toBe(200);
    expect(answer.json()).toEqual({ outcome: "answered", line: ALREADY, answer: { kind: "talk", cards: [], notes: [] }, looked: [] });
  });

  // Break: titles compared letter for letter, so a changed last word lets a second copy through.
  it("isn't shown with nearly the same words either", async () => {
    const { who } = await timWithIngrid();
    next.cards = [promiseCard("Call Ingrid about garden fence")];
    expect((await tell(who, ASKS_REMINDER)).json()).toMatchObject({ line: ALREADY, answer: { kind: "talk", cards: [] } });
  });

  // Break: the guard dropping the whole answer, so a reminder asked for alongside is lost too.
  it("leaves the answer's other cards, offered under the line", async () => {
    const { who } = await timWithIngrid();
    next.cards = [promiseCard("Call Ingrid about garden layout"), reminderCard];
    expect((await tell(who, ASKS_REMINDER)).json()).toMatchObject({
      line: `${ALREADY} Here's a reminder.`,
      answer: { kind: "talk", cards: [{ kind: "reminder", what: "Read page 22" }] },
    });
  });

  // Break: matching by title alone, so the same call on another day, or with another friend, can't be made.
  it("is shown for another day or another friend", async () => {
    const { who } = await timWithIngrid();
    next.cards = [promiseCard("Call Ingrid about garden layout", "2033-09-14")];
    expect((await tell(who, "call Ingrid again tomorrow")).json()).toMatchObject({ answer: { kind: "cards", cards: [{ what: "Call Ingrid about garden layout" }] } });
    await friend(who, "Noah");
    // Noah is f2 on the list sent: friends come in the order they were added.
    next.cards = [{ ...promiseCard("Call Noah about garden layout"), friends: [{ name: "Noah", friend: "f2", between: [] }] }];
    expect((await tell(who, "call Noah about garden layout today")).json()).toMatchObject({ line: "Here's a plan for Noah.", answer: { kind: "cards" } });
  });

  // Break: a repeating card let through, so its first date is a second copy of the promise already saved for that day.
  it("isn't shown when it repeats from that day, and is when it starts on another", async () => {
    const { who } = await timWithIngrid();
    for (const often of ["every Tuesday", "every 3 weeks"]) {
      next.cards = [promiseCard("Call Ingrid about garden layout", often)];
      expect((await tell(who, `make that ${often}`)).json()).toMatchObject({ line: ALREADY, answer: { kind: "talk", cards: [] } });
    }
    next.cards = [promiseCard("Call Ingrid about garden layout", "every Thursday")];
    expect((await tell(who, "and every Thursday")).json()).toMatchObject({ answer: { kind: "cards", cards: [{ day: "2033-09-15", repeat: { weekdays: [4] } }] } });
  });

  // Break: counting a called-off or deleted promise as still there, so it can never be promised again.
  it("is shown once the saved promise is called off or deleted", async () => {
    const tomorrow = "2033-09-14";
    const { who, ingrid } = await timWithIngrid();
    const again = async () => (await make(who, { friendIds: [ingrid], day: tomorrow, text: "Call Ingrid about garden layout", countsAs: "call" })).json<{ id: string }>().id;
    next.cards = [promiseCard("Call Ingrid about garden layout", tomorrow)];
    const ask = async (): Promise<unknown> => (await tell(who, "call Ingrid tomorrow about garden layout")).json();
    const offOne = await again();
    expect(await ask()).toMatchObject({ answer: { kind: "talk", cards: [] } });
    expect((await call(who, "POST", `/v1/bubbles/${offOne}/call-off`, { actionId: randomUUID() })).statusCode).toBe(200);
    expect(await ask()).toMatchObject({ answer: { kind: "cards", cards: [{ what: "Call Ingrid about garden layout" }] } });
    const deletedOne = await again();
    expect(await ask()).toMatchObject({ answer: { kind: "talk", cards: [] } });
    expect((await call(who, "DELETE", `/v1/bubbles/${deletedOne}`)).statusCode).toBe(204);
    expect(await ask()).toMatchObject({ answer: { kind: "cards", cards: [{ what: "Call Ingrid about garden layout" }] } });
  });
});

// A whole message with a reminder, a time on her clock and both places.
const WHOLE_MESSAGE =
  "Hey Nudge, could you also remind me 4 hours ahead of this call? It has to happen before 12 AM, and any time earlier works. She's in Miami this week, so I'd rather not keep her up. Call it 12 AM for her. I'm in California, as you know.";

describe("what Nudge is told about saved promises and places", () => {
  // Spec 010, "No second copy of a saved promise" and "Times in another place". Break: the saved promise left out, so
  // Nudge thinks the card it showed is still open; or the hours to Miami left for the model to work out.
  it("sends the chat's friends' saved promises with their pings, and the places named with code's hours", async () => {
    const { who } = await timWithIngrid();
    next.cards = [];
    await tell(who, WHOLE_MESSAGE);
    // 6 PM UTC is 11 AM in California and 2 PM in Miami (summer time in both).
    expect(lastSent()).toMatchObject({
      saved: [{ what: "Call Ingrid about garden layout", day: TODAY, time: null, friends: ["f1"], pings: [] }],
      places: [
        { said: "Miami", timeZone: "America/New_York", now: "14:00", hoursAhead: 3 },
        { said: "California", timeZone: "America/Los_Angeles", now: "11:00", hoursAhead: 0, yours: true },
      ],
    });
  });

  // Break: another friend's promises sent with a chat that isn't about them.
  it("sends no saved promise of a friend the chat isn't about", async () => {
    const { who } = await timWithIngrid();
    await friend(who, "Noah");
    await call(who, "POST", "/v1/agent/messages", { actionId: randomUUID(), text: "what should I do with Noah?", spoken: false, turns: [] });
    expect(lastSent().saved).toBeUndefined();
  });
});

// The time on the answer's first card; null for none (the route leaves it out).
const timeOnCard = async (answer: ReturnType<typeof tell>): Promise<string | null> =>
  (await answer).json<{ answer: { cards: { time?: string | null }[] } }>().answer.cards[0]?.time ?? null;

describe("a time on someone else's clock", () => {
  const tomorrow = "2033-09-14";
  const lateCall = (time: string) => ({ ...promiseCard("Call Ingrid about page 23", tomorrow), time, timeWords: "10 PM her time" });

  // Spec 010, "Times in another place": 10 PM in Miami is 7 PM in California. Break: the model's own sum kept, or the
  // words read on Tim's clock (10 PM).
  it("is put on your clock by code, and a wrong sum is no time", async () => {
    const { who } = await timWithIngrid();
    next.cards = [lateCall("19:00")];
    const say = "call Ingrid tomorrow about page 23 at 10 PM her time, she's in Miami";
    expect((await tell(who, say)).json()).toMatchObject({ answer: { cards: [{ day: tomorrow, time: "19:00" }] } });
    next.cards = [lateCall("22:00")];
    expect(await timeOnCard(tell(who, say))).toBeNull();
  });

  // Break: "her time" guessed when nobody said where she is, or the words lost with the time (from /code-review).
  it("is no time when code doesn't know where they are, and the words go in Details", async () => {
    const { who } = await timWithIngrid();
    next.cards = [lateCall("19:00")];
    const answer = (await tell(who, "call Ingrid tomorrow about page 23 at 10 PM her time")).json<{ answer: { cards: { time?: string | null; details: string }[] } }>();
    expect(answer.answer.cards[0]?.time ?? null).toBeNull();
    expect(answer.answer.cards[0]?.details).toBe("Ingrid is in Miami, so before midnight her time.\nTime: 10 PM her time");
  });

  // From /code-review. Break: 9 AM Friday in Tokyo saved as Friday when it's Thursday for Tim; or the time lost because
  // Details were full.
  it("moves the card to your day, as a guess, and makes room in Details for a time it can't place", async () => {
    const { who } = await timWithIngrid();
    const tokyo = { ...promiseCard("Call Ingrid about page 23", "2033-09-16"), time: "17:00", timeWords: "9 AM her time" };
    next.cards = [tokyo];
    const moved = (await tell(who, "call Ingrid Friday at 9 AM her time, she's in Tokyo")).json<{ answer: { cards: Record<string, unknown>[] } }>();
    expect(moved.answer.cards[0]).toMatchObject({ day: "2033-09-15", time: "17:00", guessed: { day: expect.any(String) as string } });
    next.cards = [{ ...tokyo, details: "Ask about page 23. ".repeat(26).trim() }];
    const full = (await tell(who, "call Ingrid Friday at 9 AM her time")).json<{ answer: { cards: { details: string }[] } }>();
    expect(full.answer.cards[0]?.details).toMatch(/\nTime: 9 AM her time$/u);
  });

  // From /code-review. Break: "add Sam" on a card already on your clock moves it a day again; or "the day before" kept
  // on the day said.
  it("isn't put on your clock twice, and a ping the day before moves with the card", async () => {
    const { who } = await timWithIngrid();
    const said = "call Ingrid Friday at 9 AM her time, she's in Tokyo, and remind me the day before at 5 pm";
    const tokyo = { ...promiseCard("Call Ingrid about page 23", "2033-09-16"), time: "17:00", timeWords: "9 AM her time" };
    next.cards = [{ ...tokyo, pings: [{ day: "the day before", dayAsDate: "2033-09-15", time: "17:00", timeWords: "5 pm" }] }];
    const first = (await tell(who, said)).json<{ answer: { cards: Record<string, unknown>[] } }>();
    expect(first.answer.cards[0]).toMatchObject({ day: "2033-09-15", pings: [{ day: "2033-09-14", time: "17:00" }] });
    next.cards = [{ ...tokyo, ref: "1", day: "2033-09-15", dayAsDate: "2033-09-15" }];
    const open = { ref: "c1", kind: "promise", what: "Call Ingrid about page 23", day: "2033-09-15", time: "17:00", friendIds: [], pings: [] };
    const again = await call(who, "POST", "/v1/agent/messages", { actionId: randomUUID(), text: "make the details shorter", spoken: false, turns: [{ from: "you", text: said }], cards: [open] });
    expect(again.json()).toMatchObject({ answer: { cards: [{ day: "2033-09-15", time: "17:00" }] } });
  });
  // From a review. Break: renaming the card loses the time you said in her clock, which only its Details had.
  it("keeps the time it couldn't place through a rename, until there's a time", async () => {
    const { who } = await timWithIngrid();
    const details = "Page 23.\nTime: 10 PM her time";
    const open = { ref: "c1", kind: "promise", what: "Call Ingrid", details, day: "2033-09-16", friendIds: [], pings: [] };
    const change = async (text: string, over: object): Promise<string | undefined> => {
      next.cards = [{ ...promiseCard("Call Ingrid about page", "2033-09-16"), ref: "1", details, ...over }];
      const back = await call(who, "POST", "/v1/agent/messages", { actionId: randomUUID(), text, spoken: false, turns: [], cards: [open] });
      return back.json<{ answer: { cards: { details: string }[] } }>().answer.cards[0]?.details;
    };
    expect(await change("call it Call Ingrid about page", {})).toBe(details);
    expect(await change("make it in the evening instead", { timeWords: "in the evening" })).toBe("Page 23.");
    expect(await change("make it 8 PM", { time: "20:00", timeWords: "8 PM" })).toBe("Page 23.");
    expect(await change("make it 9 PM her time", { time: "18:00", timeWords: "9 PM her time" })).toBe("Page 23.\nTime: 9 PM her time");
  });
});
