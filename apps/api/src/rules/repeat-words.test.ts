import fc from "fast-check";
import { describe, expect, it } from "vitest";
import { daysNamed, repeatFor, repeatSaid, saysRepeat } from "./repeat-words.js";
import { nextDate, repeatWords, type Repeat } from "./repeats.js";

// specs/016-repeats, "Tell Nudge", and plan.md's list of words. Dec 24 2026 is a Thursday. Expected dates are read off
// a calendar.
const TODAY = "2026-12-24";
const read = (said: string, cardDay: string | null = null) => repeatFor(said, TODAY, cardDay);
const daily = { every: "day", startsOn: TODAY, endsOn: null };
const weekly = (weekdays: number[], interval = 1) => ({ every: "week", interval, weekdays, startsOn: TODAY, endsOn: null });
const monthly = (monthDay: number) => ({ every: "month", monthDay, startsOn: TODAY, endsOn: null });

describe("the repeat some words mean", () => {
  // Break: a common way to say it isn't read, so the card asks what you already said.
  it.each([
    ["every day", daily],
    ["everyday", daily],
    ["Daily", daily],
    ["each day", daily],
    ["once a day", daily],
    ["every night", daily],
    ["every midday", daily],
    ["weekdays", weekly([1, 2, 3, 4, 5])],
    ["every weekday", weekly([1, 2, 3, 4, 5])],
    ["Monday to Friday", weekly([1, 2, 3, 4, 5])],
    ["mon-fri", weekly([1, 2, 3, 4, 5])],
    ["every Tuesday", weekly([2])],
    ["tuesdays", weekly([2])],
    ["on Tuesdays", weekly([2])],
    ["every wensday", weekly([3])],
    ["every Tuesday night", weekly([2])],
    ["Tuesday nights", weekly([2])],
    ["every Tuesday and Thursday", weekly([2, 4])],
    ["Mon, Wed, Fri", weekly([1, 3, 5])],
    ["every mon/wed/fri", weekly([1, 3, 5])],
    ["every other Tuesday", weekly([2], 2)],
    ["every 2 weeks on Tuesday", weekly([2], 2)],
    ["weekly on Sundays", weekly([0])],
    ["on the 21st of every month", monthly(21)],
    ["the 1st of the month", monthly(1)],
    ["every month on the 22nd", monthly(22)],
    ["the last day of every month", monthly(31)],
  ])("reads %s", (said, repeat) => {
    expect(read(said)).toEqual(repeat);
  });

  // Break: "every week" counted from the wrong day: the card's own day says which, and today when it has none.
  it("takes the day of the week or month from the card's day when the words don't say", () => {
    expect(read("every week")).toEqual(weekly([4]));
    expect(read("every other week")).toEqual(weekly([4], 2));
    expect(read("every two weeks", "2026-12-29")).toEqual({ ...weekly([2], 2), startsOn: "2026-12-29" });
    expect(read("monthly", "2027-01-05")).toEqual({ ...monthly(5), startsOn: "2027-01-05" });
  });

  // Break: one date too many ("for 4 weeks" is 4 Tuesdays: Dec 29, Jan 5, 12 and 19), counted from today instead of the
  // first date, or the end left out.
  it("reads when it ends", () => {
    expect(read("every day until Dec 31")).toEqual({ ...daily, endsOn: "2026-12-31" });
    expect(read("every day through Friday")).toEqual({ ...daily, endsOn: "2026-12-25" });
    expect(read("every weekday through Jan 8")).toEqual({ ...weekly([1, 2, 3, 4, 5]), endsOn: "2027-01-08" });
    expect(read("every Tuesday through Jan 26")).toEqual({ ...weekly([2]), endsOn: "2027-01-26" });
    expect(read("every Tuesday for 4 weeks")).toEqual({ ...weekly([2]), endsOn: "2027-01-25" });
    expect(read("every day for the next two weeks")).toEqual({ ...daily, endsOn: "2027-01-06" });
    expect(read("every month on the 31st for 2 months")).toEqual({ ...monthly(31), endsOn: "2027-02-27" });
  });

  // Break: a repeat with a single date. "Until Thursday" said on a Thursday means the next one, or a slip.
  it.each(["every day until Thursday", "every day through Thursday", "every Tuesday until Jan 2", "every day for 1 day"])(
    "leaves %j, which has one date, for the card to ask",
    (said) => {
      expect(read(said)).toBeNull();
    },
  );

  // Break: words it can't be sure of turned into a repeat, so the card picks instead of asking.
  it.each([
    "Tuesday", "next Tuesday", "every other day", "every other weekday", "every 3 weeks", "every 2 months", "every weekend",
    "twice a week", "every first Tuesday", "every day except Sunday", "the 1st and 15th of every month",
    "on the 32nd of every month", "every day 10 times", "every day until March", "every day until Feb 30",
    "every Tuesday until Dec 28", "every Thursday through Saturday", "every Thursday night through Saturday",
    "every thursdy through Saturday", "every Thursday, through Saturday", "every fortnight", "every payday",
    "every day for a while", "every constructor", "every", "",
  ])("leaves %j for the card to ask", (said) => {
    expect(read(said)).toBeNull();
  });

  // Break: "starting Monday" is dropped, or read as part of the days, so the repeat starts on the wrong date.
  it.each([
    ["every day starting Monday", { ...daily, startsOn: "2026-12-28" }],
    ["every Tuesday from Jan 5", { ...weekly([2]), startsOn: "2027-01-05" }],
    ["every other Friday beginning on Jan 8", { ...weekly([5], 2), startsOn: "2027-01-08" }],
    ["every day starting tomorrow for 2 weeks", { ...daily, startsOn: "2026-12-25", endsOn: "2027-01-07" }],
    ["every day for 2 weeks starting tomorrow", { ...daily, startsOn: "2026-12-25", endsOn: "2027-01-07" }],
    ["every day from now on", daily],
    ["every day starting next week", null],
    ["every day starting in March", null],
  ])("starts %s where it says", (said, repeat) => {
    expect(read(said, "2026-12-26")).toEqual(repeat === null ? null : said.includes("now on") ? { ...repeat, startsOn: "2026-12-26" } : repeat);
  });

  // Break: "every weekend" is taken for one Saturday, or "Tuesday night" for every one.
  it.each(["every weekend", "every second Tuesday", "daily", "once a week", "tuesdays", "Tuesday nights", "Mon to Fri", "every 3 weeks"])("hears that %s repeats", (said) => {
    expect(saysRepeat(said)).toBe(true);
  });
  // Break: words for more than one day a week count as one day, and the card never asks "Repeats?".
  it.each(["twice a week", "two times a week", "3 times a month", "3x a week", "twice per week", "Tuesday and Thursday", "mon wed fri", "Mon, Wed and Fri nights"])("hears that %s repeats too", (said) => {
    expect(saysRepeat(said)).toBe(true);
  });
  it.each(["Tuesday", "Tuesday night", "Tuesday or Thursday", "Tuesday Tuesday", "twice", "next Friday", "tonight", "the 22nd", "the last day of the month", "2026-12-24"])("hears one day in %s", (said) => {
    expect(saysRepeat(said)).toBe(false);
  });

  // Break: "move Saturday and Sunday" is taken for every weekend, or "Tuesdays and Thursdays" for two days once.
  it("tells days named alone from days that repeat", () => {
    expect(daysNamed("Saturday and Sunday")).toEqual(["saturday", "sunday"]);
    expect(daysNamed("Tuesday/Thursday")).toEqual(["tuesday", "thursday"]);
    expect(daysNamed("Mon, Wed and Fri morning")).toEqual(["mon morning", "wed morning", "fri morning"]);
    for (const said of ["Tuesdays and Thursdays", "every Tuesday and Thursday", "Tuesday and Thursday nights", "Mon to Fri", "Tuesday", "Tuesday Tuesday", "Tuesday or Thursday", ""]) {
      expect(daysNamed(said)).toBeNull();
    }
  });

  // Said at 3 PM: today's 9 AM has gone by. Break: "for 2 weeks" ends a day early, counted from today.
  it("counts two weeks from the first date made", () => {
    expect(repeatFor("every day starting today for 2 weeks", TODAY, null, "2026-12-25")).toEqual({ ...daily, startsOn: "2026-12-25", endsOn: "2027-01-07" });
  });

  // Break: the app's own words for a repeat, on a card or a row, mean another repeat to the chat.
  it("reads back the words the app shows", () => {
    const start = { startsOn: TODAY, endsOn: null };
    const week = fc.record({
      interval: fc.constantFrom<1 | 2>(1, 2),
      weekdays: fc.uniqueArray(fc.integer({ min: 0, max: 6 }), { minLength: 1, maxLength: 6 }).map((days) => days.sort((a, b) => a - b)),
    });
    const repeats = fc.oneof(
      fc.constant<Repeat>({ every: "day", ...start }),
      week.map((picked): Repeat => ({ every: "week", ...picked, ...start })),
      fc.integer({ min: 1, max: 31 }).map((monthDay): Repeat => ({ every: "month", monthDay, ...start })),
    );
    fc.assert(fc.property(repeats, (repeat) => {
      expect(read(repeatWords(repeat))).toEqual(repeat);
    }));
    // And the words an open card goes back to the model in, with its first date and its end.
    fc.assert(fc.property(repeats, fc.boolean(), (repeat, ends) => {
      const startsOn = nextDate(repeat, TODAY) ?? TODAY;
      const open = { ...repeat, startsOn, endsOn: ends ? "2027-06-30" : null };
      expect(saysRepeat(repeatSaid(open, TODAY))).toBe(true);
      expect(read(repeatSaid(open, TODAY))).toEqual(open);
    }));
  });
});
