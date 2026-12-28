import { describe, expect, it } from "vitest";
import { numbersNotGiven } from "./found-numbers.js";

// Spec 010, "How Nudge answers": a number in Nudge's words that appears nowhere in what went to Claude or came back from
// a look-up drops the words.
// A Wednesday.
const TODAY = "2026-12-23";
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
    expect(numbersNotGiven(words, found, TODAY)).toEqual(wrong);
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
    expect(numbersNotGiven(words, [], TODAY)).toEqual([]);
  });

  // Break: a made-up count let through because a note happens to be number 15 or was written on the 15th.
  it("doesn't take a note's number or a date's day for an answer", () => {
    const notes = ['{"note":15,"written":"2026-12-15","text":"Noah likes jazz"}', '{"time":"15:00"}', '{"month":"2026-15"}'];
    expect(numbersNotGiven("You've met 15 times since 2026.", notes, TODAY)).toEqual([15]);
  });

  // Break: "made up to 12" read as a time and let through because the pattern for times is too wide.
  it("still checks a count after a word that can start a time", () => {
    expect(numbersNotGiven("You've met by 14 friends.", [], TODAY)).toEqual([14]);
  });

  // Each of these was dropped, so a true answer showed "can't help" (review of the look-ups, 2026-12-23).
  it.each([
    "You have dinner with Noah at 7 on Friday.",
    "Dinner's at 7 with Noah.",
    "Dinner with Noah is on Friday, 2 days from now.",
    "That's 2 days away.",
    "You could call Mike 3 tonight.",
    "Mike 3 likes sushi.",
    "I'd go with 7, so there's time to walk after.",
    "Invite 2 or 3 friends.",
    "Try 988 if things feel heavy.",
    "Two friends like sushi: Priya and Noah.",
    "You're free today, and dinner is 2 days away.",
    "Call Noah on Friday, 2 days from now.",
    "The wedding is on Jan 9, about 2 weeks away.",
    "Dinner at 7 this evening works.",
    "Dinner for six people sounds fun.",
    "Invite 2 or 3 friends who are free.",
    "I'd go with 7 or 8 if Noah is free.",
    "Book a table for 4 if everyone is coming.",
    // A month with its year is a date, from this month on (real-AI runs, 2026-12-28).
    "Indonesia in 4 months is around late April 2027.",
    "The move is in Mar. 2027, so there's time.",
    "The party is in December 2026.",
  ])("lets through %s", (words) => {
    expect(numbersNotGiven(words, ['{"day":"2026-12-25","time":"19:00","line":"Dinner with Noah"}', "Mike 3"], TODAY)).toEqual([]);
  });

  // Break: any of those let in so widely that a wrong count goes with it.
  it.each([
    ["Dinner with Noah is on Friday, 5 days from now.", [5]],
    ["That's 6 days away.", [6]],
    ["I'd ask Noah, you've met 15 times.", [15]],
    ["You could thank Noah for the 15 promises.", [15]],
    ["You've met by 7 friends.", [7]],
    ["You've kept around 12 this month.", [12]],
    ["You're at 9 for the year.", [9]],
    ["Your streak is at 9 and growing.", [9]],
    ["You've made around 12 today.", [12]],
    ["You could thank Noah for 9 years of friendship.", [9]],
    ["Ask Sam about 14 dinners with Noah this year.", [14]],
    ["Ask Sam about 14 dinners with Noah.", [14]],
    ["Book club has 14 members.", [14]],
    ["You've made twenty-five promises with Noah.", [25]],
    ["You and Noah are at 9 for the year.", [9]],
    ["Promises kept are at 9 and growing.", [9]],
    ["You could celebrate 40 catch-ups with Noah!", [40]],
    ["Invite the 12 friends who like sushi.", [12]],
    ["Pick 3 of your 40 friends.", [3, 40]],
    ["Call Noah on Friday, 5 days from now.", [5]],
    ["The wedding is on Jan 9, about 4 weeks away.", [4]],
    ["You have twelve friends who like sushi.", [12]],
    ["You have 12 friends who like sushi.", [12]],
    ["You'll have 2027 stars in April.", [2027]],
    ["In April 2027 promises were kept.", [2027]],
    ["In April 2027 stars were earned.", [2027]],
    ["You last saw Noah in March 2019.", [2019]],
    ["You two last met in Nov 2025.", [2025]],
  ])("still drops %s", (words, wrong) => {
    expect(numbersNotGiven(words, ['{"day":"2026-12-25"}'], TODAY)).toEqual(wrong);
  });

  // Break: a friend's name taken for a count, a question or a date.
  it("reads around friends' names", () => {
    const names = ["Mike 3", "Noah", "June"];
    expect(numbersNotGiven("You've met 3 times.", ["How often do I see Mike 3?"], TODAY, names)).toEqual([3]);
    expect(numbersNotGiven("Noah is your top friend with 15 promises, want to see them?", ["12"], TODAY, names)).toEqual([15]);
    expect(numbersNotGiven("The wedding is on 12 June.", [], TODAY, names)).toEqual([]);
    expect(numbersNotGiven("Mike 3 likes sushi.", [], TODAY, names)).toEqual([]);
  });

  // Break: a wrong day count let through because a later day read is on the same weekday as the date named.
  it("holds a day count to an exact date", () => {
    const read = ['{"day":"2026-12-25"}', '{"day":"2027-01-01"}'];
    expect(numbersNotGiven("Dinner is on Dec 25, 9 days from now.", read, TODAY)).toEqual([9]);
    expect(numbersNotGiven("Dinner is on Dec 25, 2 days from now.", read, TODAY)).toEqual([]);
  });

  // Break: a wrong day count let through because the number is somewhere in what was read; or your own words dropped.
  it("checks a day count against its day, and a count in words against either way of writing it", () => {
    expect(numbersNotGiven("Dinner is on Friday, 5 days from now.", ['{"day":"2026-12-25","of":5}'], TODAY)).toEqual([5]);
    expect(numbersNotGiven("Dinner is on Friday, 9 days from now.", ['{"day":"2027-01-01"}'], TODAY)).toEqual([]);
    expect(numbersNotGiven("Dinner for twelve friends sounds fun.", ["dinner for 12 on Friday"], TODAY)).toEqual([]);
    const wedding = "With 10 days until the wedding, you could take her to lunch on Friday.";
    expect(numbersNotGiven(wedding, ["Priya's wedding is in 10 days"], TODAY)).toEqual([]);
    expect(numbersNotGiven(wedding, ["Priya's wedding is soon"], TODAY)).toEqual([10]);
    expect(numbersNotGiven("Call Noah on Friday, the wedding is 10 days away.", ["the wedding is in 10 days"], TODAY)).toEqual([]);
    expect(numbersNotGiven("You have twenty-six friends.", ["26"], TODAY)).toEqual([]);
    expect(numbersNotGiven("There are 5 days until Friday.", ["5"], TODAY)).toEqual([5]);
    expect(numbersNotGiven("12 friends is a lot.", ["dinner for twelve"], TODAY)).toEqual([]);
  });
});
