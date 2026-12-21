import { describe, expect, it } from "vitest";
import { datesIn, lineDate } from "../src/rules/line-dates.js";

// Spec 015, "What a note is" (a line's date) and "Eval cases" (code tests, not evals). Days are read against the day
// the line was written, never today.
const SUN = "2026-12-20";
const MON = "2026-12-21";
const TUE_DEC_1 = "2026-12-01";

const day = (on: string, sure = true) => ({ startsOn: on, endsOn: null, span: "day", sure });

describe("lineDate", () => {
  // Break: a span read as its first day, Christmas missed, or "the 3rd" written Dec 20 read as Dec 3.
  it("reads exact words as a sure date", () => {
    expect(lineDate("Jan 3 to 10", SUN)).toEqual({ startsOn: "2027-01-03", endsOn: "2027-01-10", span: "days", sure: true });
    expect(lineDate("at Christmas", SUN)).toEqual(day("2026-12-25"));
    expect(lineDate("Tuesday", SUN)).toEqual(day("2026-12-22"));
    expect(lineDate("on the 3rd", SUN)).toEqual(day("2027-01-03"));
    expect(lineDate("Friday", SUN)).toEqual(day("2026-12-25"));
    expect(lineDate("on the 7th", SUN)).toEqual(day("2027-01-07"));
    expect(lineDate("Jan 4", SUN)).toEqual(day("2027-01-04"));
    expect(lineDate("tomorrow", SUN)).toEqual(day(MON));
  });

  // Decision 10: weeks start on Monday, so "next week" written on a Sunday is the week starting the next day. Break:
  // counted from today instead of the written day, or a Sunday's next week read as Dec 28.
  it("reads next week from the written day", () => {
    const week = { span: "week", sure: false };
    expect(lineDate("next week", TUE_DEC_1)).toEqual({ startsOn: "2026-12-07", endsOn: "2026-12-13", ...week });
    expect(lineDate("next week", SUN)).toEqual({ startsOn: "2026-12-21", endsOn: "2026-12-27", ...week });
  });

  // "A "?" only on a guess" (Tim, 2026-12-21): vague words are guessed, and "this weekend" is both days in a note.
  // Break: "this weekend" read as Saturday only, or a month alone shown as sure.
  it("marks vague words as a guess", () => {
    expect(lineDate("this weekend", MON)).toEqual({ startsOn: "2026-12-26", endsOn: "2026-12-27", span: "days", sure: false });
    expect(lineDate("March", SUN)).toEqual({ startsOn: "2027-03-01", endsOn: "2027-03-31", span: "month", sure: false });
    expect(lineDate("in 3 weeks", SUN)).toEqual({ startsOn: "2027-01-04", endsOn: "2027-01-10", span: "week", sure: false });
    expect(lineDate("sometime next month", SUN)).toEqual({ startsOn: "2027-01-01", endsOn: "2027-01-31", span: "month", sure: false });
    expect(lineDate("in 2 months", SUN)).toEqual({ startsOn: "2027-02-01", endsOn: "2027-02-28", span: "month", sure: false });
  });

  // A past marker: "last Friday" is a day gone by, known as past instead of as no date. Break: read as no date, or as
  // the coming Friday.
  it("reads a day gone by", () => {
    expect(lineDate("last Friday", SUN)).toEqual(day("2026-12-18"));
    expect(lineDate("yesterday", SUN)).toEqual(day("2026-12-19"));
  });

  // The written day is already the line's day. Break: "today" gives every line written today a chip.
  it("gives no date for today or words that aren't a date", () => {
    expect(["today", "tonight", "lemon pasta", "since last year", "Feb 30", ""].map((w) => lineDate(w, SUN))).toEqual(Array(6).fill(null));
  });
});

describe("datesIn", () => {
  const found = (text: string, writtenOn = SUN) => datesIn(text, writtenOn).map((d) => [d.words, d.startsOn, d.sure]);

  // The spec's worked example, written Sun Dec 20. Break: a date missed in a sentence, or one found in the pasta line.
  it("finds the dates in the spec's example lines", () => {
    expect(found("Priya got the Figma job, starts Jan 4")).toEqual([["Jan 4", "2027-01-04", true]]);
    expect(found("Her sister Lena visits at Christmas")).toEqual([["at Christmas", "2026-12-25", true]]);
    expect(found("I'm away Jan 3 to 10")).toEqual([["Jan 3 to 10", "2027-01-03", true]]);
    expect(found("Noah has knee surgery Tuesday")).toEqual([["Tuesday", "2026-12-22", true]]);
    expect(found("Also need to try that lemon pasta recipe")).toEqual([]);
    expect(found("She's been vegetarian since last year")).toEqual([]);
  });

  // Up to 2 dates a line, in the order the words come; a third is left off. Break: only the first found, or a third kept.
  it("finds up to 2 dates in order", () => {
    expect(found("moving on Saturday, her sister is in town sometime next month")).toEqual([
      ["on Saturday", "2026-12-26", true],
      ["sometime next month", "2027-01-01", false],
    ]);
    expect(found("Friday, Saturday and Sunday")).toEqual([
      ["Friday", "2026-12-25", true],
      ["Saturday", "2026-12-26", true],
    ]);
  });

  // Everyday words that are also day words stay words. Break: "This may take a while" dated May, June the friend
  // read as the month, "I sat down" as Saturday, or "the 3rd time" as a day.
  it("leaves names and everyday words alone", () => {
    const words = ["This may take a while", "June said hi", "I sat down with Sam", "the 3rd time I called", "Mary is in town", "a weekend away"];
    expect(words.flatMap((text) => found(text))).toEqual([]);
    expect(found("dinner on sat")).toEqual([["on sat", "2026-12-26", true]]);
    expect(found("Noah's interview next week", TUE_DEC_1)).toEqual([["next week", "2026-12-07", false]]);
  });
});
