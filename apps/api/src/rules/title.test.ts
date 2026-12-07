import { describe, expect, it } from "vitest";
import { titleFits, titleLength } from "./title.js";

// PR #127: "at most 40 characters, counted as a person would (an emoji is one)". Break: counting UTF-16 units or code
// points, or an off-by-one at 40.
describe("a bubble's title", () => {
  it("counts an emoji, a family and an accented letter as one character each", () => {
    expect(titleLength("👋")).toBe(1);
    expect(titleLength("👨‍👩‍👧‍👦")).toBe(1);
    expect(titleLength("Café")).toBe(4);
  });

  it("fits from 1 to 40 characters", () => {
    expect(titleFits("")).toBe(false);
    expect(titleFits("a")).toBe(true);
    expect(titleFits("a".repeat(40))).toBe(true);
    expect(titleFits("a".repeat(41))).toBe(false);
    expect(titleFits("🎉".repeat(40))).toBe(true);
  });

  // Break: the API accepting what the database's 160-code-point backstop refuses.
  it("never fits more than the database saves", () => {
    expect(titleFits("👨‍👩‍👧‍👦".repeat(22))).toBe(true);
    expect(titleFits("👨‍👩‍👧‍👦".repeat(23))).toBe(false);
  });
});
