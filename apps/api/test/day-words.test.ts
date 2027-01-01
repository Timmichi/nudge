import { describe, expect, it } from "vitest";
import { agreedDay, agreedTime, dayFor, dayGuessed, inComingYear, miscounted, monthFirstIfThisMonth, movedBy, pingBefore, pingDayFor, timeGuessed } from "../src/rules/day-words.js";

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

  // Evals promise-for.2 (2026-12-20): "Bring Sam soup tomorow" lost its day once, when the model copied the typo. A
  // word a letter or two off one day word, and closer to it than to any other, is that word; a known word or a short
  // one is never changed. Break: "tomorow" read as no day, or "munday" (as near Sunday as Monday) taken as either.
  it("reads day words with a typo", () => {
    expect(["tomorow", "tommorow", "tommorrow", "tmrw", "tmr", "tomorow night"].map((w) => dayFor(w, WED))).toEqual(Array(6).fill("2026-12-17"));
    expect(["fridy", "firday", "next fridy", "thurday", "wensday", "satuday", "mondy", "teusday", "sundy"].map((w) => dayFor(w, WED))).toEqual([
      "2026-12-18",
      "2026-12-18",
      "2026-12-25",
      "2026-12-17",
      WED,
      "2026-12-19",
      "2026-12-21",
      "2026-12-22",
      "2026-12-20",
    ]);
    expect(["tonite", "todya", "this wekend", "in Febuary", "in two weks"].map((w) => dayFor(w, WED))).toEqual([WED, WED, "2026-12-19", "2027-02-01", "2026-12-30"]);
    // Too far from any day word, or too short to tell: no day, so the card asks.
    expect(["tomato", "frog", "sat on", "mo", "someday", "munday"].map((w) => dayFor(w, WED))).toEqual([null, null, null, null, null, null]);
  });

  // Evals and-ana (2026-12-20): "Ana's birthday on the 3rd" lost its day 2 runs in 3, when the model wrote the date
  // its own way. A month and a day, in any order people write them, is the next one to come. Break: "January 3rd" or
  // "1/3" read as no day, or a date this year that has passed taken as this year's.
  it("reads a month and a day as the next one to come", () => {
    expect(["Jan 3", "January 3rd", "jan 3rd", "3 Jan", "3rd January", "the 3rd of January", "January the 3rd", "1/3"].map((w) => dayFor(w, WED))).toEqual(
      Array(8).fill("2027-01-03"),
    );
    expect(["Dec 18", "december 18th", "12/18", "Dec 16"].map((w) => dayFor(w, WED))).toEqual(["2026-12-18", "2026-12-18", "2026-12-18", WED]);
    expect(dayFor("Dec 15", WED)).toBe("2027-12-15");
    expect(["Feb 30", "13/1", "Jan 0", "Jan 32"].map((w) => dayFor(w, WED))).toEqual([null, null, null, null]);
    // From /code-review: with a year, with a weekday in front, with punctuation or "Sept". A weekday that isn't the
    // date's day is no day, so the card asks. Break: any of these read as no day, or a wrong weekday ignored.
    expect(["Jan 3, 2027", "Jan 3 2027", "3 January 2027", "1/3/2027", "1/3/27", "Friday Dec 18", "Fri 12/18", "Friday the 18th", "Friday, December 18", "Dec. 18", "Dec 18,", "Sept 18"].map((w) => dayFor(w, WED))).toEqual([
      "2027-01-03",
      "2027-01-03",
      "2027-01-03",
      "2027-01-03",
      "2027-01-03",
      "2026-12-18",
      "2026-12-18",
      "2026-12-18",
      "2026-12-18",
      "2026-12-18",
      "2026-12-18",
      "2027-09-18",
    ]);
    expect(["Saturday Dec 18", "Jan 3, 2025", "December 2027"].map((w) => dayFor(w, WED))).toEqual([null, null, "2027-12-01"]);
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

// Spec 010, "A guessed day or time" (board "Guessed day marker", Tim 2026-12-20): words that cover more than one day
// ("this weekend", "in March", "in 2 weeks") are Nudge's guess at the day; words that name one ("Saturday", "Dec 26",
// "tomorrow", "in 3 days") are yours. A time is a guess only when it's the model's reading of words code can't read
// ("after 7"); "7" is your own words. Break: "Saturday" marked as a guess, or "this weekend" shown as if you'd said it.
describe("dayGuessed and timeGuessed", () => {
  it("marks words that cover more than one day, and only those", () => {
    const guesses = ["this weekend", "the weekend", "this wknd", "next weekend", "in March", "march", "December 2027", "in jan 2027", "in 2 weeks", "in a month", "in 4 months"];
    expect(guesses.filter((w) => dayGuessed(w))).toEqual(guesses);
    const named = ["Saturday", "sat", "next Friday", "Dec 26", "12/26", "the 3rd", "tomorrow", "tonight", "today", "in 3 days"];
    expect(named.filter((w) => dayGuessed(w))).toEqual([]);
  });

  it("marks a time read from words code can't read", () => {
    expect(["after 7", "by 7:30"].filter((w) => timeGuessed(w))).toEqual(["after 7", "by 7:30"]);
    expect(["7", "at 7", "7pm", "19:00", "noon", "25:00", "evening"].filter((w) => timeGuessed(w))).toEqual([]);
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

  // Spec 010, "Say what Nudge already does, then ask": "a month before Mia's birthday". Break: read as no day, so the
  // card asks when although the user said it.
  it("counts back months, and the week or month before", () => {
    expect(["a month before", "two months before", "the week before", "the month before"].map((w) => pingDayFor(w, WED, "2027-05-31"))).toEqual([
      "2027-04-30",
      "2027-03-31",
      "2027-05-24",
      "2027-04-30",
    ]);
  });

  // From /code-review. Break: "weeks before" set for one week before, a day nobody said.
  it("reads no day in weeks or days with no number", () => {
    expect(["weeks before", "days before", "months before"].map((w) => pingDayFor(w, WED, "2027-05-31"))).toEqual([null, null, null]);
  });

  // From /code-review of #564: counted back past today, a ping is today, as a reminder made by hand is
  // (defaultReminderPings: a week before, or today when that is sooner). Break: Dec 11, a ping that never rings.
  it("counts back no further than today", () => {
    expect(["a week before", "2 days before", "the day before"].map((w) => pingDayFor(w, WED, "2026-12-17"))).toEqual([WED, WED, WED]);
  });
});

// Spec 010, "Days and times come from code" (Tim, 2026-12-20: dates are worked out by code). The same words on the
// days where a reading slips by one: a Sunday (the last day of the week), a month's end and a year's end.
describe("days on the edges", () => {
  // Break: "Sunday" said on a Sunday read as next week, "next" counted from the nearest one, a passed "the 3rd" kept in
  // this month, or a month's end carried into the wrong month or year.
  it("reads a Sunday, a month's end and a year's end by the written rules", () => {
    const sunday = "2026-12-20";
    expect(dayFor("Sunday", sunday)).toBe(sunday);
    expect(dayFor("this weekend", sunday)).toBe(sunday);
    expect(dayFor("next Sunday", sunday)).toBe("2026-12-27");
    expect(dayFor("next Friday", sunday)).toBe("2026-12-25");
    expect(dayFor("Monday", sunday)).toBe("2026-12-21");
    expect(dayFor("the 3rd", sunday)).toBe("2027-01-03");
    expect(dayFor("Dec 18", sunday)).toBe("2027-12-18");
    const monthEnd = "2027-01-31";
    expect(dayFor("tomorrow", monthEnd)).toBe("2027-02-01");
    expect(dayFor("the 30th", monthEnd)).toBe("2027-03-30");
    expect(dayFor("in a month", monthEnd)).toBe("2027-02-28");
    const yearEnd = "2026-12-31";
    expect(dayFor("tomorrow", yearEnd)).toBe("2027-01-01");
    expect(dayFor("Friday", yearEnd)).toBe("2027-01-01");
    expect(dayFor("next Monday", yearEnd)).toBe("2027-01-04");
    expect(dayFor("12/31", yearEnd)).toBe(yearEnd);
    expect(dayFor("Jan 3", yearEnd)).toBe("2027-01-03");
  });

  // Spec 010, "Days and times come from code". Said Wed, Dec 30, 2026, whose next Tuesday is Jan 5. Break: "no, just this
  // Tuesday", said to a card for every Tuesday, asks which day.
  it("reads a day with just or only beside it", () => {
    const wed = "2026-12-30";
    for (const said of ["just this Tuesday", "Just Tuesday", "only this Tuesday", "this Tuesday only", "just on Tuesday", "just once, this Tuesday"])
      expect([said, dayFor(said, wed)]).toEqual([said, "2027-01-05"]);
    expect(dayFor("just tomorrow", wed)).toBe("2026-12-31");
    expect(dayFor("just Jan 9", wed)).toBe("2027-01-09");
    expect(["just", "only", "just once", "just Tuesdays"].map((said) => dayFor(said, wed))).toEqual([null, null, null, null]);
  });

  // The same section, the year that is ending. Break: a day in the new year lost to a slip in the year, or a day that has
  // passed moved a year on.
  it("counts a date of the year that is ending as the one within a month", () => {
    const wed = "2026-12-30";
    const read = (words: string, dates: string[]): string[] => dates.map((date) => inComingYear(date, words, wed));
    expect(read("Saturday", ["2026-01-02", "2026-01-05", "2026-01-30"])).toEqual(["2027-01-02", "2027-01-05", "2027-01-30"]);
    const stay = ["2026-01-31", "2026-03-05", "2026-09-01", "2026-12-18", "2026-12-29", "2026-12-30", "2027-01-02", "2027-12-29"];
    expect(read("Saturday", stay)).toEqual(stay);
    // Words the model wrote for a date stay words.
    expect(read("next Tue", ["next Tue"])).toEqual(["next Tue"]);
    // From /code-review: words that put it in the past themselves.
    for (const words of ["Jan 5, 2026", "last January", "a year ago"]) expect(read(words, ["2026-01-05"])).toEqual(["2026-01-05"]);
  });

  // Break: the model's date taken over code's, or one of two disagreeing dates picked instead of asking.
  it("keeps code's day only when the model read the words the same way", () => {
    expect(agreedDay("2026-12-27", null)).toBe("2026-12-27");
    expect(agreedDay("2026-12-27", "2026-12-27")).toBe("2026-12-27");
    expect(agreedDay("2026-12-27", "2026-12-20")).toBeNull();
    expect(agreedDay(null, "2026-12-27")).toBeNull();
  });

  // Spec 010, "Days and times come from code": "by" or "before" a day is that day. Break: "sign up before 1/9" asks which
  // day though it was given, or "before Friday" passes for a plain Friday and the model's other date is ignored.
  it("reads by or before a day as that day", () => {
    expect(dayFor("before 1/9", "2027-01-06")).toBe("2027-01-09");
    expect(dayFor("by next Friday", "2027-01-06")).toBe("2027-01-15");
    expect(dayGuessed("by March")).toBe(true);
    expect(miscounted("2027-01-09", "before Friday", ["sign up before Friday"], "2027-01-06")).toBe(false);
  });

  // Break: "by January" said in January asks which day, though "in January" doesn't.
  it("reads by this month as it reads in this month", () => {
    expect(monthFirstIfThisMonth("by January", "2027-01-06")).toBe("2027-01-01");
  });

  // Break: "in 4 months" read as 2027-05 loses its day, or a month that isn't code's is taken.
  it("takes a month alone for the model's date when code's day is in it", () => {
    expect(inComingYear("2027-05", "in 4 months", "2027-01-06")).toBe("2027-05-06");
    expect(inComingYear("2027-06", "in 4 months", "2027-01-06")).toBe("2027-06");
  });

  // Spec 010, "Days and times come from code": the model a day off on a weekday typed in this message only miscounted.
  // Break: a typed "fri" that asks which day, or a day the message or the chat means overruled by code's.
  it("knows a miscounted weekday from another day", () => {
    const today = "2026-12-30"; // Wednesday; Friday is Jan 1.
    const typed = (said: string, message: string, modelRead = "2027-01-02", ...before: string[]): boolean => miscounted(modelRead, said, [...before, message], today);
    const readAs = (modelRead: string): boolean => typed("Friday", "Dinner with Noah Friday", modelRead);
    expect(["2026-12-31", "2027-01-02"].map(readAs)).toEqual([true, true]);
    // A later Friday, right when "next week" was said a message ago, or 7 PM has passed on a Friday; or no date at all.
    expect(["2027-01-08", "2027-01-09", "2027-01-03", "2026-12-30", "soon"].map(readAs)).toEqual(Array(5).fill(false));
    for (const [said, message] of [
      ["Friday", "Dinner with Noah Friday at 7"],
      ["fri", "dinner w lily fri"],
      ["Friday", "dinner w lily fri"],
      ["on Friday", "um dinner with Sam on Friday, after work"],
      ["this Friday", "Dinner with Noah this Friday."],
      ["Firday", "dinner with noah firday"],
      ["Friday", "Dinner with Noah on Friday, Jan 1"],
      ["Friday", "Dinner with Noah Friday, remind me the day before"],
      ["Friday", "Busy this week. Dinner with Noah Friday"],
      // Friends whose names are months, or nearly.
      ["Friday", "Dinner with June and Marc Friday"],
      // "text" is a letter off "next".
      ["Friday", "Send Noah a text Friday"],
    ] as const) expect([message, typed(said, message)]).toEqual([message, true]);
    for (const [said, message] of [
      // Not this message's word.
      ["Friday", "add Sam"],
      ["Friday", "we always do Fridays"],
      // Not a plain weekday.
      ["next Friday", "dinner next Friday"],
      ["Friday night", "dinner Friday night"],
      ["Jan 1", "dinner Jan 1"],
      ["tomorrow", "dinner tomorrow"],
      // Words the model left out that make it another day.
      ["Friday", "dinner next Friday"],
      ["Friday", "dinner Friday next week"],
      ["Friday", "dinner next week, on Friday"],
      ["Friday", "dinner a week from Friday"],
      ["Friday", "dinner Friday in 2 weeks"],
      ["Friday", "dinner the Friday after next"],
      ["Friday", "call Noah a day from Friday"],
      ["Friday", "call Noah before Friday"],
      ["Friday", "dinner the day after this Friday"],
      ["Friday", "dinner Friday the 8th"],
      ["Friday", "dinner Friday 1/8"],
      ["Friday", "dinner Friday 2027-01-02"],
      ["Friday", "dinner Friday 1-2"],
      ["Friday", "dinner Friday January second"],
      ["Friday", "New Year's Eve dinner Friday"],
      ["Friday", "call Noah the day before our Friday dinner"],
      ["Friday", "call Noah a day later than Friday"],
      ["Friday", "call Noah after this coming Friday"],
      ["Friday", "Dinner with Noah Friday and call Priya the day after"],
      // Two days.
      ["Friday", "dinner Friday or Saturday"],
      ["Friday", "dinner friday or satuday"],
      ["Friday", "Call Noah tomorrow and dinner with Priya Friday"],
    ] as const) expect([message, typed(said, message)]).toEqual([message, false]);
    // The other weekdays have cards of their own, each right or a day off the same way (Dec 28's real-AI run).
    const beside = (message: string, ...cards: [said: string, modelRead: string][]): boolean =>
      miscounted("2027-01-03", "Saturday", [message], today, cards.map(([said, modelRead]) => ({ said, modelRead })));
    expect(beside("help Noah move Saturday and Sunday", ["Sunday", "2027-01-04"])).toBe(true);
    expect(beside("help Noah move Thursday and sat", ["Thursday", "2026-12-31"])).toBe(true);
    expect(beside("help Noah move Saturday and Sunday")).toBe(false);
    // The two swapped, a week later, or a day only one of them is for.
    expect(beside("help Noah move Saturday and Sunday", ["Sunday", "2027-01-02"])).toBe(false);
    expect(beside("help Noah move Saturday and Sunday", ["Sunday", "2027-01-11"])).toBe(false);
    expect(beside("help Noah move Friday, Saturday and Sunday", ["Sunday", "2027-01-04"])).toBe(false);
    for (const message of ["Saturday and next Sunday", "Saturday and the Sunday after", "Saturday, and call Noah before Sunday", "Saturday and a week from Sunday"]) {
      expect([message, beside(message, ["Sunday", "2027-01-04"])]).toEqual([message, false]);
    }
    // "When's the party?" "Friday": the call is the day after it, and only the message before says so.
    expect(typed("Friday", "Friday", "2027-01-02", "Call Noah the day after the party")).toBe(false);
    expect(typed("Friday", "Friday", "2027-01-02", "Dinner with Noah")).toBe(true);
  });

  // From /code-review: the prompt says a month alone is its 1st, and code says today when it's this month, so the
  // model's 1st must not make "dinner in December" ask "which day?" in December. Break: code's today and the model's
  // 1st counted as two disagreeing dates.
  it("takes a month alone as its 1st, or today when it's this month", () => {
    const today = "2026-12-21";
    const agreed = (words: string, model: string | null): string | null =>
      agreedDay(dayFor(words, today), model, monthFirstIfThisMonth(words, today));
    expect(agreed("in December", "2026-12-01")).toBe(today);
    expect(agreed("in December", today)).toBe(today);
    expect(agreed("in December", "2026-12-25")).toBeNull();
    // The 1st is no stand-in for other words that read as today.
    expect(agreed("today", "2026-12-01")).toBeNull();
    expect(dayFor("in December", "2026-11-20")).toBe("2026-12-01");
    expect(agreedDay(dayFor("in December", "2026-11-20"), "2026-12-01", monthFirstIfThisMonth("in December", "2026-11-20"))).toBe("2026-12-01");
  });

  // Break: "7" read as 7 AM for dinner with no reading, a time the words can't mean kept, or "7pm" overruled.
  it("reads a time from the words, with the model's pick for an hour said without am or pm", () => {
    expect(agreedTime("7pm", null)).toBe("19:00");
    expect(agreedTime("7pm", "07:00")).toBeNull();
    expect(agreedTime("7", "07:00")).toBe("07:00");
    expect(agreedTime("at 7", "19:00")).toBe("19:00");
    expect(agreedTime("7", null)).toBe("19:00");
    expect(agreedTime("7", "08:00")).toBeNull();
    expect(agreedTime("7:30 in the morning", null)).toBe("07:30");
    expect(agreedTime("19:00", null)).toBe("19:00");
    expect(agreedTime("noon", null)).toBe("12:00");
    expect(agreedTime("12", null)).toBe("12:00");
    expect(agreedTime("morning", "09:00")).toBeNull();
    // As typed, and at night (from /code-review): "7p", "8 a.m", "12 tonight" is midnight, "1 at night" 1 AM.
    expect(agreedTime("7p", null)).toBe("19:00");
    expect(agreedTime("8 a.m", null)).toBe("08:00");
    expect(agreedTime("12 tonight", null)).toBe("00:00");
    expect(agreedTime("1 at night", null)).toBe("01:00");
    expect(agreedTime("10 tonight", null)).toBe("22:00");
    // A number code can't read as a time takes the model's.
    expect(agreedTime("after 7", "19:00")).toBe("19:00");
  });

  // "Move it an hour later" (evals of 2026-12-23): code's sum against the model's. Break: a wrong sum shown as certain.
  it("checks a time moved by a length", () => {
    const agrees: [string, string, string][] = [
      ["an hour later", "19:00", "20:00"], ["Half an hour  earlier", "19:00", "18:30"], ["30 minutes later", "19:00", "19:30"],
      ["two hours earlier", "19:00", "17:00"], ["1hr later", "19:00", "20:00"], ["fifteen mins later", "19:00", "19:15"],
      ["back an hour", "19:00", "20:00"], ["up 30 min", "19:00", "18:30"], ["an hour later", "00:30", "01:30"],
      ["1 hr later", "19:00", "20:00"], ["30min later", "19:00", "19:30"], ["2hrs earlier", "19:00", "17:00"], ["90 mins later", "19:00", "20:30"],
    ];
    for (const [words, from, to] of agrees) expect(movedBy(words, from, to), words).toBe(true);
    const not: [string, string, string][] = [
      ["an hour later", "19:00", "18:00"], ["an hour later", "19:00", "21:00"], ["an hour later", "23:30", "00:30"],
      ["an hour and a quarter later", "19:00", "20:15"], ["a quarter of an hour later", "19:00", "20:00"], ["one or two hours later", "19:00", "21:00"],
      ["an hour later than Sam", "19:00", "20:00"], ["later", "19:00", "20:00"], ["a while later", "19:00", "20:00"],
      // The wrong way, no way said, and past the 3 AM your day ends at (from /code-review on #958).
      ["back an hour", "19:00", "18:00"], ["up 30 min", "19:00", "19:30"], ["an hour", "19:00", "18:00"], ["an hour", "19:00", "20:00"],
      ["two hours later", "02:00", "04:00"], ["two hours earlier", "04:00", "02:00"],
    ];
    for (const [words, from, to] of not) expect(movedBy(words, from, to), words).toBe(false);
  });

  // Dictation writes the time as words. Break: only digits read, so "Friday at seven" had no time (evals of 2026-12-22).
  it("reads a time said in words", () => {
    expect(agreedTime("seven", "19:00")).toBe("19:00");
    expect(agreedTime("at seven", null)).toBe("19:00");
    expect(agreedTime("seven", "08:00")).toBeNull();
    expect(agreedTime("nine in the morning", "09:00")).toBe("09:00");
    expect(agreedTime("Seven thirty", "19:30")).toBe("19:30");
    expect(agreedTime("seven forty-five pm", null)).toBe("19:45");
    expect(agreedTime("ten oh five", "10:05")).toBe("10:05");
    expect(agreedTime("seven o'clock", "19:00")).toBe("19:00");
    expect(agreedTime("half past seven", "19:30")).toBe("19:30");
    expect(agreedTime("a quarter past 7", "19:15")).toBe("19:15");
    expect(agreedTime("quarter to one", "12:45")).toBe("12:45");
    expect(agreedTime("twelve", null)).toBe("12:00");
    // 11:45 in the morning, never 11:45 PM.
    expect(agreedTime("quarter to 12 pm", "11:45")).toBe("11:45");
    // 4:45 PM, never 4:45 AM (from /code-review).
    expect(agreedTime("quarter to five at night", "16:45")).toBe("16:45");
    expect(agreedTime("quarter to five tonight", null)).toBeNull();
    expect(agreedTime("quarter to five", "16:45")).toBe("16:45");
    expect(agreedTime("five to seven", "18:55")).toBe("18:55");
    // Not one clock time: the model's reading, shown with a "?".
    expect(agreedTime("after seven", "19:00")).toBe("19:00");
    expect(timeGuessed("after seven")).toBe(true);
    expect(timeGuessed("seven")).toBe(false);
    expect(agreedTime("half to seven", null)).toBeNull();
    expect(agreedTime("morning", "09:00")).toBeNull();
  });

  // From /code-review: words that are a time but an impossible one never take the model's guess. Break: an empty
  // timesIn treated as "not a time" for any text with a digit.
  it("gives no time for a clock time that can't exist", () => {
    expect(agreedTime("25:00", "01:00")).toBeNull();
    expect(agreedTime("13pm", "13:00")).toBeNull();
    expect(agreedTime("0 pm", "12:00")).toBeNull();
    expect(agreedTime("7pm", "19:00")).toBe("19:00");
  });

  // "tuesdays" is every Tuesday, a regular promise, so never the nearest one (from /code-review). Break: the plural
  // read as a slip of the weekday.
  it("reads a plural day word as no one day", () => {
    expect(dayFor("tuesdays", "2026-12-20")).toBeNull();
    expect(dayFor("weekends", "2026-12-20")).toBeNull();
  });
});
