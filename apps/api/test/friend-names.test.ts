import { describe, expect, it } from "vitest";
import { friendFor, mentionedIn, namedIn, plainName, shortlist, spelledAs } from "../src/rules/friend-names.js";

// Which friend a name means (specs/010-nudge-agent, "The AI calls"). Friends as in the evals (Noah, Jeun, Priya, Mom,
// Ana), plus Ken to show short names.
const friends = ["Noah", "Jeun", "Priya", "Mom", "Ana", "Ken"].map((shortName, i) => ({ id: String(i), shortName }));
const named = (name: string, list = friends) => friendFor(name, list)?.shortName ?? null;

describe("friendFor", () => {
  // Tim, 2026-12-16: "June" for his friend Jeun gave a card for a stranger; the evals add "Noa" and "Priyah". Break:
  // any of them left unmatched, or a match that changes with letter case.
  it("finds a friend from a small slip in their name", () => {
    expect(["June", "noa", "Priyah", "NOAH", "Pri", "jeun"].map((n) => named(n))).toEqual(["Jeun", "Noah", "Priya", "Noah", "Priya", "Jeun"]);
  });

  // Spec: a name that isn't one of your friends asks "Who is Lily?". Break: a stranger, a 2-letter name or a 3-letter
  // name with one letter changed ("Ben" for Ken) taken as a friend.
  it("finds no one for a name too far from every friend", () => {
    expect(["Lily", "Max", "Al", "Ben", ""].map((n) => named(n))).toEqual([null, null, null, null, null]);
    expect(named("Jon", [{ id: "j", shortName: "John" }])).toBe("John");
    // Someone else, two letters off a short name (from /code-review): Kevin and Karen aren't Ken, Dana isn't Ana, Lily
    // isn't Lisa, Jonah isn't Noah.
    expect(["Kevin", "Karen", "Dana", "Jonah"].map((n) => named(n))).toEqual([null, null, null, null]);
    expect(named("Lily", [{ id: "l", shortName: "Lisa" }])).toBeNull();
    expect(named("Isla", [{ id: "l", shortName: "Lisa" }])).toBeNull();
  });

  // Two Sams can't be told apart, and a name equally close to two friends asks too. Break: the first one picked.
  it("finds no one when two friends fit equally", () => {
    const sams = [{ id: "a", shortName: "Sam" }, { id: "b", shortName: "Sam" }];
    expect(named("Sam", sams)).toBeNull();
    expect(named("Jean", [{ id: "a", shortName: "Jeun" }, { id: "b", shortName: "Joan" }])).toBeNull();
    // The closest wins: "Sam" is exactly Sam, and the first word of "Ana K." is Ana.
    expect(named("Sam", [{ id: "a", shortName: "Sam" }, { id: "b", shortName: "Pam" }])).toBe("Sam");
    expect(named("ana", [{ id: "a", shortName: "Ana K." }, { id: "b", shortName: "Anna" }])).toBe("Ana K.");
    // A friend saved as just "Sam" is Sam, over "Sam K." (from /code-review).
    expect(named("Sam", [{ id: "a", shortName: "Sam K." }, { id: "b", shortName: "Sam" }])).toBe("Sam");
  });
});

describe("spelledAs", () => {
  // The card's words spell the friend's name as saved. Break: "June" left in the title, or "Junebug" changed.
  it("swaps the name you wrote for your friend's, whole words only", () => {
    const jeun = { id: "1", shortName: "Jeun" };
    expect(spelledAs("Go to the gym with June", "June", jeun)).toBe("Go to the gym with Jeun");
    expect(spelledAs("June's Junebug party", "june", jeun)).toBe("Jeun's Junebug party");
    // Only the first time: the second "June" may be the month. A "$" in a saved name is kept (from /code-review).
    expect(spelledAs("Gym with June on June 5", "June", jeun)).toBe("Gym with Jeun on June 5");
    expect(spelledAs("Call Kesy", "Kesy", { id: "2", shortName: "Ke$$y" })).toBe("Call Ke$$y");
  });
});

describe("namedIn", () => {
  // Tim, 2026-12-18: the idea "Send Jeun a photo" came as a card for "Just you". A friend's saved name in the words, as
  // a whole word, is that friend; a part of a word, or a name two friends share, is no one. Break: Jeun left off, "Ana"
  // found in "Banana", or one of two Sams picked.
  it("finds friends by their saved names, whole words only", () => {
    expect(namedIn("Send Jeun a photo", friends).map((f) => f.shortName)).toEqual(["Jeun"]);
    expect(namedIn("Bake Noah's favourite cake with Ana", friends).map((f) => f.shortName)).toEqual(["Noah", "Ana"]);
    expect(namedIn("Bring banana bread", friends)).toEqual([]);
    // Written as a name: "Mom" is your friend, "Priya's mom" isn't.
    expect(namedIn("Send flowers to Priya's mom", friends, true).map((f) => f.shortName)).toEqual(["Priya"]);
    expect(namedIn("Call Mom", friends, true).map((f) => f.shortName)).toEqual(["Mom"]);
    expect(namedIn("ideas for noah", friends).map((f) => f.shortName)).toEqual(["Noah"]);
    const sams = [{ id: "a", shortName: "Sam K." }, { id: "b", shortName: "Sam L." }];
    expect(namedIn("Call Sam", sams)).toEqual([]);
    expect(namedIn("Call Sam K. tonight", sams).map((f) => f.id)).toEqual(["a"]);
    expect(namedIn("Call Sam", [{ id: "a", shortName: "Sam" }, { id: "b", shortName: "sam" }])).toEqual([]);
  });

  // From /code-review of #590. Break: "Call Sam K." putting Sam on too, a friend in a script with no capitals (or saved
  // in lowercase) never found, or "ideas for Noah and Sam" with two Noahs read as about Sam alone.
  it("takes the longest name, finds names with no capitals, and tells a message about two friends from one", () => {
    const sam = [{ id: "a", shortName: "Sam" }, { id: "b", shortName: "Sam K." }];
    expect(namedIn("Call Sam K.", sam, true).map((f) => f.id)).toEqual(["b"]);
    expect(namedIn("Call Sam, then Sam K.", sam, true).map((f) => f.id)).toEqual(["a", "b"]);
    expect(namedIn("给李明打电话", [{ id: "l", shortName: "李明" }], true).map((f) => f.id)).toEqual(["l"]);
    expect(namedIn("Call Ana", [{ id: "l", shortName: "李明" }], true)).toEqual([]);
    expect(namedIn("Send jeun a photo", [{ id: "j", shortName: "jeun" }], true).map((f) => f.id)).toEqual(["j"]);
    const noahs = [{ id: "a", shortName: "Noah" }, { id: "b", shortName: "Noah" }, { id: "s", shortName: "Sam" }];
    expect(namedIn("ideas for Noah and Sam", noahs).map((f) => f.id)).toEqual(["s"]);
    expect(mentionedIn("ideas for Noah and Sam", noahs).map((f) => f.id)).toEqual(["a", "b", "s"]);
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
  // Tim, 2026-12-20: his friend is saved as "Rachel ❤️". Break: "rachel" in the chat finds no one, or the words Nudge
  // writes ("Dinner with Rachel") don't find her.
  const rachel = { id: "r", shortName: "Rachel ❤️" };
  it("finds a friend saved with emoji by the plain name", () => {
    expect(friendFor("rachel", [rachel, ...friends])?.id).toBe("r");
    expect(friendFor("Rachel ❤️", [rachel, ...friends])?.id).toBe("r");
    expect(friendFor("mom", [{ id: "m", shortName: "❤️ Mom" }])?.id).toBe("m");
    expect(namedIn("Dinner with Rachel", [rachel], true).map((f) => f.id)).toEqual(["r"]);
    expect(mentionedIn("Call Rachel's mom", [rachel]).map((f) => f.id)).toEqual(["r"]);
  });

  // Break: the card's title gets the heart ("Dinner with Rachel ❤️"), against "Names in sentences".
  it("spells a slip as the plain name", () => {
    expect(spelledAs("Dinner with Rachl", "Rachl", rachel)).toBe("Dinner with Rachel");
    // Written with the heart, as saved (from /code-review). Break: "Dinner with Rachel ❤️" kept.
    expect(spelledAs("Dinner with Rachel ❤️", "Rachel ❤️", rachel)).toBe("Dinner with Rachel");
  });
});
