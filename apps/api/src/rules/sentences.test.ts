import { describe, expect, it } from "vitest";
import { sentenceOf, stillWantOf } from "./sentences.js";

const line = (title: string, names: string[], countsAs: Parameters<typeof sentenceOf>[2] = null) =>
  sentenceOf(title, names, countsAs).sentence;
const short = (title: string, names: string[]) => sentenceOf(title, names, null).shortSentence;

// docs/copy.md, "Names in sentences" (Tim, 2026-12-21): the thing, then the friend, once. The titles are staging's and
// the evals' (wording/PLAN.md, part 1).
describe("a promise or reminder's line", () => {
  // Break: the old join, "Text them with Jeun", "Ingrid · Read poems", or "Dinner with Noah with Noah".
  it("reads staging's titles as sentences", () => {
    expect([
      line("Text them", ["Jeun"]),
      line("Read poems", ["Ingrid ❤️"]),
      line("Dinner with Noah", ["Noah"]),
      line("Text Jeun about her dad", ["Jeun"]),
      line("Send them a photo from your day", ["Jeun"]),
      line("Basketball", ["Sam"]),
    ]).toEqual([
      "Text Jeun",
      "Read poems with Ingrid",
      "Dinner with Noah",
      "Text Jeun about her dad",
      "Send Jeun a photo from your day",
      "Basketball with Sam",
    ]);
  });

  // Copy rule 3, names never he or she. Break: "her" always read as one or the other ("Ask Jeun mom"), or "they" swapped
  // ("how Jeun are").
  it("puts the name in place of him, her and them", () => {
    expect([
      line("see her", ["Priya"]),
      line("Call him tonight", ["Noah"]),
      line("Bring her dinner", ["Priya"]),
      line("Ask her mom how she's doing", ["Jeun"]),
      line("Ask about their trip", ["Sam"]),
      line("Ask how they are", ["Jeun"]),
      line("Text her mom", ["Jeun"]),
    ]).toEqual([
      "See Priya",
      "Call Noah tonight",
      "Bring Priya dinner",
      "Ask Jeun's mom how Jeun's doing",
      "Ask about Sam's trip",
      "Ask Jeun how they are",
      "Text Jeun's mom",
    ]);
  });

  // Break: "Ask how the offer went with Jeun", or a name pushed in front of someone the title already names.
  it("puts the name after a verb that takes a person", () => {
    expect([
      line("Ask how the offer went", ["Jeun"]),
      line("Bring the book", ["Sam"]),
      line("Meet for coffee", ["Noah"]),
      line("See a movie", ["Noah"]),
      line("Call June", ["Jeun"]),
      line("Call", ["Jeun"]),
      line("Lunch with Sam", ["Noah"]),
    ]).toEqual([
      "Ask Jeun how the offer went",
      "Bring Sam the book",
      "Meet Noah for coffee",
      "See a movie with Noah",
      "Call June",
      "Call Jeun",
      "Lunch with Sam & Noah",
    ]);
  });

  // From /code-review: a verb that already has its thing, a Title Case title, or "show up" never takes the name in
  // the middle, and the name is never left out. Break: "Call Jeun mom", "Thank Sam you card", "Send Christmas card".
  it("puts the name at the end when the verb has its thing already", () => {
    expect([
      line("Call mom", ["Jeun"]),
      line("Thank you card", ["Sam"], "give"),
      line("Show up to the game", ["Sam"]),
      line("Send Christmas card", ["Jeun"], "give"),
      line("Ask About The Offer", ["Jeun"]),
      line("Send that playlist", ["Noah"]),
    ]).toEqual([
      "Call mom with Jeun",
      "Thank you card for Sam",
      "Show up to the game with Sam",
      "Send Christmas card for Jeun",
      "Ask Jeun About The Offer",
      "Send Noah that playlist",
    ]);
  });

  // Spec F4: "Sam & Priya", and "Sam +2" where one line must fit. Break: "+1" for two, or a friend dropped when the
  // title names only one of them.
  it("names several friends", () => {
    const five = ["Ingrid ❤️", "Jeun", "Noah", "Sam", "Priya"];
    expect([sentenceOf("Hotpot", five, null), sentenceOf("Text them", ["Ingrid", "Jeun"], null)]).toEqual([
      { sentence: "Hotpot with Ingrid, Jeun, Noah, Sam & Priya", shortSentence: "Hotpot with Ingrid +4" },
      { sentence: "Text Ingrid & Jeun", shortSentence: "Text Ingrid & Jeun" },
    ]);
    expect([line("Dinner with Noah", ["Noah", "Sam"]), short("Dinner with Noah", ["Noah", "Sam", "Leo"])]).toEqual([
      "Dinner with Noah & Sam",
      "Dinner with Noah +2",
    ]);
  });

  // Break: a lower-case line on screen, "IPhone", or emoji left between the thing and the name.
  it("starts with a capital and keeps a title's emoji at the end", () => {
    expect([
      line("hotpot", ["Ingrid"]),
      line("text them", ["Jeun"]),
      line("iPhone setup", ["Jeun"]),
      line("Hotpot 🍲", ["Ingrid ❤️"]),
      line("Movie night!", ["Jeun"]),
      line("🎂 Cake", ["Ingrid"]),
      line("🍲", ["Ingrid"]),
    ]).toEqual([
      "Hotpot with Ingrid",
      "Text Jeun",
      "iPhone setup with Jeun",
      "Hotpot with Ingrid 🍲",
      "Movie night with Jeun!",
      "🎂 Cake with Ingrid",
      "🍲 with Ingrid",
    ]);
  });

  // From the Claude review on #774: "&" joins only names, never a thing. Break: "Play with the dog & Sam" or "Dinner
  // with my mom & Noah" (any "with" switching to "&"), "Coffee with Sam with Priya", or "Lunch with Sam & Priya" when
  // it's for Priya.
  it("joins with & only after a name", () => {
    expect([
      line("Play with the dog", ["Sam"]),
      line("Dinner with my mom", ["Noah"]),
      line("Lunch with Sam", ["Sam", "Priya"]),
      line("Coffee with Sam", ["Priya"]),
      line("Bake with the kids", ["Ingrid"], "give"),
      line("Lunch with Sam", ["Priya"], "give"),
    ]).toEqual([
      "Play with the dog, with Sam",
      "Dinner with my mom, with Noah",
      "Lunch with Sam & Priya",
      "Coffee with Sam & Priya",
      "Bake with the kids for Ingrid",
      "Lunch with Sam for Priya",
    ]);
  });

  // Spec F4's Counts as: Give and Help are for someone. Break: "Flowers with Ingrid".
  it("says for when it counts as Give or Help", () => {
    expect([line("Flowers", ["Ingrid"], "give"), line("Move boxes", ["Noah"], "help"), line("Lunch", ["Noah"], "meet_up")]).toEqual([
      "Flowers for Ingrid",
      "Move boxes for Noah",
      "Lunch with Noah",
    ]);
  });

  // Break: "with" and nobody, or "them" swapped for nothing.
  it("is the title alone for a reminder that's Just me", () => {
    expect([sentenceOf("go for a run", [], null), sentenceOf("Gym", [], "play")]).toEqual([
      { sentence: "Go for a run", shortSentence: "Go for a run" },
      { sentence: "Gym", shortSentence: "Gym" },
    ]);
  });
});

// The check-in's question under a No (spec F7, "Still want to call Priya?"). Break: "Still want to hotpot with Ingrid?",
// or "jeun's" in lower case.
describe("the check-in's Still want question", () => {
  it("asks with 'to' only before a verb", () => {
    expect([
      stillWantOf("Text Jeun", ["Jeun"]),
      stillWantOf("Read poems with Ingrid", ["Ingrid ❤️"]),
      stillWantOf("Hotpot with Ingrid", ["Ingrid"]),
      stillWantOf("Jeun's birthday dinner", ["Jeun"]),
      stillWantOf("Movie night with Jeun!", ["Jeun"]),
      stillWantOf("Go for a run", []),
    ]).toEqual([
      "Still want to text Jeun?",
      "Still want to read poems with Ingrid?",
      "Still want hotpot with Ingrid?",
      "Still want Jeun's birthday dinner?",
      "Still want movie night with Jeun?",
      "Still want to go for a run?",
    ]);
  });
});
