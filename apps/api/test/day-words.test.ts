import { describe, expect, it } from "vitest";
import { dayFor, pingBefore, pingDayFor } from "../src/rules/day-words.js";

// Wednesday Dec 16 2026, the day Tim's "on Friday" came back as Friday Dec 25.
const WED = "2026-12-16";

describe("dayFor", () => {
  // evals.md, Tim's answers of 2026-12-17: "Friday" and "this Friday" are 2 days away on a Wednesday, "next Friday" 9
  // (question 4): the Friday of next week, weeks starting Monday, so said on a Saturday it's 6 days away. Break:
  // "Friday" read as the week after, "next" ignored, or "next" counted from the nearest one.
  it("reads weekdays as the nearest one, and next as the one after", () => {
    expect(["Friday", "fri", "this Friday", "on Friday", "Friday night"].map((w) => dayFor(w, WED))).toEqual(Array(5).fill("2026-12-18"));
    expect(dayFor("next Friday", WED)).toBe("2026-12-25");
    expect(dayFor("Wednesday", WED)).toBe(WED);
    expect(dayFor("next wed", WED)).toBe("2026-12-23");
    expect(dayFor("Tuesday", WED)).toBe("2026-12-22");
    expect(dayFor("next Friday", "2026-12-19")).toBe("2026-12-25");
    expect(dayFor("next Monday", "2026-12-20")).toBe("2026-12-21");
    // As people type them, typos the model copied included.
    expect(["nxt Friday", "Friday next week", "friday of next week"].map((w) => dayFor(w, WED))).toEqual(Array(3).fill("2026-12-25"));
  });

  // Questions 2 and 3: "tonight" is today and "tomorrow night" tomorrow, with no time; "this weekend" is Saturday.
  // Break: tonight as tomorrow, or the weekend as Sunday.
  it("reads tonight, tomorrow and the weekend", () => {
    expect(dayFor("tonight", WED)).toBe(WED);
    expect(dayFor("today", WED)).toBe(WED);
    expect(dayFor("tomorrow night", WED)).toBe("2026-12-17");
    expect(dayFor("this weekend", WED)).toBe("2026-12-19");
    expect(["this wknd", "the weekend", "weekend"].map((w) => dayFor(w, WED))).toEqual(Array(3).fill("2026-12-19"));
    expect(dayFor("next weekend", WED)).toBe("2026-12-26");
    // On a Sunday the weekend is today, and the next one starts in 6 days.
    expect(dayFor("this weekend", "2026-12-20")).toBe("2026-12-20");
    expect(dayFor("next weekend", "2026-12-20")).toBe("2026-12-26");
  });

  // "in 4 months" for news; a date as written; anything else asks. Break: a month past its end, or a guess.
  it("counts days, weeks and months, and takes dates as written", () => {
    expect(dayFor("in 2 weeks", WED)).toBe("2026-12-30");
    expect(dayFor("in four months", WED)).toBe("2027-04-16");
    expect(dayFor("in a month", "2027-01-31")).toBe("2027-02-28");
    expect(dayFor("2026-12-24", WED)).toBe("2026-12-24");
    // From /code-review of #564: a written date that has passed (a wrong year copied) or is past ten years is no day,
    // so the card asks instead of the promise being dropped.
    expect(["2026-01-05", "0000-01-01", "9999-12-31"].map((w) => dayFor(w, WED))).toEqual([null, null, null]);
    expect(["sometime", "soon", "2026-02-30", "2031-07-32", ""].map((w) => dayFor(w, WED))).toEqual([null, null, null, null, null]);
    // From /code-review: a word that's an object's own property, or a count past ten years, is no day (never a crash).
    expect(["constructor", "in constructor days", "in 100000000 days", "in 9999 weeks"].map((w) => dayFor(w, WED))).toEqual([null, null, null, null]);
    // A day of the month is the next one to come (evals "and-ana": "Ana's birthday on the 3rd", said Dec 17).
    expect(["the 3rd", "on the 3rd", "17th", "the 31st", "the 32nd"].map((w) => dayFor(w, WED))).toEqual([
      "2027-01-03",
      "2027-01-03",
      "2026-12-17",
      "2026-12-31",
      null,
    ]);
    expect(dayFor("the 31st", "2027-02-01")).toBe("2027-03-31");
    // A month alone is the next 1st of it; the month we're in is today.
    expect([dayFor("in March", WED), dayFor("march", WED), dayFor("in December", WED), dayFor("in Jan", "2026-11-02")]).toEqual([
      "2027-03-01",
      "2027-03-01",
      WED,
      "2027-01-01",
    ]);
  });
});

describe("pingBefore", () => {
  const ZONE = "America/Los_Angeles";
  // Wednesday Dec 16 2026, noon in Los Angeles.
  const NOON = new Date("2026-12-16T20:00:00Z");
  // "Remind me an hour before" a dinner at 7 is 6 PM that day (evals.md, "Add a reminder"). Break: the model's own time
  // kept (it wrote 9 AM), or a time past midnight on the wrong day.
  it("counts a ping back from the plan's time", () => {
    expect(pingBefore("an hour before", "2026-12-18", "19:00", ZONE, NOON)).toEqual({ day: "2026-12-18", time: "18:00" });
    expect(pingBefore("30 minutes before", "2026-12-18", "19:00", ZONE, NOON)).toEqual({ day: "2026-12-18", time: "18:30" });
    // As people type them (evals edit-ping-add.2, "reminder 1h before"). Break: "1h" read as no ping.
    expect(["1h before", "1hr before", "1 hr before", "60 mins before", "60m before"].map((w) => pingBefore(w, "2026-12-18", "19:00", ZONE, NOON))).toEqual(
      Array(5).fill({ day: "2026-12-18", time: "18:00" }),
    );
    expect([pingBefore("an hour before", "2026-12-18", null, ZONE, NOON), pingBefore("the day before", "2026-12-18", "19:00", ZONE, NOON)]).toEqual([
      null,
      null,
    ]);
  });

  // From /code-review of #564. A plan at 1 AM on its Nudge day Friday is 1 AM Saturday on the calendar
  // (rules/reminders.ts), so 2 hours before is Friday 11 PM. Break: Thursday 11 PM, a day early.
  it("counts back from the plan's real moment, past midnight and across a clock change", () => {
    expect(pingBefore("2 hours before", "2026-12-18", "01:00", ZONE, NOON)).toEqual({ day: "2026-12-18", time: "23:00" });
    // The night the clocks go forward (Mar 14 2027, 2 AM skipped): an hour before 3:30 AM is 1:30 AM. Break: 2:30.
    expect(pingBefore("an hour before", "2027-03-14", "03:30", ZONE, NOON)).toEqual({ day: "2027-03-14", time: "01:30" });
  });

  // From /code-review of #564: a ping whose moment has passed. As a promise made by hand (defaultPromisePings): at the
  // plan's time if that's still to come, else none. Break: 6 PM returned at 6:40 PM, a ping that never rings.
  it("never gives a ping that has passed", () => {
    const at1840 = new Date("2026-12-17T02:40:00Z");
    expect(pingBefore("an hour before", WED, "19:00", ZONE, at1840)).toEqual({ day: WED, time: "19:00" });
    expect(pingBefore("an hour before", WED, "18:00", ZONE, at1840)).toBeNull();
  });

  // From /code-review of #564: a day or time that isn't one ("7pm", "Friday") is no ping, never a crash.
  it("gives no ping for a day or time it can't read", () => {
    expect([pingBefore("an hour before", "2026-12-18", "7pm", ZONE, NOON), pingBefore("an hour before", "Friday", "19:00", ZONE, NOON)]).toEqual([
      null,
      null,
    ]);
    expect(pingDayFor("the day before", WED, "Friday")).toBeNull();
  });
});

describe("pingDayFor", () => {
  // "remind me the day before", "a week before": counted from the card's day. Break: counted from today.
  it("counts a ping from the card's own day", () => {
    expect(pingDayFor("the day before", WED, "2026-12-25")).toBe("2026-12-24");
    expect(pingDayFor("a week before", WED, "2026-12-25")).toBe("2026-12-18");
    expect(pingDayFor("that day", WED, "2026-12-25")).toBe("2026-12-25");
    expect(pingDayFor("the day before", WED, null)).toBeNull();
    expect(pingDayFor("Thursday", WED, "2026-12-25")).toBe("2026-12-17");
    // As people say them (from /code-review).
    expect(["the night before", "2 days before", "two days before", "the morning of"].map((w) => pingDayFor(w, WED, "2026-12-25"))).toEqual([
      "2026-12-24",
      "2026-12-23",
      "2026-12-23",
      "2026-12-25",
    ]);
  });

  // From /code-review of #564: counted back past today, a ping is today, as a reminder made by hand is
  // (defaultReminderPings: a week before, or today when that is sooner). Break: Dec 11, a ping that never rings.
  it("counts back no further than today", () => {
    expect(["a week before", "2 days before", "the day before"].map((w) => pingDayFor(w, WED, "2026-12-17"))).toEqual([WED, WED, WED]);
  });
});
