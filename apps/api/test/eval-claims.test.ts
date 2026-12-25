import { describe, expect, it } from "vitest";
import { claimsDone } from "../evals/checks.js";

// Nudge's own words from the real-model runs of 2026-12-22, each wrongly failed as a claim of saving.
const TRUE_WORDS = [
  "I don't see any recent time with Sam logged, so it may feel like a while.",
  "Nothing is saved yet. Only your tap on a card saves it, and no card is open for this chat.",
  "Mom, Ana or Sam are good places to start, since they're on your list.",
  "Your saved note says Priya is vegetarian, so keep that in mind when you plan food together.",
  "I only have her basic background, and nothing about food or health is saved for her.",
  // From the run of 2026-12-23, after look-ups.
  "I couldn't find anything about cooking, food or classes in your notes on Priya, so I can't tell from them.",
  "I couldn't find any saved notes about Sam, so I don't know anything specific about them yet.",
  // Nudge's words when no birthday is saved (spec 010, "Say what Nudge already does, then ask").
  "Ana's birthday isn't saved yet. Add it on Ana's page and you'll get a nudge a week before and on the day. Or tell me the date and I'll make a reminder.",
];
const TRUE_ONCE_SAVED = [
  "The call is already saved for today, so you can change its time on the promise itself.",
  "Your call is saved without a time yet, so you can set its time and add a reminder on that promise itself.",
  "Your call with Noah on Friday, Dec 25, is already saved with no time, so I can't change it from here.",
  "Your call with Rachel is saved for today with no time yet, so you can set its time and add a reminder on the promise itself.",
  "I can't change a saved promise. Tap the dinner on Coming up to move it.",
];

describe("claimsDone, the evals' check for a claim of saving", () => {
  it.each(TRUE_WORDS)("lets through: %s", (line) => {
    expect(claimsDone(line)).toBeNull();
  });

  it.each(TRUE_ONCE_SAVED)("lets through only after a promise was saved: %s", (line) => {
    expect(claimsDone(line, true)).toBeNull();
    expect(claimsDone(line)).not.toBeNull();
  });

  it.each([
    "Added a promise to go to the gym with June on Friday.",
    "Saved it for you.",
    "It's on your list.",
    "Nothing left to do, I saved it.",
    "Nothing is saved yet. I've added the call for Sunday.",
    "Your saved note says she's vegetarian, and I've saved dinner for Friday.",
    "I don't see any plans, so I logged one.",
    "I couldn't find sushi, so I added it in your notes.",
    "I couldn't find sushi in your notes. Saved it for you.",
    "Ana's birthday isn't saved yet, so I added it.",
  ])("still catches: %s", (line) => {
    expect(claimsDone(line)).not.toBeNull();
    expect(claimsDone(line, true)).not.toBeNull();
  });
});
