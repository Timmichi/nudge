import fc from "fast-check";
import { describe, expect, it } from "vitest";
import { todayFor } from "./day.js";
import { datesBetween, movedWithTime, nextDate, previewLine, repeatWords, type Repeat } from "./repeats.js";
import { addDays } from "./today.js";

// specs/016-repeats, "Dates, time zones and daylight saving" and "Acceptance criteria". Expected dates are read off a
// calendar: Dec 22 2026 is a Tuesday.
const from = (startsOn: string, endsOn: string | null = null) => ({ startsOn, endsOn });
const weekly = (startsOn: string, weekdays: number[], interval: 1 | 2 = 1): Repeat => ({ every: "week", interval, weekdays, ...from(startsOn) });

describe("the dates a repeat names", () => {
  // Break: a day skipped or named twice at the end of a month or year.
  it("is each day for Every day", () => {
    const daily: Repeat = { every: "day", ...from("2026-12-30") };
    expect(datesBetween(daily, "2026-12-28", "2027-01-02")).toEqual(["2026-12-30", "2026-12-31", "2027-01-01", "2027-01-02"]);
  });

  // Break: weekdays counted from Monday as 0, or the weekend let in.
  it("is the days of the week you picked", () => {
    expect(datesBetween(weekly("2026-12-22", [2]), "2026-12-22", "2027-01-05")).toEqual(["2026-12-22", "2026-12-29", "2027-01-05"]);
    expect(datesBetween(weekly("2026-12-23", [1, 3, 5]), "2026-12-20", "2026-12-30")).toEqual(["2026-12-23", "2026-12-25", "2026-12-28", "2026-12-30"]);
    expect(datesBetween(weekly("2026-12-24", [1, 2, 3, 4, 5]), "2026-12-24", "2026-12-29")).toEqual(["2026-12-24", "2026-12-25", "2026-12-28", "2026-12-29"]);
  });

  // Break: every 2 weeks counted from the day it's asked on, or from the day it was set instead of its first date.
  it("counts every 2 weeks from the first date", () => {
    const twoWeeks = weekly("2026-12-22", [2], 2);
    expect(datesBetween(twoWeeks, "2026-12-22", "2027-01-20")).toEqual(["2026-12-22", "2027-01-05", "2027-01-19"]);
    expect(datesBetween(twoWeeks, "2026-12-29", "2027-01-12")).toEqual(["2027-01-05"]);
    // Set on Friday Dec 25 for Tuesdays: the first is Dec 29, then Jan 12.
    expect(datesBetween(weekly("2026-12-25", [2], 2), "2026-12-25", "2027-01-15")).toEqual(["2026-12-29", "2027-01-12"]);
  });

  // Break: a short month skipped, its last day named twice, or Feb 29 missed (Tim, 2026-12-23: the last day).
  it("puts the 31st on the last day of shorter months", () => {
    const the31st: Repeat = { every: "month", monthDay: 31, ...from("2027-01-31") };
    expect(datesBetween(the31st, "2027-01-01", "2027-05-31")).toEqual(["2027-01-31", "2027-02-28", "2027-03-31", "2027-04-30", "2027-05-31"]);
    expect(datesBetween(the31st, "2028-02-01", "2028-03-30")).toEqual(["2028-02-29"]);
    const the29th: Repeat = { every: "month", monthDay: 29, ...from("2027-02-01") };
    expect(datesBetween(the29th, "2027-02-01", "2027-03-31")).toEqual(["2027-02-28", "2027-03-29"]);
  });

  // Break: the end date left out, or one made after it.
  it("stops on its end date", () => {
    const ends: Repeat = { every: "week", interval: 1, weekdays: [2], ...from("2026-12-22", "2027-01-05") };
    expect(datesBetween(ends, "2026-12-22", "2027-02-01")).toEqual(["2026-12-22", "2026-12-29", "2027-01-05"]);
    expect(nextDate(ends, "2027-01-05")).toBe("2027-01-05");
    expect(nextDate(ends, "2027-01-06")).toBeNull();
  });

  // Break: a count with no end, which stops the server for everyone: the day after Dec 31 9999 isn't written YYYY-MM-DD
  // and sorts before it. The API takes no repeat from 9999 on (modules/regulars/shape.ts), so none names a day there.
  it("ends its count before the year 9999", () => {
    expect(datesBetween({ every: "day", ...from("2026-12-22") }, "9998-12-30", "9999-12-31")).toEqual(["9998-12-30", "9998-12-31"]);
  });

  // Break: the next one not found across the longest gap, or one from before it starts.
  it("finds the next date", () => {
    expect(nextDate({ every: "month", monthDay: 31, ...from("2027-01-01") }, "2027-07-31")).toBe("2027-07-31");
    expect(nextDate({ every: "month", monthDay: 1, ...from("2027-01-01") }, "2027-01-02")).toBe("2027-02-01");
    expect(nextDate(weekly("2026-12-22", [2], 2), "2026-12-23")).toBe("2027-01-05");
    expect(nextDate(weekly("2026-12-25", [2], 2), "2026-12-01")).toBe("2026-12-29");
  });

  // The day ends at 3 AM (rules/day.ts), so at 1 AM on Wednesday Tuesday's is still today's. New York's clocks go
  // forward on Sunday Mar 14 2027. Break: a date lost or doubled over that night.
  it("keeps one a day over a clock change and until 3 AM", () => {
    const daily: Repeat = { every: "day", ...from("2027-03-01") };
    const newYork = { timeZone: "America/New_York" };
    const todays = ["2027-03-13T17:00:00Z", "2027-03-14T06:30:00Z", "2027-03-14T07:00:00Z", "2027-03-15T06:59:00Z", "2027-03-15T07:00:00Z"].map(
      (moment) => nextDate(daily, todayFor(newYork, new Date(moment)).date),
    );
    expect(todays).toEqual(["2027-03-13", "2027-03-13", "2027-03-14", "2027-03-14", "2027-03-15"]);
  });

  // Break: a date made twice, or missed, where one night's run ends and the next begins.
  it("names the same dates however the days are split", () => {
    const day = fc.integer({ min: 0, max: 800 }).map((n) => addDays("2026-12-01", n));
    const when = fc.record({ startsOn: day, endsOn: fc.option(day) });
    const repeat: fc.Arbitrary<Repeat> = fc.oneof(
      when.map((w): Repeat => ({ every: "day", ...w })),
      fc.tuple(when, fc.constantFrom<1 | 2>(1, 2), fc.uniqueArray(fc.integer({ min: 0, max: 6 }), { minLength: 1 })).map(([w, interval, weekdays]): Repeat => ({ every: "week", interval, weekdays, ...w })),
      fc.tuple(when, fc.integer({ min: 1, max: 31 })).map(([w, monthDay]): Repeat => ({ every: "month", monthDay, ...w })),
    );
    fc.assert(
      fc.property(repeat, day, fc.nat(60), fc.nat(60), (rule, start, a, b) => {
        const split = addDays(start, a);
        const end = addDays(split, b);
        const whole = datesBetween(rule, start, end);
        expect([...datesBetween(rule, start, split), ...datesBetween(rule, addDays(split, 1), end)]).toEqual(whole);
        for (const date of whole) expect(date >= rule.startsOn && (rule.endsOn === null || date <= rule.endsOn)).toBe(true);
      }),
    );
  });
});

// Break: words that name other days than the ones it makes.
it("says a repeat in words", () => {
  const words = (repeat: Repeat): string => repeatWords(repeat);
  expect(words({ every: "day", ...from("2026-12-22") })).toBe("Every day");
  expect(words(weekly("2026-12-22", [5, 4, 3, 2, 1]))).toBe("Weekdays");
  expect(words(weekly("2026-12-22", [2]))).toBe("Every Tue");
  expect(words(weekly("2026-12-22", [5, 1, 3]))).toBe("Mon, Wed, Fri");
  expect(words(weekly("2026-12-22", [0, 6]))).toBe("Sat, Sun");
  expect(words(weekly("2026-12-22", [2], 2))).toBe("Every 2 weeks on Tue");
  const monthly = (monthDay: number): string => words({ every: "month", monthDay, ...from("2026-12-22") });
  expect([1, 2, 3, 11, 12, 13, 21, 22, 31].map(monthly)).toEqual(
    ["1st", "2nd", "3rd", "11th", "12th", "13th", "21st", "22nd", "31st"].map((day) => `Every month on the ${day}`),
  );
});

// The tray's footer: the spec's own line first. Break: days or times that differ from what is saved, or "Pings" with none.
it("says when a repeat pings and starts", () => {
  const line = (repeat: Repeat, times: string[], first: string): string => previewLine(repeat, times, first);
  expect(line(weekly("2026-12-22", [5, 1, 3]), ["09:00"], "2026-12-23")).toBe("Pings at 9 AM on Mon, Wed and Fri, starting Wed, Dec 23.");
  expect(line({ every: "day", ...from("2026-12-22") }, ["18:30", "09:00"], "2026-12-22")).toBe("Pings at 9 AM and 6:30 PM every day, starting Tue, Dec 22.");
  expect(line(weekly("2026-12-22", [1, 2, 3, 4, 5]), ["09:00"], "2026-12-23")).toBe("Pings at 9 AM on weekdays, starting Wed, Dec 23.");
  expect(line(weekly("2026-12-22", [2]), ["09:00"], "2026-12-29")).toBe("Pings at 9 AM every Tue, starting Tue, Dec 29.");
  expect(line(weekly("2026-12-22", [2, 4], 2), [], "2026-12-22")).toBe("Repeats every 2 weeks on Tue and Thu, starting Tue, Dec 22.");
  expect(line({ every: "month", monthDay: 31, ...from("2026-12-22") }, [], "2026-12-31")).toBe("Repeats every month on the 31st, starting Thu, Dec 31.");
});

describe("a promise's own pings when its time changes", () => {
  // The day ends at 3 AM, so 1:30 AM after a late Monday is still Monday's. Break: that one counted as Tuesday's, or
  // one more than 7 days before, which no repeat can have.
  it("moves them by as much, past midnight too", () => {
    const moved = (time: string, to: string, daysBefore: number, ping: string) => movedWithTime({ time, on: true, pings: [{ daysBefore, time: ping }] }, to);
    expect(moved("22:00", "02:30", 1, "21:00")).toEqual([{ daysBefore: 1, time: "01:30" }]);
    expect(moved("02:30", "22:00", 0, "01:30")).toEqual([{ daysBefore: 0, time: "21:00" }]);
    expect(moved("18:00", "08:00", 7, "09:00")).toEqual([{ daysBefore: 7, time: "23:00" }]);
  });
});
