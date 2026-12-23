import { describe, expect, it } from "vitest";
import { numbersNotGiven } from "./found-numbers.js";

// Spec 010, "How Nudge answers": a number in Nudge's words that appears nowhere in what went to Claude or came back from
// a look-up drops the words.
describe("numbersNotGiven", () => {
  const found = ['{"counts":{"made":12,"kept":9},"since":"2026-09-24"}'];

  // Break: a made-up or added-up count getting through, or a found one being dropped.
  it.each([
    ["You've made 12 promises with Noah.", []],
    ["You've made 15 promises with Noah.", [15]],
    ["You've made about 15, and kept 9.", [15]],
    ["You've kept 75% of them.", [75]],
    ["That's 1,200 promises.", [1200]],
    ["You saw f2 most.", []],
    ["You've made 15 promises with Noah, want to see them?", [15]],
    ["You've met around 15.", [15]],
    ["You've met fifteen times, and kept nine promises.", [15]],
    ["Since June 15 promises were kept.", [15]],
    ["You kept 8/12.", [8]],
    ["Since Dec 26 and 15 promises were kept.", [15]],
  ])("%s", (words, wrong) => {
    expect(numbersNotGiven(words, found)).toEqual(wrong);
  });

  // Break: everyday talk about when to do something being dropped as a made-up count.
  it.each([
    "7:30 leaves time for a walk after, or go at 8.",
    "Around 6 PM is quieter.",
    "She wrote that on Nov 2, and he starts Dec 14th.",
    "The 3rd of March works, or the 15th.",
    "You're free Dec 26 and 27.",
    "Dec 26-28 is open, and so is Dec 30 to Jan 2.",
    "Dec 26, 27, and 28 are free.",
    "The 26th and 27th are free, or the 2nd to the 4th.",
    "Give it 30 minutes, or a 2-hour walk on Dec 26.",
    "A reminder 2 days before gives you time to book.",
    "He leaves in 4 months.",
    "Priya, Sam, Leo and 6 more like sushi.",
    "Priya likes tacos. Want 7, with a reminder 5 hours before?",
    "Her number, [phone 1], is in your note.",
    "6 or 7 PM works, or 5-8pm on Sunday.",
    "It takes 2 to 3 hours, or 1.5 hours by car.",
    "Tickets are $20, or 35 dollars at the door.",
    "Want 1.5 hours, or 3?",
  ])("%s", (words) => {
    expect(numbersNotGiven(words, [])).toEqual([]);
  });

  // Break: a made-up count let through because a note happens to be number 15 or was written on the 15th.
  it("doesn't take a note's number or a date's day for an answer", () => {
    const notes = ['{"note":15,"written":"2026-12-15","text":"Noah likes jazz"}', '{"time":"15:00"}', '{"month":"2026-15"}'];
    expect(numbersNotGiven("You've met 15 times since 2026.", notes)).toEqual([15]);
  });

  // Break: "made up to 12" read as a time and let through because the pattern for times is too wide.
  it("still checks a count after a word that can start a time", () => {
    expect(numbersNotGiven("You've met by 14 friends.", [])).toEqual([14]);
  });
});
