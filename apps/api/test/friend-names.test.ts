import { describe, expect, it } from "vitest";
import { besidePicks, mentionedIn, plainName, shortlist } from "../src/rules/friend-names.js";

// Friends' names in words (specs/010-nudge-agent, "The AI calls"). The model picks which friend a name means; these
// are what code still does: which friend a message is about, and the shortlist sent with it.

describe("mentionedIn", () => {
  // Which friend a message is about, for the notes sent with it. A part of a word is no one. Break: "Ana" found in
  // "Banana", or a lower-case name missed.
  it("finds friends by their saved names, whole words only", () => {
    const friends = ["Noah", "Jeun", "Ana"].map((shortName, i) => ({ id: String(i), shortName }));
    expect(mentionedIn("Bake Noah's favourite cake with Ana", friends).map((f) => f.shortName)).toEqual(["Noah", "Ana"]);
    expect(mentionedIn("Bring banana bread", friends)).toEqual([]);
    expect(mentionedIn("ideas for noah", friends).map((f) => f.shortName)).toEqual(["Noah"]);
  });

  // From /code-review of #590. Break: "Call Sam K." finding Sam too, or a friend in a script with no capitals never found.
  it("takes the longest name, and finds names with no capitals", () => {
    const sam = [{ id: "a", shortName: "Sam" }, { id: "b", shortName: "Sam K." }];
    expect(mentionedIn("Call Sam K.", sam).map((f) => f.id)).toEqual(["b"]);
    expect(mentionedIn("Call Sam, then Sam K.", sam).map((f) => f.id)).toEqual(["a", "b"]);
    expect(mentionedIn("给李明打电话", [{ id: "l", shortName: "李明" }]).map((f) => f.id)).toEqual(["l"]);
    const noahs = [{ id: "a", shortName: "Noah" }, { id: "b", shortName: "Noah" }, { id: "s", shortName: "Sam" }];
    expect(mentionedIn("ideas for Noah and Sam", noahs).map((f) => f.id)).toEqual(["a", "b", "s"]);
  });
});

describe("besidePicks", () => {
  // Spec 010, "Friends you picked with @". Break: a plain "Sam" read as another Sam than the one picked, or a Sam you named
  // beside them left out.
  it("keeps another friend with a picked friend's first name only when the words name them", () => {
    const sams = [["a", "Sam", "Sam"], ["k", "Sam K. ❤️", "Sam Kim"], ["l", "Sam L.", "Sam Lee"], ["n", "Noah", "Noah Park"]] as const;
    const friends = sams.map(([id, shortName, fullName]) => ({ id, shortName, fullName }));
    const kept = (text: string, ...picked: string[]) => besidePicks(text, friends, picked).map((f) => f.id).join("");
    expect([kept("dinner with Sam"), kept("dinner with Sam", "n")]).toEqual(["akln", "akln"]);
    for (const text of ["dinner with Sam", "Sam Kim's birthday", "call Sam K. today"]) expect([text, kept(text, "k")]).toEqual([text, "kn"]);
    for (const text of ["Sam and Sam Lee", "Sam K. and Sam L.", "Sam K and Sam L", "Sam K. and sam l."]) expect([text, kept(text, "k")]).toEqual([text, "kln"]);
    expect([kept("Sam K. and Sam", "k"), kept("Sam Kim and Sam", "k"), kept("Sam and Sam K.", "a")]).toEqual(["akn", "akn", "akn"]);
  });

  // From /code-review. Break: "Sam a photo" read as Sam Adams, or hiding him later on; "sam li" or "sam l," read as nobody.
  it("doesn't read the word a or I as a last name", () => {
    const friends = [["k", "Sam K.", "Sam Kim"], ["a", "Sam A.", "Sam Adams"], ["l", "Sam L.", "Sam Li"], ["i", "Sam I.", "Sam Ito"]] as const;
    const kept = (text: string) => besidePicks(text, friends.map(([id, shortName, fullName]) => ({ id, shortName, fullName })), ["k"]).map((f) => f.id).join("");
    for (const text of ["text Sam a photo", "tell Sam I miss him", "tell sam i'm late"]) expect([text, kept(text)]).toEqual([text, "k"]);
    for (const text of ["text Sam a photo and call Sam A.", "Sam K. and sam a, friday"]) expect([text, kept(text)]).toEqual([text, "ka"]);
    for (const text of ["Sam K. and sam li", "sam l, sam k friday", "sam k and sam l friday"]) expect([text, kept(text)]).toEqual([text, "kl"]);
  });
});

describe("shortlist", () => {
  // Spec 010, "The AI calls": every friend up to 50; past that the 20 closest to the message's words, and the friends
  // the chat's cards are about, in the order of your friends. Break: a friend left out under 51, the misspelled friend
  // ("Prya") not sent, or a friend on an open card dropped.
  it("sends every friend up to 50, else the 20 closest and the ones to keep", () => {
    const fifty = Array.from({ length: 50 }, (_, i) => ({ id: String(i), shortName: `Friend${String(i)}` }));
    expect(shortlist("dinner", fifty, [])).toEqual(fifty);
    const many = [...fifty, { id: "p", shortName: "Priya ❤️" }, { id: "k", shortName: "Ken" }];
    const sent = shortlist("dinner with Prya", many, ["k"]);
    expect(sent.length).toBe(21);
    expect(sent.map((f) => f.id)).toEqual(expect.arrayContaining(["p", "k"]) as unknown);
    expect(sent.at(-1)?.id).toBe("k");
  });

  // From /code-review: Chinese, Japanese and Thai have no spaces between words, so "给李明打电话" is one word. Break:
  // 李明 ranked with everyone else and left off.
  it("finds a name with no capitals inside the words", () => {
    const fifty = Array.from({ length: 60 }, (_, i) => ({ id: String(i), shortName: `Friend${String(i)}` }));
    const sent = shortlist("给李明打电话", [...fifty, { id: "l", shortName: "李明" }], []);
    expect(sent.map((f) => f.id)).toContain("l");
  });
});

describe("plainName", () => {
  // docs/copy.md, "Names in sentences" (Tim, 2026-12-20: "Take a break from Rachel ❤️?"). Break: an emoji, a flag, a
  // skin tone or a family's joiners left in, or a letter, digit or dash taken out of a real name.
  it("takes emoji and decorative symbols out of a name, and keeps every letter", () => {
    const said = ["Rachel ❤️", "❤️ Mom", "Sam 🏀🔥", "Ana 🇵🇹", "Jo 👍🏽", "Mum 👨‍👩‍👧", "Kai 1️⃣", "Lou ♡", "Bea ★ Kim", "Ren❤Ito"];
    expect(said.map(plainName)).toEqual(["Rachel", "Mom", "Sam", "Ana", "Jo", "Mum", "Kai", "Lou", "Bea Kim", "Ren Ito"]);
    // "ශ්‍රී" (Sri) has a joiner between its letters, as Sinhala and Malayalam write (from /code-review).
    const kept = ["Zoë", "李明", "Jean-Luc", "Sam K.", "Agent 47", "O'Neil", "#1 Fan", "ශ්\u200Dරී"];
    expect(kept.map(plainName)).toEqual(kept);
  });

  // Break: a friend saved as only emoji named "" in a sentence ("Take a break from ?").
  it("keeps a name that is only emoji as saved", () => {
    expect(["🐶", "❤️🔥"].map(plainName)).toEqual(["🐶", "❤️🔥"]);
  });
});

describe("names with emoji", () => {
  // Tim, 2026-12-20: his friend is saved as "Rachel ❤️". Break: "Call Rachel's mom" not about her.
  it("finds a friend saved with emoji by the plain name", () => {
    expect(mentionedIn("Call Rachel's mom", [{ id: "r", shortName: "Rachel ❤️" }]).map((f) => f.id)).toEqual(["r"]);
  });
});
