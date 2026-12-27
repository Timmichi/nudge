import { describe, expect, it } from "vitest";
import { timingAfter, type Timing, type TimingChange } from "./part-of-day.js";

// specs/012-reminders, "Smaller rules": a time and a part of the day replace each other, and an app from before parts
// never wipes one it doesn't know about. Break: an Evening promise that can't be given a time, or that loses its evening
// when an older app changes something else.
describe("a promise's time of day after a change", () => {
  const evening: Timing = { time: null, partOfDay: "evening" };
  const at7: Timing = { time: "19:00", partOfDay: null };
  const neither: Timing = { time: null, partOfDay: null };
  it.each([
    ["a time takes the evening's place", evening, { time: "19:00" }, at7],
    ["an evening takes the time's place", at7, { partOfDay: "evening" }, evening],
    ["another part takes the evening's place", evening, { partOfDay: "morning" }, { time: null, partOfDay: "morning" }],
    ["an older app saying no time leaves the evening", evening, { time: null }, evening],
    ["nothing said leaves the evening", evening, {}, evening],
    ["nothing said leaves the time", at7, {}, at7],
    ["the evening taken off", evening, { partOfDay: null }, neither],
    ["the time taken off", at7, { time: null }, neither],
    ["no part said about a time leaves the time", at7, { partOfDay: null }, at7],
  ] as [string, Timing, TimingChange, Timing][])("%s", (_case, before, sent, after) => {
    expect(timingAfter(before, sent)).toEqual(after);
  });
});
