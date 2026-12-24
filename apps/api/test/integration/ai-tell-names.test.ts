import { randomUUID } from "node:crypto";
import type { Message, MessageCreateParamsNonStreaming } from "@anthropic-ai/sdk/resources/messages";
import pg from "pg";
import { afterAll, beforeEach, describe, expect, it } from "vitest";
import type { Ai } from "../../src/modules/ai/nudges.js";
import { SCREEN_MAX_TOKENS } from "../../src/modules/ai/screen.js";
import { tell, withYourDetails, yourWords, type TellAsk, type Told } from "../../src/modules/ai/tell.js";
import { formAnswer } from "../support/tell-form.js";

// Spec 010, decision 11: a friend saved with a phone number or email in their name goes to the AI by the name alone, and
// cards and the lines about them show the name as saved. Anthropic is faked, ai_calls is the real table. The calls happen in
// May 2034, which only this test uses and clears.
const pool = new pg.Pool({ connectionString: process.env.DATABASE_URL, max: 2 });
// Wed May 10 2034, 3 PM in New York.
const NOW = new Date("2034-05-10T19:00:00Z");
const TODAY = "2034-05-10";
const LENA = randomUUID();
const OTHER = randomUUID();
const SAVED = "Lena 415 555 0142";

const clearMonth = () => pool.query("delete from ai_calls where created_at >= '2034-05-01' and created_at < '2034-06-01'");
beforeEach(clearMonth);
afterAll(async () => {
  await clearMonth();
  await pool.end();
});

const message = (json: unknown): Message =>
  ({ content: [{ type: "text", text: JSON.stringify(json), citations: null }], stop_reason: "end_turn", usage: { input_tokens: 900, output_tokens: 200 } }) as Message;
const who = (name: string, friend = "", between: string[] = []) => ({ name, friend, between });
const plan = (what: string, friends: unknown[], details = "") => ({
  kind: "promise", ref: "", what, details, day: "2034-05-12", dayAsDate: "", dayFromNote: 0, time: "19:00", timeWords: "", friends, countsAs: "meet_up", pings: [], needed: [],
});
const cards = (...list: unknown[]) => formAnswer({ kind: "cards", cards: list });
const ask = (text: string, more: Partial<TellAsk> = {}): TellAsk => ({
  text,
  spoken: false,
  // Sent as f1.
  friends: [{ id: LENA, shortName: SAVED }],
  today: TODAY,
  date: TODAY,
  time: "15:00",
  timeZone: "America/New_York",
  clock: NOW,
  pinned: null,
  turns: [],
  cards: [],
  about: null,
  alsoAbout: [],
  me: [],
  saved: [],
  ...more,
});

// The message answered with `answer`: what the app gets, what went, and the logged row.
async function told(asked: TellAsk, answer: unknown) {
  const user = { id: randomUUID(), timeZone: "America/New_York" };
  await pool.query("insert into users (id, time_zone, agent_consent_at) values ($1, $2, $3)", [user.id, user.timeZone, NOW]);
  const sent: MessageCreateParamsNonStreaming[] = [];
  const ai: Ai = {
    ask: (request) => {
      sent.push(request);
      return Promise.resolve(message(request.max_tokens === SCREEN_MAX_TOKENS ? { harmful: false, self_harm: false } : answer));
    },
    report: () => undefined,
  };
  const got = (await tell(ai, pool, user, asked, randomUUID(), NOW)) as Extract<Told, { outcome: "answered" }>;
  const { rows } = await pool.query<{ input: string; output: string }>("select input_text as input, output_text as output from ai_calls where user_id = $1 and purpose = 'tell'", [user.id]);
  // Every word about you that went: not the rules, which name a "[phone 1]" of their own.
  const words = JSON.stringify(sent.map(({ system, messages }) => [Array.isArray(system) ? system.slice(1) : [], messages]));
  const shown = got.answer as { cards: { what: string; details: string; friendIds: string[]; unknownNames: string[] }[] };
  return { got, card: shown.cards[0], line: got.line, sent: words, row: rows[0] };
}

describe("a friend saved with a number in their name", () => {
  // Break: her number sent from any part of the message, a "[phone 1]" beside her name that Nudge could copy, your other
  // number lost, or her card coming back as a plain "Lena".
  it("goes by name alone everywhere, and comes back as saved", async () => {
    const recent = [{ title: `Call ${SAVED}`, countsAs: "call" as const, outcome: "kept" as const, on: "2034-05-01" }];
    const note = (text: string) => ({ written: "2034-05-01", text, on: null, fact: false, reach: { to: "friend" as const, until: "2034-06-01" } });
    const asked = ask(`Dinner with ${SAVED} Friday at 7, book on 628 555 0199`, {
      pinned: `Text ${SAVED}`,
      turns: [{ from: "you", text: `lunch with lena 415 555 0142` }, { from: "nudge", text: `Here's a plan for ${SAVED}.` }],
      cards: [{ ref: "card-1", kind: "promise", what: `Lunch with ${SAVED}`, details: `Ask ${SAVED} where`, day: "2034-05-13", countsAs: "meet_up", friendIds: [LENA], unknownNames: ["Kim 628 555 0177"], pings: [] }],
      about: { id: LENA, shortName: SAVED, rhythm: { days: 14, dueOn: "2034-05-14" }, recent, notes: [note(`${SAVED} starts a new job`)], patterns: [`You mostly call ${SAVED}`] } as unknown as TellAsk["about"],
      me: [note(`I owe ${SAVED} a book`)],
      saved: [{ id: randomUUID(), what: `Coffee with ${SAVED}`, day: "2034-05-20", time: "10:00", friendIds: [LENA], countsAs: "meet_up", pings: [] }] as unknown as TellAsk["saved"],
    });
    const { card, line, sent, row } = await told(asked, cards(plan("Dinner with Lena", [who("Lena", "f1")], "Book on [phone 2]")));
    for (const words of ["415 555", "628 555", "[phone 1]"]) expect(sent).not.toContain(words);
    for (const words of ["Dinner with Lena Friday", "Text Lena", "lunch with lena", "a plan for Lena.", "Ask Lena where", "Call Lena", "Lena starts a new job", "You mostly call Lena", "I owe Lena a book", "Coffee with Lena", "ok to mention to Lena until"]) {
      expect(sent).toContain(words);
    }
    expect(card).toMatchObject({ what: `Dinner with ${SAVED}`, details: "Book on 628 555 0199", friendIds: [LENA], unknownNames: [] });
    expect(line).toBe(`Here's a plan for ${SAVED}.`);
    expect(row?.input).toBe("Dinner with Lena Friday at 7, book on [phone 2]");
  });

  // Spec 010, "Say what Nudge already does, then ask". Break: her number sent in the words about her birthday.
  it("goes by name alone in the words about their birthday", async () => {
    const about = {
      id: LENA, shortName: SAVED, rhythm: null, recent: [], notes: [], patterns: [],
      profile: { birthday: { month: 6, day: 11, year: null }, birthdayNudges: true, toCome: [{ day: "2034-06-04", onTheDay: false, onToday: false }], nudgesADay: 1, pronouns: null, onBreak: null, rhythmNudge: { none: "no rhythm" } },
    } as unknown as TellAsk["about"];
    const { sent } = await told(ask("remind me about Lena's birthday", { about, alsoAbout: [] }), cards(plan("Dinner with Lena", [who("Lena", "f1")])));
    expect(sent).toContain("a nudge on Sun, Jun 4, a week before Lena's birthday");
    expect(sent).not.toContain("415 555");
    expect(sent).not.toContain("[phone 1]");
  });

  // A kept answer is given again without a second call (withYourDetails). Break: a resend with "[phone 1]" in it, or your
  // two numbers swapped, because the names changed how your words are numbered.
  it("comes back the same on a resend", async () => {
    const asked = ask(`Book on 628 555 0199, dinner with ${SAVED} Friday`);
    const { got, row } = await told(asked, cards(plan("Dinner with Lena", [who("Lena", "f1")], "Book on [phone 1]")));
    expect(got.answer).toMatchObject({ cards: [{ what: `Dinner with ${SAVED}`, details: "Book on 628 555 0199" }] });
    expect(JSON.parse(withYourDetails(row?.output ?? "", yourWords(asked)))).toEqual(got);
  });

  // Break: a friend with the number in the middle of their name asked about or named "Lena 415 555 0142 K. K.", or one
  // who is only a number coming back as "[phone 1]".
  it("knows them wherever the number is", async () => {
    const middle = { friends: [{ id: LENA, shortName: "Lena 415 555 0142 K." }] };
    for (const name of ["Lena K.", "Lena"]) {
      expect((await told(ask("dinner with Lena 415 555 0142 K.", middle), cards(plan("Dinner with Lena K.", [who(name, "f1")])))).card).toMatchObject({ what: "Dinner with Lena 415 555 0142 K.", friendIds: [LENA] });
    }
    const only = { friends: [{ id: LENA, shortName: "415 555 0142" }] };
    expect((await told(ask("dinner with 415 555 0142", only), cards(plan("Dinner with [phone 1]", [who("[phone 1]", "f1")])))).card).toMatchObject({ what: "Dinner with 415 555 0142", friendIds: [LENA] });
  });

  // Break: a card's words losing the number of a friend who isn't on it.
  it("keeps a card's words the change left alone", async () => {
    const what = `Ask ${SAVED} where to go`;
    const open = [{ ref: "card-1", kind: "promise" as const, what, day: "2034-05-12", time: "19:00", countsAs: "meet_up" as const, friendIds: [], pings: [] }];
    const later = await told(ask("make it 8", { cards: open }), cards({ ...plan("Ask Lena where to go", []), ref: "1", time: "20:00" }));
    expect(later.card?.what).toBe(what);
    const twice = open.map((card) => ({ ...card, friendIds: [LENA], details: `${what}, ${SAVED} knows` }));
    const same = cards({ ...plan("Ask Lena where to go", [who("Lena", "f1")], "Ask Lena where to go, Lena knows"), ref: "1", time: "20:00" });
    expect((await told(ask("make it 8", { cards: twice }), same)).card).toMatchObject({ what, details: `${what}, ${SAVED} knows` });
  });

  // Break: the number you wrote gone, one you didn't write added, or hers inside someone else's name.
  it("comes back as saved on someone else's card, when you wrote it so", async () => {
    const friends = [{ id: OTHER, shortName: "Noah" }, { id: LENA, shortName: SAVED }];
    const call = cards(plan("Ask Noah if Lena can come", [who("Noah", "f1")]));
    expect((await told(ask(`ask Noah if ${SAVED} can come`, { friends }), call)).card?.what).toBe(`Ask Noah if ${SAVED} can come`);
    const turns = [{ from: "nudge" as const, text: `Here's a plan for ${SAVED}.` }];
    expect((await told(ask("ask Noah if Lena can come", { friends, turns }), call)).card?.what).toBe("Ask Noah if Lena can come");
    const park = cards(plan("Dinner with Noah and Lena Park", [who("Noah", "f1"), who("Lena Park")]));
    expect((await told(ask(`dinner with Noah and Lena Park, not ${SAVED}`, { friends }), park)).card?.what).toBe("Dinner with Noah and Lena Park");
  });

  // Break: her number in the middle of a sentence, for a word that is a name too.
  it("isn't found in a word that isn't a name", async () => {
    const friends = [{ id: LENA, shortName: "May 415 555 0142" }];
    const { card } = await told(ask("dinner with May Friday, she may be late", { friends }), cards(plan("Dinner with May", [who("May", "f1")], "She may be late")));
    expect(card).toMatchObject({ what: "Dinner with May 415 555 0142", details: "She may be late" });
    // Saved in small letters, she's found with a capital too.
    const small = { friends: [{ id: LENA, shortName: "lena 415 555 0142" }] };
    expect((await told(ask("dinner with lena", small), cards(plan("Dinner with Lena", [who("lena", "f1")])))).card?.what).toBe("Dinner with lena 415 555 0142");
  });

  // Break: a card that says Lena Kim beside "Which Lena do you mean?".
  it("is named as you wrote it while Nudge asks which one", async () => {
    const friends = [{ id: LENA, shortName: "Lena K.", fullName: "Lena Kim 415 555 0142" }, { id: OTHER, shortName: "Lena P.", fullName: "Lena Park" }];
    const { got, card } = await told(ask("dinner with Lena friday", { friends }), cards(plan("Dinner with Lena Kim", [who("Lena", "f1")])));
    expect([got.line, card?.what]).toEqual(["Which Lena do you mean, Lena K. or Lena P.?", "Dinner with Lena"]);
  });

  // Break: two friends sent as "Lena" with nothing to tell them apart.
  it("keeps a marker when another friend would read the same", async () => {
    const friends = [{ id: LENA, shortName: SAVED }, { id: OTHER, shortName: "Lena" }];
    const { sent, card } = await told(ask(`dinner with ${SAVED} friday`, { friends }), cards(plan("Dinner with Lena [phone 1]", [who("Lena [phone 1]", "f1")])));
    expect(sent.replaceAll("\\", "")).toContain('{"ref":"f1","name":"Lena [phone 1]"},{"ref":"f2","name":"Lena"}');
    expect(card).toMatchObject({ what: `Dinner with ${SAVED}`, friendIds: [LENA] });
  });

  // Break: an offer to change a saved promise left in, because Nudge names it without her number.
  it("is known in a saved promise's title", async () => {
    const saved = [{ id: randomUUID(), what: `Coffee with ${SAVED}`, day: "2034-05-20", time: "10:00", friendIds: [LENA], countsAs: "meet_up", pings: [] }] as unknown as TellAsk["saved"];
    const about = { id: LENA, shortName: SAVED, rhythm: null, recent: [], notes: [], patterns: [] };
    const talk = "You have Coffee with Lena on May 20. Want a reminder for Coffee with Lena?";
    expect((await told(ask(`what's on with ${SAVED}`, { saved, about }), formAnswer({ kind: "talk", talk, cards: [], refs: [] }))).line).toBe("You have Coffee with Lena on May 20.");
  });

  // You can type the name as saved, or pick it. Break: "Lena ❤️ [phone 1]" sent.
  it("finds a name with an emoji before its number", async () => {
    const friends = [{ id: LENA, shortName: SAVED, saved: "Lena ❤️ 415 555 0142" }];
    const { sent, card } = await told(ask("dinner with Lena ❤️ 415 555 0142 friday", { friends }), cards(plan("Dinner with Lena", [who("Lena ❤️", "f1")])));
    expect(sent).toContain("dinner with Lena friday");
    expect(sent).not.toContain("[phone 1]");
    expect(card?.friendIds).toEqual([LENA]);
  });
});
