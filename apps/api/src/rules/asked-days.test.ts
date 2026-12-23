import { describe, expect, it } from "vitest";
import { askedDays, type Toward } from "./asked-days.js";

// The days a question asks about (specs/010-nudge-agent/tools.md, `when`), on Tue, Dec 22, 2026.
const read = (said: string, toward: Toward = "past") => {
  const range = askedDays(said, "2026-12-22", toward);
  return range === null ? null : `${range.from} ${range.to}`;
};

describe("askedDays", () => {
  // Break: read ahead, as a note line's date is, so "in November" looks at a month that hasn't come.
  it.each([
    ["in November", "2026-11-01 2026-11-30"],
    ["last November", "2026-11-01 2026-11-30"],
    ["November 2025", "2025-11-01 2025-11-30"],
    ["in March", "2026-03-01 2026-03-31"],
    ["Dec 5", "2026-12-05 2026-12-05"],
    ["Nov 3, 2025", "2025-11-03 2025-11-03"],
    ["2026-11-03", "2026-11-03 2026-11-03"],
    ["on Friday", "2026-12-18 2026-12-18"],
    ["last Friday", "2026-12-18 2026-12-18"],
    ["last Christmas", "2025-12-25 2025-12-25"],
    ["last week", "2026-12-14 2026-12-20"],
    ["last month", "2026-11-01 2026-11-30"],
    ["Dec 1 to Dec 5", "2026-12-01 2026-12-05"],
    ["between Dec 1 and Dec 5", "2026-12-01 2026-12-05"],
  ])("reads %s as the latest gone by", (said, days) => {
    expect(read(said)).toBe(days);
  });

  // Break: everyday words for now read as no day at all.
  it.each([
    ["today?", "2026-12-22 2026-12-22"],
    ["for today", "2026-12-22 2026-12-22"],
    ["this morning", "2026-12-22 2026-12-22"],
    ["last night", "2026-12-21 2026-12-21"],
    ["this year", "2026-01-01 2026-12-31"],
    ["in 2025", "2025-01-01 2025-12-31"],
    ["in the last 30 days", "2026-11-23 2026-12-22"],
    ["the past week", "2026-12-16 2026-12-22"],
    ["last 3 months", "2026-09-23 2026-12-22"],
    ["3 days ago", "2026-12-19 2026-12-19"],
    ["2 weeks ago", "2026-12-07 2026-12-13"],
    ["a month ago", "2026-11-01 2026-11-30"],
    ["since September", "2026-09-01 2026-12-22"],
    ["since last Friday", "2026-12-18 2026-12-22"],
    ["from September until now", "2026-09-01 2026-12-22"],
    ["before November", "2020-01-01 2026-10-31"],
    ["after Dec 5", "2026-12-06 2026-12-22"],
  ])("reads %s", (said, days) => {
    expect(read(said)).toBe(days);
  });

  // Break: a plan to come read as last week's, or "by Friday" as Friday alone.
  it.each([
    ["Friday", "2026-12-25 2026-12-25"],
    ["this weekend", "2026-12-26 2026-12-27"],
    ["Sunday", "2026-12-27 2026-12-27"],
    ["tomorrow night", "2026-12-23 2026-12-23"],
    ["in January", "2027-01-01 2027-01-31"],
    ["in November", "2026-11-01 2026-11-30"],
    ["Dec 5", "2026-12-05 2026-12-05"],
    ["next 2 weeks", "2026-12-22 2027-01-04"],
    ["in 2 weeks", "2027-01-04 2027-01-10"],
    ["the rest of the week", "2026-12-22 2026-12-27"],
    ["by Friday", "2026-12-22 2026-12-25"],
    ["until Christmas", "2026-12-22 2026-12-25"],
    ["before Friday", "2026-12-22 2026-12-24"],
    ["from Friday to Sunday", "2026-12-25 2026-12-27"],
  ])("reads %s on your own days as the nearest", (said, days) => {
    expect(read(said, "nearest")).toBe(days);
  });

  // Break: words said to be ahead read as gone by.
  it("keeps next and tomorrow ahead when looking back", () => {
    expect(read("next January")).toBe("2027-01-01 2027-01-31");
    expect(read("tomorrow")).toBe("2026-12-23 2026-12-23");
    expect(read("this Friday")).toBe("2026-12-25 2026-12-25");
  });

  // Break: a guess for words that name no days, or a day with no end.
  it.each(["around the holidays", "a while back", "from Friday", "since next week", "Feb 30", "the last zillion days"])("can't read %s", (said) => {
    expect(read(said, "nearest")).toBeNull();
  });

  // Break: a count so large that the day's year is below 1 or above 9999, which the database refuses.
  it.each(["the last 9999 years", "last 3000 years", "next 9999 years", "9999 years ago", "2026 years ago", "since 9999 years ago", "the last 9999 months"])(
    "can't read %s",
    (said) => {
      expect(read(said)).toBeNull();
      expect(read(said, "nearest")).toBeNull();
    },
  );
  it("reads a long count that is still a real day", () => {
    expect(read("the last 100 years")).toBe("1926-12-23 2026-12-22");
    expect(read("the last 5000 days")).toBe("2013-04-15 2026-12-22");
  });
});
