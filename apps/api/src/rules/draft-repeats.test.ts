import { describe, expect, it } from "vitest";
import { repeatsLine } from "./draft-repeats.js";

// Spec 015 decision 22, "In the chat": a text Nudge drafts for a friend or a group never uses a line its share keeps
// from them. The prompt asks; code drops a draft that repeats a line's distinctive words anyway: 3 words in a row, or
// a word that names something (a capitalised name such as Lexapro, or a sensitive word such as chemo). The user's own
// words, friends' names and words from lines it may use don't count, so an everyday plan isn't thrown away.
describe("repeatsLine", () => {
  const none = { free: "", names: ["Sam", "Priya"] };

  // Break: "How's the Lexapro going?" let through to Sam, or a diagnosis or religion copied into a group plan.
  it("catches a capitalised name or a sensitive word from the line", () => {
    expect(repeatsLine("Ask how the Lexapro is going", "Sam told me he's been on Lexapro since March", none)).toBe(true);
    expect(repeatsLine("Bring soup after chemo", "Sam starts chemo next week", none)).toBe(true);
    expect(repeatsLine("Lunch after church", "Sam goes to church most Sundays", none)).toBe(true);
    expect(repeatsLine("Ask about his ACL", "Sam tore his ACL", none)).toBe(true);
  });

  // Break: a name missed because it starts the line or follows "Dr." (from /code-review).
  it("catches a name at the start of a line or after a title", () => {
    expect(repeatsLine("Ask how the Lexapro is going", "Lexapro since March, Sam says it helps", none)).toBe(true);
    expect(repeatsLine("Ask how things are with Dr. Kaplan", "Sam sees Dr. Kaplan every week", none)).toBe(true);
  });

  // Break: the line's own words copied in, with no name or sensitive word among them.
  it("catches 3 words in a row from the line, 2 of them distinctive", () => {
    expect(repeatsLine("Ask how the new job hunt is going", "Sam got let go, the new job hunt is rough", none)).toBe(true);
    // One distinctive word in a run is an everyday plan (from /code-review).
    expect(repeatsLine("Go out for dinner", "Sam and I went out for dinner and he told me about the divorce", none)).toBe(false);
  });

  // Break: a draft dropped for sharing only common words, a friend's name, a day, or the line's first word.
  it("lets common words, names, days and a sentence's first word through", () => {
    expect(repeatsLine("Dinner with Sam on Friday", "Talked with Sam on Friday about his depression", none)).toBe(false);
    expect(repeatsLine("Call him to see how he is", "Called him to see how he is doing with the depression", none)).toBe(false);
    expect(repeatsLine("Rock climbing Saturday", "Climbing with Sam. Rock bottom after the breakup", none)).toBe(false);
  });

  // Break: your own words, or a line the draft may use, counted against it ("call Sam after his chemo" is yours to send).
  it("never counts words you typed or words from a line the draft may use", () => {
    expect(repeatsLine("Call Sam after his chemo", "Sam starts chemo next week", { ...none, free: "call sam monday after his chemo" })).toBe(false);
    expect(repeatsLine("Nut-free dinner at Luigi's", "Sam told me he's bi, at dinner at Luigi's", { ...none, free: "Sam loves dinner at Luigi's" })).toBe(false);
  });

  // Break: "Sam's" or a capital letter read as a different word.
  it("matches words whatever their case or a 's", () => {
    expect(repeatsLine("check on sam's lexapro", "Sam told me he's on Lexapro", none)).toBe(true);
    expect(repeatsLine("Ask how Sam’s Depression is", "Sam's depression is back", none)).toBe(true);
  });
});
