import { describe, expect, it } from "vitest";
import { linePieces } from "./note-lines.js";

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
