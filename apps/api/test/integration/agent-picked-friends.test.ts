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

// Spec 010, "The AI calls", "Friends you picked with @": the server uses the ids the app sends and never works out who
// you mean from the words. Anthropic is faked, the database is real. Mon Aug 14 2034, 3 PM in New York: a month only
// this test's calls use.
const pool = new pg.Pool({ connectionString: process.env.DATABASE_URL, max: 2 });
let accounts: TestAccounts;
const { call, make, signedUp } = promiseHelpers(() => accounts);
const sent: MessageCreateParamsNonStreaming[] = [];
let answer: unknown;
const ai: Ai = {
  ask: (request) => {
    sent.push(request);
    const json = request.max_tokens === SCREEN_MAX_TOKENS ? { harmful: false, self_harm: false } : answer;
    return Promise.resolve({
      content: [{ type: "text", text: JSON.stringify(json), citations: null }],
      stop_reason: "end_turn",
      usage: { input_tokens: 900, output_tokens: 200 },
    } as Message);
  },
  report: () => undefined,
};

const clearMonth = () => pool.query("delete from ai_calls where created_at >= '2034-08-01' and created_at < '2034-09-01'");
beforeAll(async () => {
  await clearMonth();
  accounts = await testAccounts(pool, { ai });
  accounts.clock.now = new Date("2034-08-14T19:00:00Z");
});
afterAll(async () => {
  await clearMonth();
  await accounts.app.close();
  await pool.end();
});

// Someone who tapped Allow, with these friends in this order, a rhythm each so the first is always f1.
async function withFriends(...names: string[]): Promise<{ who: Signed; ids: string[] }> {
  const who = await signedUp("America/New_York");
  await allowAi(pool, who.id);
  const ids: string[] = [];
  for (const name of names) {
    const [firstName, lastName] = name.split(" ");
    const added = await call(who, "POST", "/v1/friends", { firstName, ...(lastName === undefined ? {} : { lastName }), rhythmDays: 14 });
    ids.push(added.json<{ id: string }>().id);
  }
  return { who, ids };
}
interface Shown {
  outcome: string;
  line: string;
  answer: { cards: { what: string; friendIds: string[]; unknownNames: string[] }[]; ideas: { friendIds: string[] }[]; whoFor?: string[] };
}
const send = (who: Signed, text: string, more: Record<string, unknown> = {}) =>
  call(who, "POST", "/v1/agent/messages", { actionId: randomUUID(), text, spoken: false, turns: [], ...more });
const told = async (who: Signed, text: string, more: Record<string, unknown> = {}) => (await send(who, text, more)).json<Shown>();

const person = (name: string, friend = "", between: string[] = []) => ({ name, friend, between });
const plan = (friends: unknown[], ref = "") => ({
  kind: "promise", ref, what: "Dinner", details: "", day: "2034-08-18", dayAsDate: "", dayFromNote: 0, time: "", timeWords: "", friends, countsAs: "meet_up", pings: [], needed: [],
});
const cards = (...list: unknown[]) => formAnswer({ kind: "cards", cards: list });
const ideas = (friends: string[]) =>
  formAnswer({ kind: "ideas", ideas: ["Get tacos", "Go for a walk", "Watch a game"].map((text) => ({ text, details: "", countsAs: "meet_up", friends })) });
// The names on the friends list the last chat call got, and the notes that went with it.
const lastChat = () => sent.filter((request) => request.max_tokens !== SCREEN_MAX_TOKENS).at(-1);
const listSent = (): string[] => {
  const system = lastChat()?.system;
  const list = Array.isArray(system) ? (system[1]?.text ?? "") : "";
  return [...list.matchAll(/"name":"([^"]+)"/g)].map((m) => m[1] ?? "");
};

// The message the last chat call got, as the AI reads it.
const lastMessage = (): { picked?: string[] } => {
  const content = lastChat()?.messages[0]?.content;
  const first = Array.isArray(content) ? content[0] : undefined;
  return JSON.parse(first?.type === "text" ? first.text : "{}") as { picked?: string[] };
};

// A line in Notes about each of these friends, in order: "line 0 about him" and on.
async function linesAbout(who: Signed, ids: string[]): Promise<void> {
  const note = await pool.query<{ id: string }>("insert into notes (user_id, day, title) values ($1, '2034-08-01', 'Notes') returning id", [who.id]);
  for (const [position, friendId] of ids.entries()) {
    const line = randomUUID();
    await pool.query("insert into note_lines (id, note_id, user_id, position, text, written_on) values ($1, $2, $3, $4, $5, '2034-08-01')", [line, note.rows[0]?.id, who.id, position, `line ${String(position)} about him`]);
    await pool.query("insert into note_tags (note_id, user_id, line_id, friend_id, state) values ($1, $2, $3, $4, 'you')", [note.rows[0]?.id, who.id, line, friendId]);
  }
}

describe("friends picked with @ in a message", () => {
  // Spec 010, decision 11: the notes sent are those of the friend you picked. Break: with two Sams, neither one's notes
  // sent (as when only the words say who), or the other's.
  it("sends the notes of the friend you picked", async () => {
    const { who, ids } = await withFriends("Sam", "Sam", "Noah");
    await linesAbout(who, ids.slice(0, 2));
    answer = cards(plan([person("Sam", "f1")]));
    for (const [text, friendIds, first] of [["dinner with Sam friday", [ids[1]], false], ["dinner with Sam and Noah friday", ids.slice(1), false], ["dinner with Sam and Sam friday", ids.slice(0, 2), true]] as const) {
      await send(who, text, { friendIds });
      const words = JSON.stringify(lastChat()?.messages);
      expect([text, words.includes("line 0 about him"), words.includes("line 1 about him")]).toEqual([text, first, true]);
    }
    // The id itself never goes.
    expect(JSON.stringify(sent)).not.toContain(ids[1]);
  });

  // Spec: "the message has `"picked": ["f3"]`, the labels of those friends on the list, never ids, and no `picked` when
  // you picked nobody". Break: the AI told the other Sam was picked, a label from before the list was cut, or an id.
  it("tells the AI which Sam you picked, by label, and nothing when you picked nobody", async () => {
    const { who, ids } = await withFriends("Noah", "Sam Kim", "Sam Lee", "Sam Diaz");
    answer = cards(plan([person("Sam", "f3")]), plan([person("Sam K.", "f2")]));
    const pickedNames = async (text: string, more: Record<string, unknown>) => {
      await send(who, text, more);
      const { picked } = lastMessage();
      return picked?.map((ref) => listSent().at(Number(ref.slice(1)) - 1));
    };
    const twoSams = "lunch with Sam friday and dinner with Sam K. saturday";
    expect(await pickedNames(twoSams, { friendIds: [ids[2]] })).toEqual(["Sam L."]);
    expect(lastMessage().picked).toEqual(["f3"]);
    // Sam Kim and Sam Lee off the list, so Sam Diaz isn't the fourth on it.
    expect(await pickedNames("lunch with Sam friday", { friendIds: [ids[3]] })).toEqual(["Sam D."]);
    expect(await pickedNames("lunch with Sam and Noah friday", { friendIds: [ids[2], ids[0]] })).toEqual(["Sam L.", "Noah"]);
    for (const nobody of [{}, { friendIds: [] }]) {
      await send(who, twoSams, nobody);
      expect(lastMessage()).not.toHaveProperty("picked");
    }
  });

  // "What Nudge looked at". Break: no line when nothing but your @ says who the reply is about.
  it("says it looked at the notes of the friend you picked", async () => {
    const { who, ids } = await withFriends("Sam", "Sam", "Noah");
    await linesAbout(who, ids);
    answer = formAnswer({ kind: "talk", talk: "Not much this week." });
    const { looked } = (await send(who, "what's he up to?", { friendIds: [ids[1]] })).json<{ looked: unknown[] }>();
    expect(looked).toEqual([{ text: "Looked at your notes about Sam", details: [], friendId: ids[1] }]);
  });

  // From /code-review. Break: the notes of a friend saved as plain "Sam", as the words have "Sam", or his "Sam L. and Sam"
  // read as the one you picked.
  it("sends another friend's notes only when you name them beside the one you picked", async () => {
    const { who, ids } = await withFriends("Sam", "Sam Lee");
    await linesAbout(who, ids);
    const lee = ids[1];
    answer = cards(plan([person("Sam", "f1")]));
    for (const [text, both] of [["dinner with Sam friday", false], ["dinner with Sam Lee friday", false], ["dinner with Sam and Sam L. friday", true]] as const) {
      await send(who, text, { friendIds: [lee] });
      const words = JSON.stringify(lastChat()?.messages);
      expect([text, words.includes("line 0 about him"), listSent().length]).toEqual([text, both, both ? 2 : 1]);
    }
  });

  // Break: a friend of someone else's, one you deleted or an id nobody has going to the AI or onto a card; 21 of them read.
  it("refuses a friend who isn't yours, before anything goes to Nudge", async () => {
    const [mine, theirs] = [await withFriends("Sam", "Noah"), await withFriends("Sam")];
    await call(mine.who, "DELETE", `/v1/friends/${mine.ids[1] ?? ""}`);
    const calls = sent.length;
    for (const friendIds of [[theirs.ids[0]], [mine.ids[0], theirs.ids[0]], [mine.ids[1]], [randomUUID()], Array.from({ length: 21 }, () => mine.ids[0])]) {
      const refused = await send(mine.who, "dinner with Sam friday", { friendIds });
      expect([refused.statusCode, refused.json()]).toEqual([400, { error: "bad_request" }]);
    }
    expect(sent.length).toBe(calls);
  });

  // An older app sends no field. Break: it stops asking which Sam, or a friend missing from the list.
  it("works as before with no picks", async () => {
    const { who, ids } = await withFriends("Sam Kim", "Sam Lee");
    answer = cards(plan([person("Sam", "f1")]));
    for (const more of [{}, { friendIds: [] }]) {
      const { line, answer: shown } = await told(who, "dinner with Sam friday", more);
      expect([line.startsWith("Which Sam do you mean"), shown.cards[0]?.friendIds, listSent().length]).toEqual([true, [], 2]);
    }
    expect((await told(who, "dinner with Sam friday", { friendIds: [ids[1]] })).answer.cards[0]?.friendIds).toEqual([ids[1]]);
  });

  // From /code-review. Break: a promise with both Sams told to Nudge as with one, as the other isn't on the list.
  it("names the friend left off the list on a saved promise", async () => {
    const { who, ids } = await withFriends("Sam", "Sam");
    await make(who, { friendIds: ids, day: "2034-08-19", text: "Dinner" });
    answer = cards(plan([person("Sam", "f1")]));
    await send(who, "lunch with Sam friday", { friendIds: [ids[1]] });
    expect(JSON.stringify(lastChat()?.messages).replaceAll("\\", "")).toMatch(/"friends":\["(?:Sam","f1|f1","Sam)"\]/);
  });

  // Break: a resend asking Nudge again, or answering for someone else after a friend you picked is deleted.
  it("answers a resend the same with no second call", async () => {
    const { who, ids } = await withFriends("Sam", "Sam");
    answer = cards(plan([person("Sam", "f1")]));
    const body = { actionId: randomUUID(), friendIds: [ids[1]] };
    const first = await told(who, "dinner with Sam friday", body);
    const calls = sent.length;
    expect(await told(who, "dinner with Sam friday", body)).toEqual(first);
    expect([sent.length, first.answer.cards[0]?.friendIds]).toEqual([calls, [ids[1]]]);
  });

  // Break: the other Sam on the card because Nudge gave him or nobody, "Which Sam do you mean?" about someone you picked,
  // or the other Sam's notes sent.
  it("uses the friend you picked, whatever Nudge gives", async () => {
    for (const place of [0, 2]) {
      const { who, ids } = await withFriends("Sam", "Noah", "Sam");
      const id = ids[place];
      for (const given of [person("Sam", "f1"), person("Sam", "f2"), person("Sam"), person("Sam", "", ["f1", "f2"])]) {
        answer = cards(plan([given]));
        const { line, answer: shown } = await told(who, "dinner with Sam friday", { friendIds: [id] });
        expect([line, shown.cards[0]]).toEqual(["Here's a plan for Sam.", expect.objectContaining({ friendIds: [id], unknownNames: [] })]);
        expect([...listSent()].sort()).toEqual(["Noah", "Sam"]);
      }
    }
  });

  // Break: the Sam you named yourself, or the one already on the card, swapped for the one you picked, or put on a card
  // that isn't about them.
  it("leaves the friends you didn't pick where they are", async () => {
    const { who, ids } = await withFriends("Sam", "Noah", "Sam", "Sammy");
    const [first, noah, second, sammy] = ids;
    // The first Sam is on the open card, so he's on the list too, as f1.
    const open = [{ ref: "card-1", kind: "promise", what: "Dinner", day: "2034-08-18", countsAs: "meet_up", friendIds: [first], pings: [] }];
    answer = cards(plan([person("Sam", "f1"), person("Sam", "f1")], "1"));
    const added = (await told(who, "add Sam", { friendIds: [second], cards: open })).answer.cards[0];
    expect([added?.friendIds.toSorted(), added?.unknownNames]).toEqual([[first, second].toSorted(), []]);
    // One place for the two of them: Nudge asks.
    answer = cards(plan([person("Sam", "f1")], "1"));
    expect((await told(who, "add Sam", { friendIds: [second], cards: open })).line).toBe("Which Sam do you mean?");
    // Without that card: f1 Noah, f2 the other Sam, f3 Sammy.
    answer = cards(plan([person("Noah", "f1")]));
    expect((await told(who, "call Noah about Sam's birthday", { friendIds: [second] })).answer.cards[0]?.friendIds).toEqual([noah]);
    answer = cards(plan([person("Sammy", "f3"), person("Sam", "f1")]));
    expect((await told(who, "dinner with Sammy and Sam", { friendIds: [second] })).answer.cards[0]?.friendIds).toEqual([sammy, second]);
  });

  // From /code-review. Break: Nudge's label for the other Sam, on the list for another open card or named earlier, kept for
  // a plain "Sam", or his name left in the title; or "Sam a photo" read as Sam Adams.
  it("uses the friend you picked beside another on the list", async () => {
    const { who, ids } = await withFriends("Sam Kim", "Sam Adams", "Noah Park");
    const [kim, adams, noah] = ids;
    const open = [{ ref: "card-1", kind: "promise", what: "Lunch", day: "2034-08-19", countsAs: "meet_up", friendIds: [kim], pings: [] }];
    const earlier = [{ from: "you", text: "lunch with Sam Kim saturday" }];
    for (const [what, more] of [["Dinner with Sam K.", { cards: open }], ["Dinner with Sam", { turns: earlier }]] as const) {
      answer = cards({ ...plan([person("Sam", "f1")]), what });
      const { answer: shown } = await told(who, "dinner with Sam friday", { friendIds: [adams], ...more });
      expect([listSent().length, shown.cards[0]?.friendIds, shown.cards[0]?.what]).toEqual([3, [adams], "Dinner with Sam A."]);
    }
    await told(who, "text Sam a photo friday", { friendIds: [kim] });
    expect([...listSent()].sort()).toEqual(["Noah", "Sam K."]);
    // A picked friend's last name, which the list doesn't have. Break: "Who is Noah Park?".
    answer = cards(plan([person("Noah Park")]));
    expect((await told(who, "dinner with Noah Park friday", { friendIds: [noah] })).answer.cards[0]?.friendIds).toEqual([noah]);
  });

  // The other Sam by his own name, which you didn't write: alone, or beside the one you picked. Break: him on the card, or
  // on the ideas because you named him earlier.
  it("leaves out another friend Nudge names when you didn't", async () => {
    const { who, ids } = await withFriends("Sam Kim", "Sam Adams");
    const open = [{ ref: "card-1", kind: "promise", what: "Lunch", day: "2034-08-19", countsAs: "meet_up", friendIds: [ids[0]], pings: [] }];
    for (const people of [[person("Sam K.", "f1")], [person("Sam", "f2"), person("Sam K.", "f1")]]) {
      answer = cards(plan(people));
      expect((await told(who, "dinner with Sam friday", { friendIds: [ids[1]], cards: open })).answer.cards[0]?.friendIds).toEqual([ids[1]]);
    }
    answer = ideas(["f1", "f2"]);
    const turns = [{ from: "you", text: "lunch with Sam Kim saturday" }];
    expect((await told(who, "ideas for Sam", { friendIds: [ids[1]], turns })).answer.ideas[0]?.friendIds).toEqual([ids[1]]);
  });

  // Break: "add Sam" with only Noah picked read as the Sam already on the card.
  it("still asks which Sam when you picked someone else", async () => {
    const { who, ids } = await withFriends("Sam Kim", "Sam Lee", "Noah");
    const open = [{ ref: "card-1", kind: "promise", what: "Dinner", day: "2034-08-18", countsAs: "meet_up", friendIds: [ids[0]], pings: [] }];
    for (const people of [[person("Sam K.", "f1"), person("Noah", "f3")], [person("Noah", "f3")]]) {
      answer = cards(plan([...people, person("Sam", "", ["f1", "f2"])], "1"));
      const { line, answer: shown } = await told(who, "add Noah and Sam", { friendIds: [ids[2]], cards: open });
      expect([line, shown.cards[0]?.friendIds.at(-1)]).toEqual(["Which Sam do you mean, Sam K. or Sam L.?", ids[2]]);
    }
    // From /code-review. Break: asked too when you picked Sam L. and the card already has Sam K. by his whole name.
    answer = cards(plan([person("Sam K.", "f1"), person("Sam", "f1")], "1"));
    const added = (await told(who, "add Sam", { friendIds: [ids[1]], cards: open })).answer.cards[0];
    expect([added?.friendIds.toSorted(), added?.unknownNames]).toEqual([ids.slice(0, 2).toSorted(), []]);
  });

  // Break: a friend you wrote with a last name of their own left off the list, or made the one you picked.
  it("keeps the friend you named by last name beside the one you picked", async () => {
    const { who, ids } = await withFriends("Sam Kim", "Sam Lee", "Sam Diaz");
    for (const people of [[person("Sam", "f1"), person("Sam Lee", "f2")], [person("Sam", "f2"), person("Sam", "f1")]]) {
      answer = cards(plan(people));
      const card = (await told(who, "dinner with Sam K. and Sam Lee friday", { friendIds: [ids[0]] })).answer.cards[0];
      expect([card?.friendIds.toSorted(), listSent()]).toEqual([ids.slice(0, 2).toSorted(), ["Sam K.", "Sam L."]]);
    }
    // Saved as plain "Sam", beside the one you picked.
    const plain = await withFriends("Sam", "Sam Lee");
    answer = cards(plan([person("Sam", "f1"), person("Sam L.")]));
    expect((await told(plain.who, "dinner with Sam and Sam L. friday", { friendIds: [plain.ids[1]] })).answer.cards[0]?.friendIds).toEqual(plain.ids);
    // From /code-review: each on a card of their own. Break: both cards for the one you picked.
    answer = cards(plan([person("Sam L.", "f2")]), plan([person("Sam", "f1")]));
    const each = await told(plain.who, "dinner with Sam L. friday and lunch with Sam saturday", { friendIds: [plain.ids[1]] });
    expect(each.answer.cards.map((c) => c.friendIds)).toEqual([[plain.ids[1]], [plain.ids[0]]]);
    // Told that you picked Sam L., Nudge can give them for the plain "Sam" too (from /code-review). Break: Sam L. on both
    // cards, or once for the two of them on one.
    answer = cards(plan([person("Sam L.", "f2")]), plan([person("Sam", "f2")]));
    const both = await told(plain.who, "dinner with Sam L. friday and lunch with Sam saturday", { friendIds: [plain.ids[1]] });
    expect(both.answer.cards.map((c) => c.friendIds)).toEqual([[plain.ids[1]], [plain.ids[0]]]);
    answer = cards(plan([person("Sam L.", "f2"), person("Sam", "f2")]));
    const one = await told(plain.who, "dinner with Sam L. and Sam friday", { friendIds: [plain.ids[1]] });
    expect(one.answer.cards[0]?.friendIds.toSorted()).toEqual(plain.ids.toSorted());
  });

  // Two friends with one full name. Break: the one you didn't pick, on the list because you wrote the last name.
  it("uses the friend you picked when another has the same full name", async () => {
    const { who, ids } = await withFriends("Sam Lee", "Sam Lee");
    for (const id of ids) {
      answer = cards(plan([person("Sam Lee", id === ids[0] ? "f2" : "f1")]));
      expect((await told(who, "dinner with Sam Lee friday", { friendIds: [id] })).answer.cards[0]?.friendIds).toEqual([id]);
    }
  });

  // Two picks whose names tell them apart. Break: "Which Sam do you mean?" about a card that says, or one of them twice.
  it("puts two picks with a name of their own where their name is", async () => {
    const { who, ids } = await withFriends("Sam", "Sam Lee");
    answer = cards(plan([person("Sam")]), plan([person("Sam L.")]));
    const both = await told(who, "dinner with Sam friday and lunch with Sam L. saturday", { friendIds: ids });
    expect(both.answer.cards.map((c) => c.friendIds)).toEqual([[ids[0]], [ids[1]]]);
    const full = await withFriends("Sam Kim", "Sam Lee");
    answer = cards(plan([person("Sam"), person("Sam K.", "f1")]));
    expect((await told(full.who, "dinner with Sam and Sam K. friday", { friendIds: full.ids })).answer.cards[0]?.friendIds).toEqual(full.ids.toReversed());
    // One label for both: each takes one. One plain "Sam" on each of two cards: nothing says whose is whose.
    answer = cards(plan([person("Sam", "f1"), person("Sam", "f1")]));
    expect((await told(full.who, "dinner with Sam and Sam friday", { friendIds: full.ids })).answer.cards[0]?.friendIds.toSorted()).toEqual(full.ids.toSorted());
    answer = cards(plan([person("Sam", "f1")]), plan([person("Sam", "f1")]));
    const { line, answer: apart } = await told(full.who, "dinner with Sam friday and lunch with Sam saturday", { friendIds: full.ids });
    expect([line, apart.cards.map((c) => c.friendIds)]).toEqual(["Which Sam do you mean, Sam K. or Sam L.?", [[], []]]);
  });

  // Two friends saved under one name, both picked. Break: one of them twice, or a guess at which card is whose.
  it("takes two picks of one name onto one card, and asks when there's room for one", async () => {
    const { who, ids } = await withFriends("Sam", "Sam");
    for (const given of [[person("Sam", "f1"), person("Sam", "f1")], [person("Sam"), person("Sam", "", ["f1", "f2"])]]) {
      answer = cards(plan(given));
      const both = (await told(who, "dinner with Sam and Sam friday", { friendIds: ids })).answer.cards[0];
      expect([both?.friendIds.toSorted(), both?.unknownNames]).toEqual([ids.toSorted(), []]);
    }
    answer = cards(plan([person("Sam", "f1")]));
    expect((await told(who, "dinner with Sam friday", { friendIds: ids })).line).toBe("Which Sam do you mean?");
  });

  // Break: "Who's it for?" asked about someone you picked, ideas for the other Sam, or for only one of the two you picked.
  it("gives ideas for the friends you picked", async () => {
    const { who, ids } = await withFriends("Sam", "Noah", "Sam");
    const [, noah, second] = ids;
    answer = ideas([]);
    const one = await told(who, "ideas for Sam", { friendIds: [second] });
    expect([one.line, one.answer.ideas.map((i) => i.friendIds)]).toEqual(["3 ideas for Sam", [[second], [second], [second]]]);
    // Sent twice, and with the other Sam on the list for an open card.
    answer = ideas(["f1", "f2", "f3"]);
    const open = [{ ref: "card-1", kind: "promise", what: "Dinner", day: "2034-08-18", countsAs: "meet_up", friendIds: [ids[0]], pings: [] }];
    const twice = await told(who, "ideas for Sam", { friendIds: [second, second], cards: open });
    expect([listSent().length, twice.line, twice.answer.ideas[0]?.friendIds]).toEqual([3, "3 ideas for Sam", [second]]);
    answer = ideas([]);
    const two = await told(who, "ideas for Sam and Noah", { friendIds: [second, noah] });
    expect([two.line, two.answer.whoFor, two.answer.ideas[0]?.friendIds.toSorted()]).toEqual(["3 ideas", undefined, [noah, second].toSorted()]);
    // An empty list asks who it's for only when nobody is picked.
    answer = formAnswer({ kind: "ideas", ideas: [] });
    expect((await told(who, "ideas for Sam and Noah", { friendIds: [second, noah] })).outcome).toBe("cannot_help");
  });
});
