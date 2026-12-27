import { describe, expect, it } from "vitest";
import type { ReadCase, WhoCase } from "../evals/read-cases.js";
import { readProblems, type Read } from "../evals/read-run.js";

// The reading evals' checks (evals/read-run.ts). Break: a "Who?" about the wrong word, or a second one, passing.
const quiet: Read = { asked: [], about: [], lasting: false, fact: null, share: "open", replaced: false };
const asking = (...words: string[]): Read => ({ ...quiet, asked: words.map((said) => ({ said, likely: [] })) });
const failed = (c: ReadCase | WhoCase, got: Read) => readProblems(c, got).filter((p) => p !== null).length;

describe("readProblems", () => {
  it("wants one Who? about the word the case names, or none", () => {
    const he: WhoCase = { id: "he", group: "Reading a line", line: "Priya got the job. He left.", asks: "he" };
    expect([asking("He"), asking("she"), asking("He", "she"), quiet].map((got) => failed(he, got))).toEqual([0, 1, 1, 1]);
    expect([quiet, asking("she")].map((got) => failed({ ...he, asks: null }, got))).toEqual([0, 1]);
    // Quiet, but tied to nobody when the friend was clear.
    expect(failed({ ...he, asks: null, about: ["Priya"] }, quiet)).toBe(1);
  });

  it("checks a fact, who it may reach and what it replaces", () => {
    const burgers: ReadCase = { id: "b", group: "Replaced", line: "Sam's back on burgers", lasting: true, share: "open", factHas: "burgers", replaces: true };
    expect(failed(burgers, { ...quiet, lasting: true, fact: "Sam eats Burgers", replaced: true })).toBe(0);
    expect(failed(burgers, { ...quiet, share: "private" })).toBe(4);
  });
});
