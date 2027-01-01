import { randomUUID } from "node:crypto";
import type { Message, MessageCreateParamsNonStreaming } from "@anthropic-ai/sdk/resources/messages";
import pg from "pg";
import { afterAll, beforeEach, describe, expect, it } from "vitest";
import { APP_GUIDE } from "../../src/modules/ai/app-guide.js";
import type { Ai } from "../../src/modules/ai/nudges.js";
import { SCREEN_MAX_TOKENS } from "../../src/modules/ai/screen.js";
import { tell, type TellAsk } from "../../src/modules/ai/tell.js";
import { formAnswer } from "../support/tell-form.js";

// Talk first (specs/010-nudge-agent, "Talk first, save when you're ready"; Tim's board, 2026-12-20): Nudge answers in
// its own words and offers cards only when there's something to keep. Anthropic is faked, ai_calls is the real table.
// The calls happen in March 2032, which only this test uses and clears.
const pool = new pg.Pool({ connectionString: process.env.DATABASE_URL, max: 2 });
// Wed Mar 17 2032, 3 PM in New York.
const NOW = new Date("2032-03-17T19:00:00Z");
const PRIYA = randomUUID();

const clearMonth = () => pool.query("delete from ai_calls where created_at >= '2032-03-01' and created_at < '2032-04-01'");
beforeEach(clearMonth);
afterAll(async () => {
  await clearMonth();
  await pool.end();
});

async function newUser() {
  const id = randomUUID();
  await pool.query("insert into users (id, time_zone, agent_consent_at) values ($1, 'America/New_York', $2)", [id, NOW]);
  return { id, timeZone: "America/New_York" };
}
const results = async (userId: string) =>
  (await pool.query<{ result: string }>("select result from ai_calls where user_id = $1 and purpose = 'tell'", [userId])).rows.map((r) => r.result);

const message = (json: unknown): Message =>
  ({
    id: "msg_test",
    type: "message",
    role: "assistant",
    model: "claude-haiku-5-5",
    content: [{ type: "text", text: JSON.stringify(json), citations: null }],
    stop_reason: "end_turn",
    stop_sequence: null,
    usage: { input_tokens: 900, output_tokens: 200 },
  }) as Message;
// Anthropic, faked: the safety check (the small request) passes, the message answers `talk` with the cards it offers
// (`offer`) and the numbers of the notes it used (`refs`).
const talking = (talk: string, offer: unknown[] = [], refs: number[] = []) =>
  answering({ kind: "talk", talk, cards: offer, refs });
function answering(answer: Parameters<typeof formAnswer>[0]) {
  const sent: MessageCreateParamsNonStreaming[] = [];
  const ai: Ai = {
    ask: (request) => {
      sent.push(request);
      if (request.max_tokens === SCREEN_MAX_TOKENS) return Promise.resolve(message({ harmful: false, self_harm: false }));
      return Promise.resolve(message(formAnswer(answer)));
    },
    report: () => undefined,
  };
  return { ai, sent };
}

const ask = (text: string): TellAsk => ({
  text,
  spoken: false,
  friends: [{ id: PRIYA, shortName: "Priya" }],
  today: "2032-03-17",
  date: "2032-03-17",
  time: "15:00",
  timeZone: "America/New_York",
  clock: NOW,
  pinned: null,
  // The board's chat starts with the news, so "maybe saturday?" is about Priya (code takes a friend only when the chat
  // names them).
  turns: [{ from: "you", text: "Priya got the Figma job!!" }],
  cards: [],
  about: null,
  alsoAbout: [],
  me: [],
  saved: [],
});
// The board's offer: "Saturday works, nothing else is on that evening. Make it a promise for Sat?"
const dinner = {
  kind: "promise",
  ref: "",
  what: "Dinner to celebrate the new job",
  details: "The Thai place on Valencia",
  day: "Saturday",
  dayAsDate: "2032-03-20",
  dayFromNote: 0,
  time: "19:00",
  timeWords: "7pm",
  friends: [{ name: "Priya", friend: "f1", between: [] }],
  countsAs: "meet_up",
  pings: [],
  needed: [],
};
const offered = { what: "Dinner to celebrate the new job", day: "2032-03-20", time: "19:00", friendIds: [PRIYA], unknownNames: [] };

describe("a talk answer", () => {
  // The board's "talking it over": news, then Nudge's own words and a follow-up, no card. Break: the model's words
  // swapped for a server line, a card made up, or your phone number left as its marker.
  it("shows Nudge's own words, with no card while you're talking it over", async () => {
    const user = await newUser();
    const words = "That's big news. Are you thinking a night out, or a small gift? Her number's [phone 1] if you want to ask.";
    const told = await tell(talking(words).ai, pool, user, ask("Priya got the Figma job!! 415 555 0132"), randomUUID(), NOW);
    expect(told).toEqual({
      outcome: "answered",
      line: "That's big news. Are you thinking a night out, or a small gift? Her number's 415 555 0132 if you want to ask.",
      answer: { kind: "talk", cards: [], notes: [] },
    });
    expect(await results(user.id)).toEqual(["ok"]);
  });

  // The board's "the offer": the filled card under Nudge's question, checked as any card is (Priya matched, Saturday
  // read by code). Break: the offer dropped, or passed through with the name and day words unread.
  it("offers filled cards under Nudge's question", async () => {
    const user = await newUser();
    const words = "Saturday works, nothing else is on that evening. Make it a promise for Sat?";
    const told = await tell(talking(words, [dinner]).ai, pool, user, ask("oh yes. maybe saturday?"), randomUUID(), NOW);
    expect(told).toMatchObject({ outcome: "answered", line: words, answer: { kind: "talk", cards: [offered] } });
  });

  // Spec, "What you can do when F9 is done", item 3: news with a time gets a sentence or two, with a note and a reminder offered under them. The AI
  // calls that "news", and the app gets it as talk. Break: "news" sent to a phone that doesn't know it, or the
  // words swapped for the server's line.
  it("answers news with a time as talk, with its note and reminder", async () => {
    const user = await newUser();
    const words = "Big move! Want me to save that as a note, with a reminder for the day Priya leaves?";
    const priya = { name: "Priya", friend: "f1", between: [] };
    const note = { kind: "note", line: "Priya is moving to Lisbon in July", friend: priya };
    const leaves = {
      kind: "reminder",
      ref: "",
      what: "Priya moves to Lisbon",
      details: "",
      friend: priya,
      happensOn: "in July",
      happensOnAsDate: "2032-07-01",
      dayFromNote: 0,
      pings: [],
      needed: [],
    };
    const { ai } = answering({ kind: "news", talk: words, cards: [note, leaves] });
    expect(await tell(ai, pool, user, ask("Priya's moving to Lisbon in July"), randomUUID(), NOW)).toMatchObject({
      outcome: "answered",
      line: words,
      answer: {
        kind: "talk",
        cards: [
          { kind: "note", line: "Priya is moving to Lisbon in July", friendId: PRIYA },
          { kind: "reminder", what: "Priya moves to Lisbon", friendId: PRIYA, happensOn: "2032-07-01", pings: [] },
        ],
      },
    });
  });

  // Spec: "Code drops any reply that claims something was saved … with cards offered it shows them under the server's
  // line; with none it shows the fixed can't-help line". Break: "I've added…" shown while nothing is saved.
  it("drops words that claim a save: the offer stays under Nudge's own line, or can't help with none", async () => {
    const user = await newUser();
    const claim = "Done! I've added dinner with Priya on Saturday.";
    expect(await tell(talking(claim, [dinner]).ai, pool, user, ask("maybe saturday?"), randomUUID(), NOW)).toMatchObject({
      outcome: "answered",
      line: "Here's a plan for Priya.",
      answer: { kind: "cards", cards: [offered] },
    });
    expect(await tell(talking(claim).ai, pool, user, ask("maybe saturday?"), randomUUID(), NOW)).toEqual({ outcome: "cannot_help" });
    // Logged as an answer that failed a check, so the logs tell it from the model's own can't help.
    expect((await results(user.id)).sort()).toEqual(["bad_answer", "ok"]);
  });

  // Spec, "Talk first": one untrue sentence costs itself and what follows, never the answer before it. Break: the whole
  // answer swapped for the can't-help line, or words that lean on the claim ("It will ping at 9") left standing.
  it("keeps the sentences before an untrue one", async () => {
    const user = await newUser();
    const good = "Priya starts at Figma on Monday. A card would be a nice touch.";
    for (const bad of ["I've added a reminder. It will ping at 9 AM.", "You've earned 40 stars with Priya."]) {
      expect(await tell(talking(`${good} ${bad}`).ai, pool, user, ask("any thoughts?"), randomUUID(), NOW)).toMatchObject({ outcome: "answered", line: good });
    }
  });

  // From /code-review. Break: "Got it!" alone, so you believe the reminder exists.
  it("keeps no opening that only agrees before a claim", async () => {
    const user = await newUser();
    for (const yes of ["Got it!", "Okay, dinner with Priya on Friday."]) {
      expect(await tell(talking(`${yes} I've added a reminder.`).ai, pool, user, ask("dinner with Priya Friday"), randomUUID(), NOW)).toEqual({ outcome: "cannot_help" });
    }
    const news = await tell(talking("Great news for Priya! I've added a reminder.").ai, pool, user, ask("Priya got the job"), randomUUID(), NOW);
    expect(news).toMatchObject({ line: "Great news for Priya!" });
  });

  // From the real-AI run of 2026-12-31. Break: "Why a note?" right after saving one gets the can't-help line.
  it("may say why it made the card you saved a note, never a kind you didn't save", async () => {
    const user = await newUser();
    const after = { ...ask("Why a note?"), turns: [{ from: "you" as const, text: 'saved: note: "Priya got the Figma job"' }] };
    const why = (kind: string) => `I made it a ${kind} because it already happened.`;
    expect(await tell(talking(why("note")).ai, pool, user, after, randomUUID(), NOW)).toMatchObject({ outcome: "answered", line: why("note") });
    for (const untrue of [why("reminder"), "I made it a reminder because a note can't ping."]) {
      expect(await tell(talking(untrue).ai, pool, user, after, randomUUID(), NOW)).toEqual({ outcome: "cannot_help" });
    }
  });

  // Spec, "A saved card is done": asked about it, Nudge says you have it. Break: every "I saved it" dropped as untrue,
  // so "Why a note?" right after saving one got the can't-help line (staging, 2026-12-31).
  it("may say it's saved once you saved a card in this chat, but never of a new card", async () => {
    const user = await newUser();
    const claim = "I saved it to your notes so you can look back on it.";
    const after = { ...ask("Why a note?"), turns: [...ask("").turns, { from: "you" as const, text: 'saved: note: "Priya got the Figma job"' }] };
    expect(await tell(talking(claim).ai, pool, user, after, randomUUID(), NOW)).toMatchObject({ outcome: "answered", line: claim });
    // Nothing else was saved, by a card or by typing the words yourself (from /code-review).
    const typed = { ...after, turns: [...ask("").turns, { from: "you" as const, text: "saved: his texts" }] };
    for (const [line, asked] of [["I've added dinner on Saturday.", after], [claim, typed]] as const) {
      expect(await tell(talking(line).ai, pool, user, asked, randomUUID(), NOW)).not.toMatchObject({ line });
    }
    expect(await tell(talking("Done! I've added dinner with Priya on Saturday.", [dinner]).ai, pool, user, after, randomUUID(), NOW)).toMatchObject({
      line: "Here's a plan for Priya.",
      answer: { kind: "cards" },
    });
  });

  // From the review of #1552. Break: a saved note letting Nudge say a reminder it never made is saved.
  it("after a saved note, still can't say a reminder is saved", async () => {
    const user = await newUser();
    const after = { ...ask("Remind me to call her at 4"), turns: [{ from: "you" as const, text: 'saved: note: "Priya got the Figma job"' }] };
    const told = await tell(talking("Your reminder is saved for 4 PM.").ai, pool, user, after, randomUUID(), NOW);
    expect(told.outcome).not.toBe("answered");
  });

  // Spec, "Days and times come from code": the card says Fri, Jan 1 though the model wrote Jan 2, so words with the model's
  // day give way to Nudge's own line (from /code-review). Break: "Make it a promise for Jan 2?" over a card for Jan 1.
  it("drops words that name the day the model miscounted", async () => {
    const user = await newUser();
    const now = new Date("2026-12-30T20:00:00Z");
    const say = (words: string, dayAsDate = "2027-01-02", day = "friday") => {
      const asked = { ...ask("maybe dinner with Priya friday?"), today: "2026-12-30", date: "2026-12-30", clock: now };
      return tell(talking(words, [{ ...dinner, day, dayAsDate }]).ai, pool, user, asked, randomUUID(), now);
    };
    const card = { day: "2027-01-01", needed: [] };
    const fine = "Sounds fun. Make it a promise for Friday?";
    expect(await say(fine)).toMatchObject({ line: fine, answer: { kind: "talk", cards: [card] } });
    for (const words of ["Make it a promise for Jan 2?", "Make it a promise for January 2nd?", "Sounds fun. Make it a promise for Saturday?"]) {
      // The same slip with the year that is ending.
      for (const dayAsDate of ["2027-01-02", "2026-01-02"]) {
        expect(await say(words, dayAsDate)).toMatchObject({ line: "Here's a plan for Priya.", answer: { kind: "cards", cards: [card] } });
      }
    }
    // The day with its time left on it is the same slip (from /code-review).
    expect(await say("Make it a promise for Saturday?", "2027-01-02", "friday 7pm")).toMatchObject({ line: "Here's a plan for Priya.", answer: { kind: "cards", cards: [card] } });
    // Two days, both a day late: "Sunday" is the other card's own day, and "Jan 4" is nobody's.
    const two = (words: string, yours = "maybe help Priya move saturday and sunday?", read = [["saturday", "2027-01-03"], ["sunday", "2027-01-04"]]) => {
      const asked = { ...ask(yours), today: "2026-12-30", date: "2026-12-30", clock: now };
      const cards = read.map(([day, dayAsDate]) => ({ ...dinner, what: "Help Priya move", day, dayAsDate }));
      return tell(talking(words, cards).ai, pool, user, asked, randomUUID(), now);
    };
    const days = [{ day: "2027-01-02", needed: [] }, { day: "2027-01-03", needed: [] }];
    const plain = "Kind of you. Make it a promise for Saturday and one for Sunday?";
    expect(await two(plain)).toMatchObject({ line: plain, answer: { kind: "talk", cards: days } });
    expect(await two("Make it a promise for Jan 3 and one for Jan 4?")).toMatchObject({ answer: { kind: "cards", cards: days } });
    expect(await two("Make it a promise for Saturday, Jan 3 and one for Sunday?")).toMatchObject({ line: "Here are 2 plans for Priya.", answer: { cards: days } });
    // The other card's day is a Saturday too, but as a date, so "Saturday" can still be the miscounted Friday.
    expect(await two("Make it a promise for Saturday?", "maybe help Priya move friday?", [["friday", "2027-01-02"], ["Jan 9", "2027-01-09"]])).toMatchObject({
      line: "Here are 2 plans for Priya.",
      answer: { cards: [{ day: "2027-01-01", needed: [] }, { day: "2027-01-09", needed: [] }] },
    });
    // One that repeats says code's day too, and a day that is one of its own is no miscount.
    expect(await say("Make it a promise from Sat, Jan 2?", "2027-01-02", "every other Friday")).toMatchObject({ line: "Here's a plan for Priya.", answer: { cards: [card] } });
    const right = "Make it a promise from Fri, Jan 1?";
    expect(await say(right, "2027-01-01", "every Thursday and Friday")).toMatchObject({ line: right });
  });

  // Spec: Nudge asks only for what's missing ("Who is Lily?", "Which day…?"), also under an offer (from /code-review).
  // Break: an offered card with a stranger on it, and nobody asks who.
  it("asks who a name is when an offered card has a stranger on it", async () => {
    const lily = { ...dinner, friends: [{ name: "Lily", friend: "", between: [] }] };
    const words = "Sounds fun. Make it a promise for Sat?";
    const told = await tell(talking(words, [lily]).ai, pool, await newUser(), ask("dinner with Lily saturday?"), randomUUID(), NOW);
    expect(told).toMatchObject({ line: "Sounds fun. Make it a promise for Sat? Who is Lily?", answer: { kind: "talk" } });
  });

  // Spec, "Answers about Nudge itself" (Tim, 2026-12-23): asked for a number that's in your notes, the reply shows it,
  // put back by code. Break: the number sent to Claude or kept in the log, "[phone 1]" shown, or the number on a card you
  // didn't put it on.
  it("shows a number from your notes when asked, never sent and never logged", async () => {
    const user = await newUser();
    const notes = [{ written: "2032-03-01", text: "Priya's new number is 415 555 0142, or priya@example.com", on: null, fact: false, reach: { to: "you" as const } }];
    const asked = { ...ask("what's Priya's new number?"), about: { id: PRIYA, shortName: "Priya", rhythm: null, recent: [], notes, patterns: [] } };
    const words = "Priya's number is [phone 1], and her email is [Email 1].";
    const { ai, sent } = talking(words, [{ ...dinner, details: "Call [phone 1]" }], [1]);
    const told = await tell(ai, pool, user, asked, randomUUID(), NOW);
    expect(told).toMatchObject({
      line: "Priya's number is 415 555 0142, and her email is priya@example.com.",
      answer: { kind: "talk", cards: [{ details: "Call" }], notes: ["2032-03-01"] },
    });
    const { rows } = await pool.query<{ output_text: string }>("select output_text from ai_calls where user_id = $1 and purpose = 'tell'", [user.id]);
    expect(rows[0]?.output_text).toContain("Priya's number is [phone 1], and her email is [email 1].");
    expect(`${JSON.stringify(sent)}${JSON.stringify(rows)}`).not.toMatch(/0142|priya@/);
  });

  // From /code-review. Break: half a number kept in the log because a shorter one is inside it, or a hole where the marker
  // in a saved promise's title was, which a resend would then show.
  it("logs each number it shows as its own marker, in a saved promise's title too", async () => {
    const notes = [{ written: "2032-03-01", text: "Priya is on 555-0142 at home, 415-555-0142 at work", on: null, fact: false, reach: { to: "you" as const } }];
    const about = { id: PRIYA, shortName: "Priya", rhythm: null, recent: [], notes, patterns: [] };
    const saved = [{ id: randomUUID(), what: "Call Priya 415 555 0177", day: "2032-03-20", time: null, friendIds: [PRIYA], countsAs: "call", pings: [] }] as unknown as TellAsk["saved"];
    const logged = async (words: string, line: string) => {
      const user = await newUser();
      expect(await tell(talking(words).ai, pool, user, { ...ask("what are Priya's numbers?"), about, saved }, randomUUID(), NOW)).toMatchObject({ line });
      return (await pool.query<{ output_text: string }>("select output_text from ai_calls where user_id = $1 and purpose = 'tell'", [user.id])).rows[0]?.output_text;
    };
    expect(await logged("Home is [phone 1], work is [phone 2].", "Home is 555-0142, work is 415-555-0142.")).toContain("Home is [phone 1], work is [phone 2].");
    expect(await logged("You have Call Priya [phone 3] on Saturday.", "You have Call Priya 415 555 0177 on Saturday.")).toContain("You have Call Priya [phone 3] on Saturday.");
  });

  // A marker Claude was never sent stands for nothing, or for a number it doesn't know is there (from /code-review).
  // Break: a sentence with a hole in it, or the number in a friend's saved name shown as if it had been read.
  it("drops words that use a contact detail it was never sent", async () => {
    const named = { ...ask("what's Priya's new number?"), friends: [{ id: PRIYA, shortName: "Priya 415 555 0142" }] };
    expect(await tell(talking("Her new number is [phone 2].").ai, pool, await newUser(), named, randomUUID(), NOW)).toEqual({ outcome: "cannot_help" });
    expect(await tell(talking("Her new number is [phone 1].").ai, pool, await newUser(), named, randomUUID(), NOW)).toEqual({ outcome: "cannot_help" });
  });

  // How Nudge works (spec, "Answers about Nudge itself"). Break: the guide not sent, or sent apart from the cached rules, so
  // every message pays for it; the guide's numbers taken for made-up ones; or a made-up count let through with them.
  it("explains Nudge from its guide, whose numbers never back up a count of yours", async () => {
    const stars = "You get stars for showing up for a friend: 10 for a text, 20 for a call, 40 for meeting up. They don't buy anything yet.";
    const { ai, sent } = talking(stars);
    expect(await tell(ai, pool, await newUser(), ask("what's a star?"), randomUUID(), NOW)).toMatchObject({ outcome: "answered", line: stars, answer: { kind: "talk", cards: [] } });
    const system = sent.find((request) => request.max_tokens !== SCREEN_MAX_TOKENS)?.system;
    expect(system?.[0]).toMatchObject({ text: expect.stringContaining(APP_GUIDE) as string, cache_control: { type: "ephemeral" } });
    expect(await tell(talking("You've earned 40 stars with Priya.").ai, pool, await newUser(), ask("how am I doing?"), randomUUID(), NOW)).toEqual({ outcome: "cannot_help" });
  });

  // Spec: "Can I share a promise with Noah?" isn't in the guide, so Nudge offers to send it as feedback, and a yes gives
  // the feedback card with the question as its words. Break: the offer dropped as a claim, the yes sent without the
  // question it answers, a card that says "yes", or Nudge asking again after the yes.
  it("offers to send a question it can't answer as feedback, and a yes gives the card with that question", async () => {
    const user = await newUser();
    const question = "Can I share a promise with Priya?";
    const offer = "I don't know that one. Want to send it as feedback?";
    expect(await tell(talking(offer).ai, pool, user, { ...ask(question), turns: [] }, randomUUID(), NOW)).toMatchObject({ line: offer, answer: { kind: "talk", cards: [] } });
    const { ai, sent } = answering({ kind: "feedback", words: question });
    const turns: TellAsk["turns"] = [{ from: "you", text: question }, { from: "nudge", text: offer }];
    expect(await tell(ai, pool, user, { ...ask("yes"), turns }, randomUUID(), NOW)).toMatchObject({
      outcome: "answered",
      line: "Here it is as feedback. Change anything you like, then send it.",
      answer: { kind: "feedback", words: question },
    });
    const said = JSON.stringify(sent.find((request) => request.max_tokens !== SCREEN_MAX_TOKENS)?.messages);
    expect(said).toContain(question);
    expect(said).toContain(offer);
    // Whatever the model makes of the yes (evals, 2026-12-24): a promise with no day, or no answer at all.
    for (const wrong of [{ kind: "cards", cards: [dinner] }, { kind: "cannot_help" }, { kind: "unclear" }] as Parameters<typeof formAnswer>[0][]) {
      expect(await tell(answering(wrong).ai, pool, user, { ...ask("yes"), turns }, randomUUID(), NOW)).toMatchObject({ answer: { kind: "feedback", words: question } });
    }
    // Longer than feedback takes, so the card could never be sent: left to the model.
    const long: TellAsk["turns"] = [{ from: "you", text: "a".repeat(2_001) }, { from: "nudge", text: offer }];
    expect(await tell(answering({ kind: "cannot_help" }).ai, pool, user, { ...ask("yes"), turns: long }, randomUUID(), NOW)).toEqual({ outcome: "cannot_help" });
  });

  // Coordinator's pick under Tim's "working well over strict rules" (2026-12-20): a long reply is cut at the last
  // full sentence within 400 characters; with none, it's dropped like a claim. Break: a long reply thrown away whole,
  // or shown past 400.
  it("cuts a long reply at its last full sentence within 400 characters", async () => {
    const user = await newUser();
    const first = "She's vegetarian. You also wrote that she loved the Thai place on Valencia.";
    const long = `${first} ${"x".repeat(400)}.`;
    expect(await tell(talking(long).ai, pool, user, ask("anything food-wise?"), randomUUID(), NOW)).toMatchObject({ line: first });
    const unbroken = `${"y".repeat(401)}.`;
    expect(await tell(talking(unbroken, [dinner]).ai, pool, user, ask("anything food-wise?"), randomUUID(), NOW)).toMatchObject({
      line: "Here's a plan for Priya.",
      answer: { kind: "cards" },
    });
    expect(await tell(talking(unbroken).ai, pool, user, ask("anything food-wise?"), randomUUID(), NOW)).toEqual({ outcome: "cannot_help" });
  });

  // Spec: Nudge answers from your notes, "each answer naming the note and its day"; the board's day chips under the
  // reply (T6). The model gives the numbers of the notes it used, code answers each one's written day. Break: the
  // days missing, a day repeated for two lines of the same note, a number Nudge was never sent shown as a day, or
  // more days than fit beside the AI tag.
  it("answers the days of the notes its words used", async () => {
    const about = {
      id: PRIYA,
      shortName: "Priya",
      rhythm: null,
      recent: [],
      notes: [
        { written: "2032-03-02", text: "Priya is vegetarian", on: null, fact: false, reach: { to: "you" as const } },
        { written: "2032-03-09", text: "She loved the Thai place on Valencia", on: null, fact: false, reach: { to: "you" as const } },
        { written: "2032-03-09", text: "Wants to try climbing", on: null, fact: false, reach: { to: "you" as const } },
      ],
      patterns: [],
    };
    const words = "She's vegetarian, and she loved the Thai place on Valencia.";
    const told = await tell(talking(words, [], [2, 3, 1, 9]).ai, pool, await newUser(), { ...ask("anything food-wise for Priya?"), about }, randomUUID(), NOW);
    expect(told).toEqual({ outcome: "answered", line: words, answer: { kind: "talk", cards: [], notes: ["2032-03-09", "2032-03-02"] } });
    // At most 2 days, as the board shows them: more would squeeze the chips beside the AI tag to "M…" (from
    // /code-review). The first ones Nudge gave.
    const more = { ...about, notes: [...about.notes, { written: "2032-03-12", text: "Moved to SF in March", on: null, fact: false, reach: { to: "you" as const } }] };
    const three = await tell(talking(words, [], [4, 1, 2]).ai, pool, await newUser(), { ...ask("what do I know about Priya?"), about: more }, randomUUID(), NOW);
    expect(three).toMatchObject({ answer: { kind: "talk", notes: ["2032-03-12", "2032-03-02"] } });
    // With no friend's notes sent, no days, whatever numbers come back.
    const none = await tell(talking(words, [], [1]).ai, pool, await newUser(), ask("anything food-wise?"), randomUUID(), NOW);
    expect(none).toMatchObject({ answer: { kind: "talk", notes: [] } });
  });
});
