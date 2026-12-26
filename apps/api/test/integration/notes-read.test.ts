import { randomUUID } from "node:crypto";
import type { Message, MessageCreateParamsNonStreaming } from "@anthropic-ai/sdk/resources/messages";
import pg from "pg";
import { afterAll, beforeAll, beforeEach, describe, expect, it } from "vitest";
import type { Ai } from "../../src/modules/ai/nudges.js";
import { readLines } from "../../src/modules/ai/read-lines.js";
import { CONSENT_VERSION } from "../../src/modules/me/users.js";
import { type Audience, createKnowsStore, factsFor } from "../../src/modules/notes/knows.js";
import { testAccounts, type TestAccounts } from "../support/accounts.js";
import { promiseHelpers, type Signed } from "../support/promises.js";

// Notes' reading call (specs/015-notes, "Reading a line"; tasks S5), with Anthropic faked and the real database. Mon
// Jun 14 2032, 10 AM in Los Angeles: a month only this test's calls use. Never the real AI (AI tests paused).
const pool = new pg.Pool({ connectionString: process.env.DATABASE_URL, max: 2 });
let accounts: TestAccounts;
const { call, signedUp, friend } = promiseHelpers(() => accounts);
const DAY = "2032-06-14";
const NOW = new Date("2032-06-14T17:00:00Z");

interface Sent {
  friends: { ref: string; name: string }[];
  lines: { ref: string; text: string; above: { text: string; about: string[] }[] }[];
  known: { ref: string; about: string[]; text: string }[];
}
interface Answer {
  ref: string;
  who: string[];
  unsure: { said: string; likely: string[]; person: string }[];
  dateWords: string[];
  lasting: boolean;
  fact: string | null;
  share: "open" | "them" | "private";
  replaces: string[];
}
const requests: Sent[] = [];
// What the fake Anthropic answers for what it was sent.
let answerFor: (sent: Sent) => Partial<Answer>[] = () => [];
let stopReason: Message["stop_reason"] = "end_turn";
const ai: Ai = {
  ask: (request: MessageCreateParamsNonStreaming) => {
    const sent = JSON.parse(request.messages[0]?.content as string) as Sent;
    requests.push(sent);
    const lines = answerFor(sent).map((l) => ({ who: [], unsure: [], dateWords: [], lasting: false, fact: null, share: "open", replaces: [], ...l }));
    return Promise.resolve({
      content: [{ type: "text", text: JSON.stringify({ lines }), citations: null }],
      stop_reason: stopReason,
      usage: { input_tokens: 800, output_tokens: 120 },
    } as Message);
  },
  report: () => undefined,
};
const ref = (sent: Sent, text: string): string => sent.lines.find((l) => l.text === text)?.ref ?? "missing";
const friendRef = (sent: Sent, name: string): string => sent.friends.find((f) => f.name === name)?.ref ?? "missing";

interface Line {
  id: string;
  text: string;
  tags: { friendId: string; state: string }[];
  me: string | null;
  known: string | null;
  unsure: { said: string; friendIds: string[] }[];
  dates: { place: number; on: string; until: string | null; span: string; sure: boolean }[];
}
const line = (text: string) => ({ id: randomUUID(), text });
const page = async (who: Signed) => (await call(who, "GET", `/v1/notes/${DAY}`)).json<{ version: string | null; lines: Line[] }>();
const save = async (who: Signed, lines: { id: string; text: string }[]) =>
  call(who, "PUT", `/v1/notes/${DAY}`, { version: (await page(who)).version, lines });
const read = (who: Signed) => readLines(ai, pool, who.id, NOW, true);
const allow = (who: Signed, version = CONSENT_VERSION) => call(who, "POST", "/v1/agent/consent", { allow: true, version });
// What the AI may get about a friend for that audience: each fact's source line and words.
const factsAbout = async (who: Signed, friendId: string, audience: Audience = { to: "group" }) =>
  factsFor(audience, (await createKnowsStore(pool).knows(who.id, friendId, DAY))?.facts ?? [], DAY).map((f) => [f.lineId, f.text]);

const clearMonth = () => pool.query("delete from ai_calls where created_at >= '2032-06-01' and created_at < '2032-07-01'");
let a: Signed;
let priya: string;
beforeAll(async () => {
  await clearMonth();
  accounts = await testAccounts(pool, { ai });
});
beforeEach(async () => {
  accounts.clock.now = NOW;
  requests.length = 0;
  answerFor = () => [];
  stopReason = "end_turn";
  a = await signedUp("America/Los_Angeles");
  await allow(a);
  priya = await friend(a, "Priya");
  await friend(a, "Noah");
});
afterAll(async () => {
  await clearMonth();
  await accounts.app.close();
  await pool.end();
});

describe("readLines", () => {
  // The spec's example: "She's been vegetarian" after a Priya line is Priya's, with the Priya line above it as context;
  // "I'm away Jan 3 to 10" is Me. Each line is read once, and again only when its words change. Break: Nudge's tag
  // missing, context left out, or a read line sent again.
  it("tags each new line once, with tagged lines above it as context", async () => {
    const job = line("Priya got the Figma job");
    const veg = line("She's been vegetarian since last year");
    const away = line("I'm away Jan 3 to 10");
    await save(a, [job, veg, away]);
    answerFor = (sent) => [
      { ref: ref(sent, job.text), who: [friendRef(sent, "Priya")] },
      { ref: ref(sent, veg.text), who: [friendRef(sent, "Priya")], lasting: true, fact: "Priya is vegetarian" },
      { ref: ref(sent, away.text), who: ["me"] },
    ];
    await read(a);
    const first = requests[0] as Sent;
    expect(first.lines.find((l) => l.text === veg.text)?.above).toEqual([{ text: job.text, about: [friendRef(first, "Priya")] }]);
    expect((await page(a)).lines.map((l) => [l.tags, l.me])).toEqual([
      [[{ friendId: priya, state: "auto" }], null],
      [[{ friendId: priya, state: "auto" }], null],
      [[], "auto"],
    ]);
    // What Nudge knows has no route until S6.
    const known = await pool.query("select known, known_text from note_lines where id = $1", [veg.id]);
    expect(known.rows).toEqual([{ known: "nudge", known_text: "Priya is vegetarian" }]);
    await read(a);
    expect(requests).toHaveLength(1);
    await save(a, [job, { id: veg.id, text: "She's been vegan since last year" }, away]);
    await read(a);
    expect(requests[1]?.lines.map((l) => l.text)).toEqual(["She's been vegan since last year"]);
  });

  // Spec: "A line about nobody stays private: never sent again (not even as context)"; "Lines with crisis words are never
  // sent"; "code checks each label is on the list". Break: the pasta line sent as context, a crisis line sent, or a
  // made-up label tagging someone.
  it("never sends a line about nobody again, nor a crisis line, and ignores labels not on the list", async () => {
    const pasta = line("Need to try that lemon pasta recipe");
    const crisis = line("Some days I want to end it all");
    await save(a, [pasta, crisis]);
    answerFor = (sent) => [{ ref: ref(sent, pasta.text), who: ["none", "f9"] }];
    await read(a);
    expect(requests[0]?.lines.map((l) => l.text)).toEqual([pasta.text]);
    const after = line("She's moving to Denver");
    await save(a, [pasta, crisis, after]);
    await read(a);
    expect(requests[1]?.lines).toEqual([{ ref: expect.any(String) as string, text: after.text, above: [] }]);
    expect((await page(a)).lines.map((l) => l.tags)).toEqual([[], [], []]);
  });

  // Spec: the reading call copies date words and code reads them ("wensday", a typo code skips on save); words not in
  // the line are no date; a date you removed never comes back from the same words; the same words twice are one chip
  // (from /code-review). Break: a typo left undated, an invented date saved, No date undone by the reading call, or two
  // Wednesday chips.
  it("dates the line from the words it copies, never over a removed date", async () => {
    const surgery = line("Noah's surgery wensday");
    const dinner = line("Dinner with Priya on Friday");
    await save(a, [surgery, dinner]);
    await call(a, "PATCH", `/v1/notes/lines/${dinner.id}`, { date: { place: 1, to: null } });
    answerFor = (sent) => [
      { ref: ref(sent, surgery.text), dateWords: ["wensday", "Wensday"] },
      { ref: ref(sent, dinner.text), dateWords: ["Friday", "Jan 5"] },
    ];
    await read(a);
    expect((await page(a)).lines.map((l) => l.dates)).toEqual([[{ place: 1, on: "2032-06-16", until: null, span: "day", sure: true }], []]);
    // From /code-review: a removed span written another way ("Jan 3 - 10") still keeps "Jan 3" from coming back.
    const trip = line("Priya's trip Jan 3 to 10");
    await save(a, [surgery, dinner, trip]);
    await call(a, "PATCH", `/v1/notes/lines/${trip.id}`, { date: { place: 1, to: null } });
    await save(a, [surgery, dinner, { id: trip.id, text: "Priya's trip Jan 3 - 10" }]);
    answerFor = (sent) => [{ ref: ref(sent, "Priya's trip Jan 3 - 10"), dateWords: ["Jan 3"] }];
    await read(a);
    expect((await page(a)).lines[2]?.dates).toEqual([]);
  });

  // Spec decision 22: plain statements are kept, sensitive ones too; a private one (a diagnosis) never reaches a
  // friend or a group, an open one (a food need) does, and changed words count as private until read again. Break: the
  // AI's share answer not stored, a private fact passed on, or an edited line keeping its old answer.
  it("keeps private facts from friends, and an edited line until it's read again", async () => {
    const diagnosis = line("Priya was diagnosed with depression");
    const pork = line("Priya doesn't eat pork");
    await save(a, [diagnosis, pork]);
    answerFor = (sent) => [
      { ref: ref(sent, diagnosis.text), lasting: true, fact: "Priya has depression", share: "private" },
      { ref: ref(sent, pork.text), lasting: true, fact: "Priya doesn't eat pork" },
    ];
    await read(a);
    expect(await factsAbout(a, priya)).toEqual([[pork.id, "Priya doesn't eat pork"]]);
    expect(await factsAbout(a, priya, { to: "friend", friendId: priya })).toEqual([[pork.id, "Priya doesn't eat pork"]]);
    await save(a, [diagnosis, { id: pork.id, text: "Priya doesn't eat pork or beef" }]);
    expect(await factsAbout(a, priya)).toEqual([]);
    answerFor = (sent) => [{ ref: ref(sent, "Priya doesn't eat pork or beef"), lasting: true, fact: "Priya eats no pork or beef" }];
    await read(a);
    expect(await factsAbout(a, priya)).toEqual([[pork.id, "Priya eats no pork or beef"]]);
  });

  // From /code-review: Nudge's wording of the old words never outlives them. Break: "Priya has depression" sent as an
  // open fact after the line became "Priya likes cake", or a line that's no longer lasting kept as Nudge's fact.
  it("rewords Nudge's fact when its line changes, and drops it when the new words aren't lasting", async () => {
    const diagnosis = line("Priya was diagnosed with depression");
    await save(a, [diagnosis]);
    answerFor = (sent) => [{ ref: ref(sent, diagnosis.text), lasting: true, fact: "Priya has depression", share: "private" }];
    await read(a);
    await save(a, [{ id: diagnosis.id, text: "Priya likes lemon cake" }]);
    answerFor = (sent) => [{ ref: ref(sent, "Priya likes lemon cake"), lasting: true, fact: "Priya likes lemon cake" }];
    await read(a);
    expect(await factsAbout(a, priya)).toEqual([[diagnosis.id, "Priya likes lemon cake"]]);
    await save(a, [{ id: diagnosis.id, text: "Priya had cake with me today" }]);
    answerFor = (sent) => [{ ref: ref(sent, "Priya had cake with me today") }];
    await read(a);
    expect((await page(a)).lines.map((l) => l.known)).toEqual([null]);
  });

  // Spec: a them fact (a recoverable physical thing) reaches only that friend. Break: "How's the knee?" drafted to
  // Noah, or Priya's knee in a group plan.
  it("gives a them fact only to its friend", async () => {
    const knee = line("Priya tore her ACL, surgery Friday");
    await save(a, [knee]);
    answerFor = (sent) => [{ ref: ref(sent, knee.text), lasting: true, fact: "Priya tore her ACL", share: "them" }];
    await read(a);
    expect(await factsAbout(a, priya, { to: "friend", friendId: priya })).toEqual([[knee.id, "Priya tore her ACL"]]);
    expect(await factsAbout(a, priya, { to: "friend", friendId: randomUUID() })).toEqual([]);
    expect(await factsAbout(a, priya)).toEqual([]);
  });

  // From /code-review: a fact about two friends stays about both when one goes to Recently deleted. Break: "Priya and
  // Noah both have the flu" counted as Priya's alone, so a text to Priya could talk about Noah's health.
  it("keeps a them fact about two friends from either, after one is deleted", async () => {
    const flu = line("Priya and Noah both have the flu");
    await save(a, [flu]);
    answerFor = (sent) => [{ ref: ref(sent, flu.text), lasting: true, share: "them" }];
    await read(a);
    const noah = (await page(a)).lines[0]?.tags.find((t) => t.friendId !== priya)?.friendId ?? "missing";
    expect((await call(a, "DELETE", `/v1/friends/${noah}`)).statusCode).toBe(204);
    expect(await factsAbout(a, priya, { to: "friend", friendId: priya })).toEqual([]);
  });

  // From /code-review: Nudge's fact goes with the old words, so words Nudge never judged (a crisis line, or one read
  // while reading is off) never show as its fact. Break: "Priya doesn't eat pork or beef" listed as Nudge's before a read.
  it("takes Nudge's fact off an edited line until its new words are read", async () => {
    const pork = line("Priya doesn't eat pork");
    await save(a, [pork]);
    answerFor = (sent) => [{ ref: ref(sent, pork.text), lasting: true }];
    await read(a);
    await save(a, [{ id: pork.id, text: "Priya doesn't eat pork or beef" }]);
    expect(await factsAbout(a, priya, { to: "you" })).toEqual([]);
    answerFor = (sent) => [{ ref: ref(sent, "Priya doesn't eat pork or beef"), lasting: true }];
    await read(a);
    expect(await factsAbout(a, priya, { to: "you" })).toEqual([[pork.id, "Priya doesn't eat pork or beef"]]);
  });

  // Brief (Tim, 2026-12-21): a fact you add by hand is private until the reading call says its line isn't. Break: a
  // hand-added fact on an unread line passed on, or a hint you added (read as private) passed on.
  it("keeps a fact you add by hand private until a read says it isn't", async () => {
    const cello = line("Priya plays the cello");
    await save(a, [cello]);
    await call(a, "PATCH", `/v1/notes/lines/${cello.id}`, { known: "you" });
    expect(await factsAbout(a, priya)).toEqual([]);
    const church = line("Priya was at church Sunday");
    await save(a, [cello, church]);
    answerFor = (sent) => [
      { ref: ref(sent, cello.text), lasting: true },
      { ref: ref(sent, church.text), share: "private" },
    ];
    await read(a);
    await call(a, "PATCH", `/v1/notes/lines/${church.id}`, { known: "you" });
    expect(await factsAbout(a, priya)).toEqual([[cello.id, cello.text]]);
    expect((await factsAbout(a, priya, { to: "you" })).map(([id]) => id)).toEqual([cello.id, church.id]);
  });

  // Spec decision 22: a newer first-hand plain fact replaces an older one of the same friend; the old one shows struck
  // through, and Not replaced or deleting the newer line brings it back. Break: a replaced fact still current, Noah's
  // line replacing Priya's fact, a line that isn't lasting replacing one, or no way back.
  it("replaces an older fact of the same friend, until you undo it", async () => {
    const veg = line("Priya's vegetarian, has been for years");
    await save(a, [veg]);
    answerFor = (sent) => [{ ref: ref(sent, veg.text), lasting: true, fact: "Priya is vegetarian" }];
    await read(a);
    const vegRef = (sent: Sent) => sent.known.find((k) => k.text === "Priya is vegetarian")?.ref ?? "missing";
    const noah = line("Noah quit being vegetarian");
    const maybe = line("Priya might go back to meat");
    const burgers = line("Priya quit vegetarianism last month, back on burgers");
    await save(a, [veg, noah, maybe, burgers]);
    answerFor = (sent) => [
      { ref: ref(sent, noah.text), lasting: true, fact: "Noah isn't vegetarian", replaces: [vegRef(sent)] },
      { ref: ref(sent, maybe.text), replaces: [vegRef(sent)] },
      { ref: ref(sent, burgers.text), lasting: true, fact: "Priya eats meat again", replaces: [vegRef(sent)] },
    ];
    await read(a);
    expect(requests[1]?.known).toEqual([{ ref: expect.any(String) as string, about: [friendRef(requests[1] as Sent, "Priya")], text: "Priya is vegetarian" }]);
    const knows = async () => (await call(a, "GET", `/v1/friends/${priya}/notes`)).json<{ knows: { facts: { lineId: string }[]; replaced: unknown[] } }>().knows;
    expect((await knows()).facts.map((f) => f.lineId)).toEqual([burgers.id]);
    expect((await knows()).replaced).toEqual([{ lineId: veg.id, text: "Priya is vegetarian", until: DAY, byLineId: burgers.id }]);
    expect((await call(a, "PATCH", `/v1/notes/lines/${veg.id}`, { replaced: false })).statusCode).toBe(200);
    expect((await knows()).facts.map((f) => f.lineId)).toEqual([veg.id, burgers.id]);
    expect((await knows()).replaced).toEqual([]);
  });

  // From the Claude review: a newer line about one friend replaces only a fact about them alone. Break: "Priya and
  // Noah are vegetarian" struck for Priya too when only Noah quit, so it drops off her page and out of what the AI gets.
  it("keeps a fact about two friends when the newer line is about one of them", async () => {
    const both = line("Priya and Noah are vegetarian");
    const noahQuit = line("Noah quit vegetarianism, back on burgers");
    await save(a, [both]);
    answerFor = (sent) => [{ ref: ref(sent, both.text), lasting: true }];
    await read(a);
    await save(a, [both, noahQuit]);
    answerFor = (sent) => [{ ref: ref(sent, noahQuit.text), lasting: true, replaces: sent.known.map((k) => k.ref) }];
    await read(a);
    expect((await factsAbout(a, priya, { to: "you" })).map(([id]) => id)).toEqual([both.id]);
  });

  // Spec: "deleting the newer line brings the old fact back". Break: the old fact lost with the newer line.
  it("brings a replaced fact back when the newer line goes", async () => {
    const veg = line("Priya's vegetarian, has been for years");
    const burgers = line("Priya quit vegetarianism, back on burgers");
    await save(a, [veg]);
    answerFor = (sent) => [{ ref: ref(sent, veg.text), lasting: true, fact: "Priya is vegetarian" }];
    await read(a);
    await save(a, [veg, burgers]);
    answerFor = (sent) => [{ ref: ref(sent, burgers.text), lasting: true, replaces: sent.known.map((k) => k.ref) }];
    await read(a);
    expect((await factsAbout(a, priya, { to: "you" })).map(([id]) => id)).toEqual([burgers.id]);
    await save(a, [veg]);
    expect((await factsAbout(a, priya, { to: "you" })).map(([id]) => id)).toEqual([veg.id]);
  });

  // From /code-review: a line's replacements are read afresh with its words, either way round: new words in the newer
  // line bring the old fact back, and new words in a struck line make it current, free to replace from them. Break: the
  // old fact still struck after the newer line stopped contradicting it, an edited struck line struck for good, or two
  // facts striking each other so neither is current.
  it("takes a replacement back when either line changes", async () => {
    const veg = line("Priya's vegetarian, has been for years");
    const fish = line("Priya quit vegetarianism, she eats fish now");
    await save(a, [veg]);
    answerFor = (sent) => [{ ref: ref(sent, veg.text), lasting: true }];
    await read(a);
    await save(a, [veg, fish]);
    answerFor = (sent) => [{ ref: ref(sent, fish.text), lasting: true, replaces: sent.known.map((k) => k.ref) }];
    await read(a);
    const vegAgain = "Priya's vegetarian again, has been for years";
    await save(a, [{ id: veg.id, text: vegAgain }, fish]);
    answerFor = (sent) => [{ ref: ref(sent, vegAgain), lasting: true, replaces: sent.known.map((k) => k.ref) }];
    await read(a);
    expect((await factsAbout(a, priya, { to: "you" })).map(([id]) => id)).toEqual([veg.id]);
    const tried = "Priya tried quitting vegetarianism, lasted a day";
    await save(a, [{ id: veg.id, text: vegAgain }, { id: fish.id, text: tried }]);
    answerFor = (sent) => [{ ref: ref(sent, tried), lasting: true }];
    await read(a);
    expect((await factsAbout(a, priya, { to: "you" })).map(([id]) => id)).toEqual([veg.id, fish.id]);
  });

  // From /code-review on #751: the old fact comes back as soon as the newer line's words change, even when the new
  // words are never read. Break: "Priya is vegetarian" left struck by a line that now says "Had lunch with Priya".
  it("brings a replaced fact back when the newer line changes and its read is refused", async () => {
    const veg = line("Priya's vegetarian, has been for years");
    const burgers = line("Priya quit vegetarianism, back on burgers");
    await save(a, [veg]);
    answerFor = (sent) => [{ ref: ref(sent, veg.text), lasting: true }];
    await read(a);
    await save(a, [veg, burgers]);
    answerFor = (sent) => [{ ref: ref(sent, burgers.text), lasting: true, replaces: sent.known.map((k) => k.ref) }];
    await read(a);
    await save(a, [veg, { id: burgers.id, text: "Had lunch with Priya" }]);
    stopReason = "refusal";
    await read(a);
    expect((await factsAbout(a, priya, { to: "you" })).map(([id]) => id)).toEqual([veg.id]);
  });

  // From /code-review: a refused answer isn't paid for again on every save. Break: the same lines sent until the cap.
  it("reads a refused line once", async () => {
    await save(a, [line("Something the model turns down")]);
    stopReason = "refusal";
    await read(a);
    await read(a);
    expect(requests).toHaveLength(1);
  });

  // From /code-review: a fact holding a contact-detail marker isn't kept as "[phone 1]"; Nudge adds no friend to a line
  // already tagged (spec: "who it's about, for lines code didn't tag"). Break: "[phone 1]" in What Nudge knows, or Noah
  // added to a Priya line.
  it("keeps facts and tags clean", async () => {
    const number = line("Noah's new number is 415 555 0142");
    const lunch = line("Lunch with Priya");
    await save(a, [number, lunch]);
    answerFor = (sent) => [
      { ref: ref(sent, "Noah's new number is [phone 1]"), lasting: true, fact: "Noah's number is [phone 1]" },
      { ref: ref(sent, lunch.text), who: [friendRef(sent, "Priya"), friendRef(sent, "Noah")] },
    ];
    await read(a);
    const known = await pool.query("select known, known_text from note_lines where id = $1", [number.id]);
    expect(known.rows).toEqual([{ known: "nudge", known_text: null }]);
    expect((await page(a)).lines[1]?.tags).toEqual([{ friendId: priya, state: "auto" }]);
  });

  // Spec: "Who?" lists the likely friends; at most one "Who?" a word on a line (two "she"s become one), and one with no
  // likely friend only where there's no other (Tim, 2026-12-26). Break: a friend off the list offered, two menus for
  // "she", or "her sister" asked beside "She".
  it("asks Who? once a word, with only friends on the list", async () => {
    const lena = await friend(a, "Lena");
    const moving = line("She said her sister is moving");
    const stranger = line("He was rude at the cafe");
    const visit = line("Her mum said she can visit");
    await save(a, [moving, stranger, visit]);
    answerFor = (sent) => [
      {
        ref: ref(sent, moving.text),
        who: ["unsure"],
        unsure: [
          { said: "She", likely: [friendRef(sent, "Priya"), "f9"], person: "p1" },
          { said: "she", likely: [friendRef(sent, "Lena")], person: "p2" },
          { said: "her sister", likely: [], person: "p3" },
        ],
      },
      { ref: ref(sent, stranger.text), who: ["unsure"], unsure: [{ said: "He", likely: ["f9"], person: "p4" }] },
      {
        ref: ref(sent, visit.text),
        who: ["unsure"],
        unsure: [
          { said: "Her", likely: [friendRef(sent, "Lena")], person: "p5" },
          { said: "she", likely: [friendRef(sent, "Priya"), friendRef(sent, "Lena")], person: "p5" },
        ],
      },
    ];
    await read(a);
    // From /code-review: two words sharing a likely friend are one "Who?", with every friend it could be.
    expect((await page(a)).lines.map((l) => l.unsure)).toEqual([
      [{ said: "She", friendIds: [priya, lena] }],
      [{ said: "He", friendIds: [] }],
      [{ said: "Her", friendIds: [lena, priya] }],
    ]);
  });

  // The words the fake AI can't place on every line that says them, with no likely friend, as one person.
  const nobodyLikely = (...said: string[]) => (sent: Sent) =>
    sent.lines.map((l) => ({
      ref: l.ref,
      who: ["unsure"],
      unsure: said.filter((word) => l.text.toLowerCase().includes(word.toLowerCase())).map((word) => ({ said: word, likely: [], person: word })),
    }));

  // Tim, 2026-12-26: a word with no likely friend asks "Who?" too, once a line, about the first such word in the line's
  // order, also on a line that names a friend; a word whose only guess is already on the line stays quiet. Break: "she"
  // asked because the AI listed it first, two "Who?"s, none beside Priya, one for a word the line doesn't say, or "she"
  // asked when it can only be Priya.
  it("asks Who? with no likely friend, once a line, about its first word", async () => {
    const store = line("Priya got the job. He then went to the store and she drove");
    const only = line("Priya said she'd bring the tent");
    const quiet = line("Long day at work");
    await save(a, [store, only, quiet]);
    answerFor = (sent) => [
      ...nobodyLikely("she", "He")({ ...sent, lines: sent.lines.filter((l) => l.text === store.text) }),
      { ref: ref(sent, only.text), who: ["unsure"], unsure: [{ said: "she", likely: [friendRef(sent, "Priya")], person: "p1" }] },
      { ref: ref(sent, quiet.text), who: ["unsure"], unsure: [{ said: "my boss", likely: [], person: "p2" }] },
    ];
    await read(a);
    const tags = [{ friendId: priya, state: "auto" }];
    expect((await page(a)).lines.map((l) => [l.tags, l.unsure])).toEqual([
      [tags, [{ said: "He", friendIds: [] }]],
      [tags, []],
      [[], []],
    ]);
  });

  // Tim, 2026-12-26: the friend picked is tagged on every line about that person, and Not a friend is remembered on each
  // of them, also after the words change. Break: the twin line left waiting, "he" asked again on a line that's answered,
  // or Not a friend taking Priya's tag.
  it("answers a Who? with no likely friend for good, on every line about the same person", async () => {
    const noah = await friend(a, "Noah B");
    const [job, monday] = [line("He got the job"), line("He starts on Monday")];
    const [rude, cafe] = [line("Priya says she was rude"), line("She was at the cafe")];
    await save(a, [job, monday, rude, cafe]);
    answerFor = (sent) => sent.lines.map((l) => {
      const said = l.text.startsWith("He") ? "He" : l.text.includes("she") ? "she" : "She";
      return { ref: l.ref, who: ["unsure"], unsure: [{ said, likely: [], person: said.toLowerCase() }] };
    });
    await read(a);
    expect((await page(a)).lines.map((l) => l.unsure.map((u) => u.said))).toEqual([["He"], ["He"], ["she"], ["She"]]);
    expect((await call(a, "PATCH", `/v1/notes/lines/${job.id}`, { who: { said: "He", answer: noah } })).statusCode).toBe(200);
    expect((await call(a, "PATCH", `/v1/notes/lines/${rude.id}`, { who: { said: "she", answer: "not_a_friend" } })).statusCode).toBe(200);
    const you = [{ friendId: noah, state: "you" }];
    const answered = [
      [you, []],
      [you, []],
      [[{ friendId: priya, state: "auto" }], []],
      [[], []],
    ];
    expect((await page(a)).lines.map((l) => [l.tags, l.unsure])).toEqual(answered);
    await save(
      a,
      (await page(a)).lines.map((l) => ({ id: l.id, text: `${l.text} again` })),
    );
    await read(a);
    expect(requests[1]?.lines).toHaveLength(4);
    expect((await page(a)).lines.map((l) => [l.tags, l.unsure])).toEqual(answered);
  });

  // Tim, 2026-12-26: "split into lines" is for a line where it's unclear who is meant, so two friends it could be, both on
  // the line, are asked about. Break: "She" dropped because Priya is on the line; asked for one guess that's on the line,
  // for two people the AI told apart, or for a friend you took off the line; or two of them on one line.
  it("asks Who? with no guess when two friends on the line are both likely", async () => {
    const jess = await friend(a, "Jess");
    const both = line("Priya and Jess came over. She starts a new job on Monday");
    const words = line("Priya and Jess swam. She said her car broke down");
    const one = line("Priya and Jess called. She was tired");
    const apart = line("Priya and Jess ran. She won and she fell");
    const removed = line("Priya and Jess left. She forgot her coat");
    await save(a, [both, words, one, apart, removed]);
    await call(a, "PATCH", `/v1/notes/lines/${both.id}`, { tags: { add: [priya] } });
    await call(a, "PATCH", `/v1/notes/lines/${removed.id}`, { tags: { remove: [jess] } });
    answerFor = (sent) => {
      const [p, j] = [friendRef(sent, "Priya"), friendRef(sent, "Jess")];
      const about = (text: string, unsure: { said: string; likely: string[]; person: string }[]) => ({ ref: ref(sent, text), who: ["unsure"], unsure });
      return [
        about(both.text, [{ said: "She", likely: [p, j], person: "p1" }]),
        about(words.text, [
          { said: "She", likely: [p], person: "p2" },
          { said: "her", likely: [p, j], person: "p3" },
        ]),
        about(one.text, [{ said: "She", likely: [p, p], person: "p4" }]),
        about(apart.text, [
          { said: "She", likely: [p], person: "p5" },
          { said: "she", likely: [j], person: "p6" },
        ]),
        about(removed.text, [{ said: "She", likely: [p, j], person: "p7" }]),
      ];
    };
    await read(a);
    const lines = (await page(a)).lines;
    expect(lines.map((l) => l.unsure)).toEqual([[{ said: "She", friendIds: [] }], [{ said: "her", friendIds: [] }], [], [], []]);
    expect(lines[0]?.tags).toHaveLength(2);
    expect(lines[0]?.tags).toEqual(
      expect.arrayContaining([
        { friendId: priya, state: "you" },
        { friendId: jess, state: "auto" },
      ]),
    );
  });

  // The same "Who?", answered with a friend who already has a tag there. Break: the pick refused, a second tag for Jess, a
  // tag lost to Not a friend, or "She" asked again when the same words, or new ones, are read later.
  it("takes a friend already on the line as the answer, for good", async () => {
    const jess = await friend(a, "Jess");
    const [picked, twin, nobody] = [
      line("Priya and Jess came over. She starts a new job"),
      line("Saw Priya and Jess. She looked happy"),
      line("Priya and Jess called. She was rude"),
    ];
    await save(a, [picked, twin, nobody]);
    answerFor = (sent) =>
      sent.lines.map((l) => ({
        ref: l.ref,
        who: ["unsure"],
        unsure: [{ said: "She", likely: [friendRef(sent, "Priya"), friendRef(sent, "Jess")], person: l.text.includes("called") ? "p2" : "p1" }],
      }));
    await read(a);
    const shown = async () => (await page(a)).lines.map((l) => [Object.fromEntries(l.tags.map((t) => [t.friendId, t.state])), l.tags.length, l.unsure]);
    const asked = [{ said: "She", friendIds: [] }];
    const auto = { [priya]: "auto", [jess]: "auto" };
    expect(await shown()).toEqual([
      [auto, 2, asked],
      [auto, 2, asked],
      [auto, 2, asked],
    ]);
    expect((await call(a, "PATCH", `/v1/notes/lines/${picked.id}`, { who: { said: "She", answer: jess } })).statusCode).toBe(200);
    expect((await call(a, "PATCH", `/v1/notes/lines/${nobody.id}`, { who: { said: "She", answer: "not_a_friend" } })).statusCode).toBe(200);
    const answered = [
      [{ [priya]: "auto", [jess]: "you" }, 2, []],
      [auto, 2, []],
      [auto, 2, []],
    ];
    expect(await shown()).toEqual(answered);
    await pool.query("update note_lines set read_at = null where user_id = $1", [a.id]);
    await read(a);
    expect(requests[1]?.lines).toHaveLength(3);
    expect(await shown()).toEqual(answered);
    await save(
      a,
      [picked, twin, nobody].map((l) => ({ id: l.id, text: `${l.text} again` })),
    );
    await read(a);
    expect(requests[2]?.lines).toHaveLength(3);
    expect(await shown()).toEqual(answered);
  });

  // From /code-review. Break: "Sam" asked about on a line you tagged to both Sams, or the answer about a "she" Nudge couldn't
  // place given to another line about the "she" it could.
  it("asks about two friends on the line only for the words that are unclear", async () => {
    const jess = await friend(a, "Jess");
    const sams = [await friend(a, "Sam"), await friend(a, "Sam")];
    const [name, two, clear] = [line("Dinner with both of them. Sam paid"), line("Priya and Jess ran. She won and she fell"), line("She called")];
    await save(a, [name, two, clear]);
    await call(a, "PATCH", `/v1/notes/lines/${name.id}`, { tags: { add: sams } });
    answerFor = (sent) => {
      const [p, j] = [friendRef(sent, "Priya"), friendRef(sent, "Jess")];
      const both = sent.friends.filter((f) => f.name === "Sam").map((f) => f.ref);
      return [
        { ref: ref(sent, name.text), who: ["unsure"], unsure: [{ said: "Sam", likely: both, person: "p1" }] },
        {
          ref: ref(sent, two.text),
          who: ["unsure"],
          unsure: [
            { said: "She", likely: [p], person: "p2" },
            { said: "she", likely: [p, j], person: "p3" },
          ],
        },
        { ref: ref(sent, clear.text), who: ["unsure"], unsure: [{ said: "She", likely: [p], person: "p2" }] },
      ];
    };
    await read(a);
    const asked = async () => (await page(a)).lines.map((l) => l.unsure);
    expect(await asked()).toEqual([[], [{ said: "She", friendIds: [] }], [{ said: "She", friendIds: [priya] }]]);
    expect((await call(a, "PATCH", `/v1/notes/lines/${two.id}`, { who: { said: "She", answer: jess } })).statusCode).toBe(200);
    expect(await asked()).toEqual([[], [], [{ said: "She", friendIds: [priya] }]]);
  });

  // From /code-review. Break: "She" asked again after every edit, because the line's words name the friend picked too.
  it("keeps the answer when the line also names the friend picked", async () => {
    const job = line("Priya got the job. She starts Monday");
    await save(a, [job]);
    answerFor = nobodyLikely("She");
    await read(a);
    await call(a, "PATCH", `/v1/notes/lines/${job.id}`, { who: { said: "She", answer: priya } });
    await save(a, [{ id: job.id, text: "Priya got the job! She starts Monday" }]);
    await read(a);
    expect(requests).toHaveLength(2);
    expect((await page(a)).lines.map((l) => [l.tags, l.unsure])).toEqual([[[{ friendId: priya, state: "you" }], []]]);
  });

  // From /code-review. Break: no "Who?" for words an iPhone typed with a curly ’, or for words cut at 40 characters.
  it("finds the words it can't place as the line has them", async () => {
    const [brother, guy] = [line("My neighbor’s brother got the job"), line("Met the guy from the climbing gym on Valencia Street")];
    await save(a, [brother, guy]);
    answerFor = nobodyLikely("My neighbor's brother", "the guy from the climbing gym on Valencia Street");
    const all = answerFor;
    answerFor = (sent) => all({ ...sent, lines: sent.lines.map((l) => ({ ...l, text: l.text.replaceAll("’", "'") })) });
    await read(a);
    expect((await page(a)).lines.map((l) => l.unsure.map((u) => u.said))).toEqual([
      ["My neighbor's brother"],
      ["the guy from the climbing gym on Valenci"],
    ]);
  });

  // Tim, 2026-12-26: Not a friend stops only the "Who?" with no guess. Break: a likely friend in the line's new words
  // never offered.
  it("still offers likely friends after Not a friend", async () => {
    const tent = line("She has the tent");
    await save(a, [tent]);
    answerFor = nobodyLikely("She");
    await read(a);
    await call(a, "PATCH", `/v1/notes/lines/${tent.id}`, { who: { said: "She", answer: "not_a_friend" } });
    await save(a, [{ id: tent.id, text: "She has the big tent" }]);
    answerFor = (sent) => sent.lines.map((l) => ({ ref: l.ref, who: ["unsure"], unsure: [{ said: "She", likely: [friendRef(sent, "Priya")], person: "p1" }] }));
    await read(a);
    expect((await page(a)).lines[0]?.unsure).toEqual([{ said: "She", friendIds: [priya] }]);
  });

  // Spec: crisis words and a line marked "Nudge won't use this" are never read, so they never ask. Break: the old "Who?"
  // left on a line that now has crisis words, or a marked line asking about its new words.
  it("never asks on a line with crisis words, or one Nudge won't use", async () => {
    const [bad, marked] = [line("He had a long day"), line("He was rude")];
    await save(a, [bad, marked]);
    answerFor = nobodyLikely("He");
    await read(a);
    expect((await page(a)).lines.map((l) => l.unsure.length)).toEqual([1, 1]);
    await call(a, "PATCH", `/v1/notes/lines/${marked.id}`, { known: "removed" });
    await save(a, [{ id: bad.id, text: "He had a long day, I want to end it all" }, { id: marked.id, text: "He was rude again" }]);
    await read(a);
    expect(requests).toHaveLength(1);
    expect((await page(a)).lines.map((l) => l.unsure)).toEqual([[], []]);
  });

  // The app makes a line's id, so a line's key is (id, account). Break: the second account's "Who?" lost to the
  // first's, or one account's answer changing the other's line.
  it("asks and answers each account's own line when two share an id", async () => {
    const b = await signedUp("America/Los_Angeles");
    await allow(b);
    const job = line("He got the job");
    answerFor = nobodyLikely("He");
    for (const who of [a, b]) {
      await save(who, [job]);
      await read(who);
    }
    const asked = [{ said: "He", friendIds: [] }];
    expect([(await page(a)).lines[0]?.unsure, (await page(b)).lines[0]?.unsure]).toEqual([asked, asked]);
    await call(a, "PATCH", `/v1/notes/lines/${job.id}`, { who: { said: "He", answer: "not_a_friend" } });
    expect([(await page(a)).lines[0]?.unsure, (await page(b)).lines[0]?.unsure]).toEqual([[], asked]);
  });

  // Spec: "answering "Who?" on one line answers those lines too", for lines the reading call said are the same person;
  // a key from another call is another person, and never looks like code's "<line id>:Sam". Break: one answer missing
  // the page's other line, or joining a line read in another call.
  it("answers the same person on the page's other lines, within one call", async () => {
    const lena = await friend(a, "Lena");
    const veg = line("She's vegetarian");
    const job = line("She got the job");
    await save(a, [veg, job]);
    const unsure = (sent: Sent) => [{ said: "She", likely: [friendRef(sent, "Priya"), friendRef(sent, "Lena")], person: "p1" }];
    answerFor = (sent) => sent.lines.map((l) => ({ ref: l.ref, who: ["unsure"], unsure: unsure(sent) }));
    await read(a);
    const later = line("She moved to Denver");
    await save(a, [veg, job, later]);
    await read(a);
    const keys = await pool.query<{ person: string }>("select distinct person from note_tags where user_id = $1 and state = 'unsure'", [a.id]);
    expect(keys.rows.every((r) => r.person.startsWith("r:"))).toBe(true);
    await call(a, "PATCH", `/v1/notes/lines/${veg.id}`, { who: { said: "She", answer: lena } });
    expect((await page(a)).lines.map((l) => [l.tags, l.unsure.length])).toEqual([
      [[{ friendId: lena, state: "you" }], 0],
      [[{ friendId: lena, state: "you" }], 0],
      [[], 1],
    ]);
  });

  // Spec: no reading call before Allow; lines saved before Allow are read once it's given; 100 a day of its own. Phone
  // numbers never leave. Break: lines sent without Allow, left unread after it, sent past the cap, or a number sent.
  it("waits for Allow and the day's cap, and masks contact details", async () => {
    const b = await signedUp("America/Los_Angeles");
    await save(b, [line("Noah's new number is 415 555 0142")]);
    await read(b);
    expect(requests).toHaveLength(0);
    await allow(b);
    await pool.query(
      `insert into ai_calls (user_id, purpose, model, input_tokens, output_tokens, cost_usd, result, created_at)
       select $1, 'read_lines', 'claude-haiku-5-5', 1, 1, 0, 'ok', $2 from generate_series(1, 100)`,
      [b.id, NOW],
    );
    await read(b);
    expect(requests).toHaveLength(0);
    await pool.query("delete from ai_calls where user_id = $1", [b.id]);
    await read(b);
    expect(requests.map((r) => r.lines.map((l) => l.text))).toEqual([["Noah's new number is [phone 1]"]]);
  });

  // Spec 010, decision 11: phone numbers and emails are stripped from everything sent, a friend's name too, with one set
  // of markers a call. Break: a number or email saved in a name sent as typed, or a marker in the name, which the AI
  // copies into the fact, so the fact is thrown away (from /code-review).
  it("leaves out a phone number or email saved in a friend's name, and keeps the fact that names them", async () => {
    await friend(a, "Lena 415 555 0142");
    await friend(a, "Omar omar@example.com");
    await friend(a, "415 555 0177");
    const veg = line("Lena on 415 555 0177 has been vegetarian for years");
    await save(a, [veg]);
    answerFor = (sent) => sent.lines.map((l) => ({ ref: l.ref, lasting: true, fact: `${sent.friends.find((f) => f.name.startsWith("Lena"))?.name ?? ""} is vegetarian` }));
    await read(a);
    expect(requests[0]?.friends.map((f) => f.name).sort()).toEqual(["Lena", "Noah", "Omar", "Priya", "[phone 2]"]);
    expect(requests[0]?.lines.map((l) => l.text)).toEqual(["Lena on [phone 2] has been vegetarian for years"]);
    expect((await pool.query("select known_text from note_lines where id = $1", [veg.id])).rows).toEqual([{ known_text: "Lena is vegetarian" }]);
  });

  // Spec 015: a first name two friends share is asked about ("Sam?"), for a tap. Two friends who are both "Lena" without
  // the number saved in one's name are asked about the same way. Break: the line given to the Lena the AI picked, or
  // only one of them offered.
  it("asks Lena? when two friends are both Lena without the number saved in a name", async () => {
    const lena = await friend(a, "Lena");
    const other = await friend(a, "Lena 415 555 0142");
    const veg = line("Lena is vegetarian");
    const moving = line("lena is moving");
    await save(a, [veg, moving]);
    answerFor = (sent) => [
      { ref: ref(sent, veg.text), who: [friendRef(sent, "Lena")] },
      {
        ref: ref(sent, moving.text),
        who: ["unsure"],
        unsure: [{ said: "lena", likely: sent.friends.filter((f) => f.name === "Lena").map((f) => f.ref), person: "p1" }],
      },
    ];
    await read(a);
    expect((await page(a)).lines.map((l) => [l.tags, l.unsure])).toEqual([
      [[], [{ said: "Lena", friendIds: [lena, other] }]],
      [[], [{ said: "lena", friendIds: [lena, other] }]],
    ]);
  });

  // Spec 010, "Fixed words": an Allow on older words counts as none. Break: lines sent on words that never said they
  // would be.
  it("reads nothing on an Allow from before today's words", async () => {
    const b = await signedUp("America/Los_Angeles");
    await allow(b, 1);
    await save(b, [line("Noah is moving")]);
    expect([await read(b), requests]).toEqual(["not_allowed", []]);
    await allow(b);
    expect([await read(b), requests.length]).toEqual(["read", 1]);
  });
});

describe("asking for the reading call", () => {
  // Plan: the reading call runs a few seconds after a save, and lines saved before Allow are read once it's given.
  // Infrastructure: what the job queue is asked for. Break: a save from the chat or Allow never asking, or a refused
  // save asking.
  it("asks after a saved page or note line, and after Allow", async () => {
    const b = await signedUp("America/Los_Angeles");
    const noah = await friend(b, "Noah");
    accounts.readAsked.length = 0;
    await save(b, [line("Priya got the job")]);
    const stale = await call(b, "PUT", `/v1/notes/${DAY}`, { version: null, lines: [line("From the other phone")] });
    await call(b, "POST", "/v1/notes/today/lines", { actionId: randomUUID(), friendIds: [noah], text: "Noah is moving" });
    await call(b, "POST", "/v1/agent/consent", { allow: false });
    await allow(b);
    expect([stale.statusCode, accounts.readAsked]).toEqual([409, [b.id, b.id, b.id]]);
  });
});
