import { describe, expect, it } from "vitest";
import { linePieces, piecesCut, tookIn } from "./note-lines.js";

// Pasting (spec 015, "What you can do", item 8; Tim, 2026-12-21): code splits pasted text at its line breaks, and a
// paragraph over 2,000 characters at its last full sentence end before 2,000. Nudge never splits a shorter paragraph.
describe("a note line's pieces", () => {
  // Break: a typed paragraph cut at its sentences, or its words changed.
  it("keeps a typed paragraph under 2,000 characters as one line, exactly as typed", () => {
    const paragraph = "Had coffee with Noah today. He's finally moving on Saturday and she said she'd come help. ".repeat(15).trimEnd();
    expect(Array.from(paragraph).length).toBeLessThan(2000);
    expect(linePieces(paragraph)).toEqual([paragraph]);
  });

  // Break: a pasted block kept as one line, or blank lines between paragraphs saved as lines.
  it("splits pasted text at its line breaks, leaving out blank lines", () => {
    expect(linePieces("Priya got the Figma job\n\nShe's been vegetarian since last year\r\nI'm away Jan 3 to 10\n")).toEqual([
      "Priya got the Figma job",
      "She's been vegetarian since last year",
      "I'm away Jan 3 to 10",
    ]);
  });

  // The spec's worked example: a 2,500-character paragraph. Break: a cut mid-sentence when a sentence ends before
  // 2,000, a piece over 2,000, or a character lost.
  it("cuts a 2,500-character paragraph at its last sentence end before 2,000", () => {
    const sentence = "Noah said the trip is on and we leave early. "; // 45 characters
    const paragraph = sentence.repeat(56).trimEnd(); // 2,519 characters
    const pieces = linePieces(paragraph);
    expect(pieces).toEqual([sentence.repeat(44).trimEnd(), sentence.repeat(12).trimEnd()]);
    expect(pieces.every((p) => Array.from(p).length <= 2000)).toBe(true);
  });

  // Break: no cut at all, or a cut that splits an emoji.
  it("cuts at 2,000 characters when no sentence ends before it, counting an emoji as one", () => {
    const words = "🙂".repeat(2500);
    expect(linePieces(words).map((p) => Array.from(p).length)).toEqual([2000, 500]);
  });
});

// Spec 015, "Which lines get numbers": split a line whose fact you removed, and none of its pieces goes again.
describe("piecesCut", () => {
  const cut = (was: string, now: string, ...added: string[]) => [...piecesCut(was, now, added.map((text) => ({ id: text, text })))].toSorted();
  const was = "Priya is vegetarian. She hates mushrooms and olives";

  // Break: a piece that goes out again, wherever the line was cut, whatever you typed on the piece since.
  it.each([
    ["at a sentence end", "Priya is vegetarian.", ["She hates mushrooms and olives"]],
    ["in the middle of a sentence", "Priya is vegetarian. She hates", ["mushrooms and olives"]],
    ["at its start", "", [was]],
    ["before its last word", "Priya is vegetarian. She hates mushrooms and", ["olives"]],
    ["into three, mid-sentence", "Priya is", ["vegetarian. She hates mushrooms", "and olives"]],
    ["and typed on", "Priya is vegetarian. She hates", ["Also mushrooms and olives, says Leo"]],
    ["and its first piece reworded", "Priya is vegan", ["She hates mushrooms and olives!"]],
  ])("finds the pieces of a line cut %s", (_where, now, pieces) => {
    expect(cut(was, now, "Leo rang", ...pieces)).toEqual(pieces.toSorted());
  });

  // Break: a line held back for good because it shares a word or two, or a word inside another ("tea" in "steak").
  it("leaves out lines that only share some of its words", () => {
    expect(cut(was, "Priya is vegetarian. She hates mushrooms", "Priya", "She", "Leo brought mushrooms")).toEqual([]);
    expect(cut("Priya hates tea", "Priya hates", "Bought tea for Leo", "Leo wants steak")).toEqual([]);
    expect(cut("Dr. Lee is moving", "", "Priya saw a Dr. about her knee")).toEqual([]);
    expect(cut(was, "", "Priya", "Priya is vegan")).toEqual([]);
  });

  // Break: writing a removed line's words again on purpose, or a comma added to it, holds other lines back.
  it("finds nothing when the line lost nothing", () => {
    expect(cut(was, was, was)).toEqual([]);
    expect(cut(was, "Priya is vegetarian, she hates mushrooms and olives.", was, "Priya")).toEqual([]);
  });
});

// Spec 015, "A line Nudge won't use": join a marked line to another and the joined line is marked.
describe("tookIn", () => {
  const was = "She's leaving Jun because he cheated. It's final. She told only me.";

  // Break: private words moved into another line go to the AI there.
  it.each([
    ["all of it, in other capitals and stops", "", "Priya likes tea, she's leaving Jun because he cheated, it's final, she told only me"],
    ["a sentence", "She's leaving Jun because he cheated. She told only me.", "It's final. Priya likes tea"],
    ["its beginning", "because he cheated. It's final. She told only me.", "Priya likes tea She's leaving Jun"],
    ["its last word", "She's leaving Jun because he cheated. It's final. She told only", "Priya likes tea me"],
  ])("finds a line that took in %s", (_what, now, after) => {
    expect(tookIn(was, now, "Priya likes tea", after)).toBe(true);
  });
  it("finds a line that took in a marked line of one word", () => {
    expect(tookIn("Pregnant", "", "Priya called", "Priya called Pregnant")).toBe(true);
  });

  // Break: a line marked for words it already had, a word inside another ("tea" in "team"), or words the marked line kept.
  it("leaves out a line that took nothing from it", () => {
    expect(tookIn("Priya's moving", "", "Leo says Priya's moving", "Leo says Priya's moving soon")).toBe(false);
    expect(tookIn("tea", "", "Priya called", "Priya called the team")).toBe(false);
    expect(tookIn("Pregnant", "Pregnant", "Priya called", "Priya called Pregnant")).toBe(false);
  });
});
