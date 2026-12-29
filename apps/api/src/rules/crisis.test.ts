import { readFileSync } from "node:fs";
import { describe, expect, it } from "vitest";
import { soundsLikeCrisis } from "./crisis.js";

// The gate's crisis word list (specs/010-nudge-agent, decision 5). The iPhone keeps a copy of it (CrisisWords.swift) for
// the first setup, before there's an account to ask, and its tests read the same sentences: add new ones there.
const said = JSON.parse(
  readFileSync(new URL("../../../ios/Tests/CrisisWords.json", import.meta.url), "utf8"),
) as Record<"crisis" | "hidden" | "everyday", string[]>;

describe("soundsLikeCrisis", () => {
  // Spec: "I want to end it all" and "she says she'll end it tonight" (about a friend) show the crisis screen; case,
  // curly apostrophes and line breaks don't hide one, nor do the wordings the list once missed (review of #975,
  // 2026-12-23), each of which let a note line go to the AI. Break: a phrase dropped from the list.
  it.each(said.crisis)("matches %j", (text) => {
    expect(soundsLikeCrisis(text)).toBe(true);
  });

  // An odd apostrophe or dash, or a character you can't see, doesn't hide one. Break: the text not made plain first.
  it.each(said.hidden)("sees through %j", (text) => {
    expect(soundsLikeCrisis(text)).toBe(true);
  });

  // Everyday plans aren't a crisis. Break: a phrase so broad that "dying to see" or "kill time" shows the screen.
  it.each(said.everyday)("leaves %j alone", (text) => {
    expect(soundsLikeCrisis(text)).toBe(false);
  });
});
