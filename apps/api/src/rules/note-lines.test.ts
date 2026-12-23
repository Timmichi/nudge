import { describe, expect, it } from "vitest";
import { linePieces, piecesCut } from "./note-lines.js";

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
