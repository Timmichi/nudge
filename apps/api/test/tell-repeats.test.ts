import { describe, expect, it } from "vitest";
import { checkedCards, type CardForm } from "../src/modules/ai/tell-cards.js";

// The repeat a card's words say (specs/016-repeats, "Tell Nudge"). Said Wed Jul 16 2031 at 3 PM in New York; expected
// dates are read off a calendar.
const said = { today: "2031-07-16", now: "2031-07-16T19:00:00Z", yours: [] as string[] };
const JUNE = "6f1c1b7e-0000-4000-8000-000000000001";

type Promise = Extract<CardForm, { kind: "promise" }>;
type Reminder = Extract<CardForm, { kind: "reminder" }>;
const read = (card: CardForm, at: Partial<typeof said> = {}) => {
  const { today, now, yours } = { ...said, ...at };
  const context = { friends: [{ id: JUNE, ref: "f1" }], today, timeZone: "America/New_York", noteDays: ["2031-07-14"], places: [], names: [], yours, birthdays: [] };
  return checkedCards([card], context, (text) => text, new Date(now), [])?.[0];
};
const gym = (card: Partial<Promise>, at: Partial<typeof said> = {}) =>
  read({ kind: "promise", what: "Gym with June", details: "", day: "every Tuesday", time: null, friends: [{ name: "June", friend: "f1", between: [] }], countsAs: "meet_up", pings: [], needed: [], ...card }, at);
const vitamins = (card: Partial<Reminder>, at: Partial<typeof said> = {}) =>
  read({ kind: "reminder", what: "Take vitamins", details: "", friend: null, happensOn: null, pings: [], needed: [], ...card }, at);
const at9 = [{ day: "every day", time: "09:00", timeWords: "9" }];

describe("a repeat on a card", () => {
  // The spec's two examples. 9 AM has gone by today, so the first one is tomorrow. Break: the card holds one day, or
  // starts on a time gone by.
  it("fills the repeat and its first date", () => {
    const everyDay = { happensOn: "2031-07-17", repeat: { every: "day", startsOn: "2031-07-17", endsOn: null }, pings: [{ day: "2031-07-17", time: "09:00" }], needed: [] };
    expect(vitamins({ happensOn: "every day", happensOnAsDate: "2031-07-16", pings: at9 })).toMatchObject(everyDay);
    expect(vitamins({ pings: at9 })).toMatchObject(everyDay);
    expect(gym({ dayAsDate: "2031-07-22" })).toMatchObject({
      day: "2031-07-22",
      repeat: { every: "week", interval: 1, weekdays: [2], startsOn: "2031-07-22", endsOn: null },
      friendIds: [JUNE],
      needed: [],
    });
  });

  // "When the two disagree or code can't read the words, the Repeats row asks instead of picking." Break: a repeat
  // picked anyway, or the card saved as one day without asking.
  it.each([
    ["every weekend", "2031-07-19", "2031-07-19"],
    ["every Tuesday", "2031-07-24", "2031-07-24"],
    ["every Saturday until Jul 20", null, "2031-07-16"],
  ])("asks how often for %s read as %s", (day, dayAsDate, shown) => {
    const card = gym({ day, dayAsDate });
    expect(card).toMatchObject({ day: shown, needed: ["repeats"] });
    expect(card).not.toHaveProperty("repeat");
    expect(vitamins({ happensOn: day, happensOnAsDate: dayAsDate })).toMatchObject({ happensOn: shown, needed: ["repeats"] });
  });

  // Said on Wed Jul 16. Break: "Brunch every weekend" is on that Wednesday while it asks, and starts there once you pick.
  it.each([null, "2031-07-16", "2031-07-23"])("asks about every weekend on a weekend day, with %s read", (dayAsDate) => {
    expect(gym({ day: "every weekend", dayAsDate })).toMatchObject({ day: "2031-07-19", needed: ["repeats"] });
    expect(gym({ day: "weekends", dayAsDate: "2031-07-20" })).toMatchObject({ day: "2031-07-20", needed: ["repeats"] });
  });

  // Moved to the 26th, it stays there. Break: "at 11am" puts it back on the coming weekend.
  it("keeps the weekend you moved it to while it asks", () => {
    expect(gym({ day: "every weekend", dayAsDate: "2031-07-19", openDay: "2031-07-26" })).toMatchObject({ day: "2031-07-26", needed: ["repeats"] });
  });

  // Break: "every day except weekends" is on a Saturday while it asks.
  it.each(["every day except weekends", "every day until the weekend", "every Tuesday until the weekend after next"])("keeps the day read for %s", (day) => {
    expect(gym({ day, dayAsDate: "2031-07-17" })).toMatchObject({ day: "2031-07-17", needed: ["repeats"] });
  });

  // Spec rule 10: days named alone could be those two once. Break: "help June move Saturday and Sunday" is promised every
  // weekend without asking; or the card waits on today, a Wednesday.
  it.each([
    ["Saturday and Sunday", "2031-07-19", "2031-07-19"],
    ["Saturday and Sunday", "2031-07-18", "2031-07-19"],
    ["Saturday and Sunday", null, "2031-07-19"],
    ["Tuesday/Thursday", null, "2031-07-17"],
  ])("asks whether %s repeats, read as %s", (day, dayAsDate, shown) => {
    const card = gym({ day, dayAsDate });
    expect(card).toMatchObject({ day: shown, needed: ["repeats"] });
    expect(card).not.toHaveProperty("repeat");
    expect(vitamins({ happensOn: day, happensOnAsDate: dayAsDate, pings: [{ day: "that day", time: "09:00" }] })).toMatchObject({ happensOn: shown, pings: [{ day: shown, time: "09:00" }], needed: ["repeats"] });
  });

  // Break: "make it Tuesday and Thursday" asks again about a card that already repeats.
  it("takes two days named alone on a card that repeats", () => {
    expect(gym({ day: "Tuesday and Thursday", openDay: "2031-07-22", openRepeats: true })).toMatchObject({ day: "2031-07-22", repeat: { weekdays: [2, 4] }, needed: [] });
  });

  // Spec 010, "Days and times come from code": a weekday you typed that the model counted a day off is code's.
  it("keeps the day you typed when the model only miscounted it", () => {
    const day = "every Tuesday";
    expect(gym({ day, dayAsDate: "2031-07-23" }, { yours: ["gym with June every Tuesday"] })).toMatchObject({ day: "2031-07-22", needed: [] });
  });

  // Said Wed, Dec 30, 2026. Spec 010, the same section: the year that is ending. Break: "How often should it repeat?"
  // asked of someone who typed it.
  it("fills the repeat when the model wrote its first date with the old year", () => {
    const newYear = { today: "2026-12-30", now: "2026-12-30T20:00:00Z", yours: ["gym with June every Tuesday"] };
    expect(gym({ dayAsDate: "2026-01-05" }, newYear)).toMatchObject({
      day: "2027-01-05",
      repeat: { every: "week", interval: 1, weekdays: [2], startsOn: "2027-01-05", endsOn: null },
      needed: [],
    });
  });

  // Tasks.md, S7b: "For 2 weeks" counts from the first date made. Break: 13 days, as today's was never made.
  it.each(["every day for 2 weeks", "every day starting today for 2 weeks"])("counts two weeks from the first one: %s", (happensOn) => {
    expect(vitamins({ happensOn, pings: at9 })).toMatchObject({ repeat: { startsOn: "2031-07-17", endsOn: "2031-07-30" } });
  });

  // Break: "every month" said on the 31st turns into the 30th, because the next date is Sep 30.
  it("keeps the 31st when the first one is in a shorter month", () => {
    const at = { today: "2031-08-31", now: "2031-08-31T19:00:00Z" };
    expect(vitamins({ happensOn: "every month", pings: [{ day: "that day", time: "09:00" }] }, at)).toMatchObject({
      happensOn: "2031-09-30",
      repeat: { every: "month", monthDay: 31, startsOn: "2031-09-30" },
    });
  });

  // A repeat's pings are for every date. Break: today's passed 9 AM is dropped, so it never pings at 9 again; "Monday"
  // and "Wednesday" ping twice on each; or "the day before" is moved to the day itself.
  // One whose pings for today have all gone by starts on its next date, as one made by hand does.
  it.each([
    ["every day", [{ day: "every day", time: "09:00" }, { day: "every day", time: "17:00" }], "2031-07-16", ["2031-07-16 09:00", "2031-07-16 17:00"]],
    ["every Mon and Wed", [{ day: "Monday", time: "20:00" }, { day: "Wednesday", time: "20:00" }], "2031-07-16", ["2031-07-16 20:00"]],
    ["every Thursday", [{ day: "the day before", time: "09:00" }, { day: "that day", time: "09:00" }], "2031-07-17", ["2031-07-16 09:00", "2031-07-17 09:00"]],
    ["every Wednesday", [{ day: "the day before", time: "20:00" }], "2031-07-23", ["2031-07-22 20:00"]],
    ["every Tuesday", [{ day: "Monday", time: "20:00" }], "2031-07-22", ["2031-07-21 20:00"]],
    ["every morning", [], "2031-07-17", ["2031-07-17 09:00"]],
  ])("pings for %s", (happensOn, pings, first, pinged) => {
    const card = vitamins({ happensOn, pings });
    expect(card).toMatchObject({ happensOn: first, needed: [] });
    expect(card?.kind === "reminder" && card.pings.map((ping) => `${ping.day} ${ping.time}`)).toEqual(pinged);
  });

  // "Make it weekly" on a card for Tue Jul 22 is every Tuesday, never every Wednesday (today).
  it("starts on the open card's day", () => {
    expect(gym({ day: "every week", dayAsDate: "2031-07-22", openDay: "2031-07-22" })).toMatchObject({ day: "2031-07-22", repeat: { weekdays: [2] } });
  });

  // A card for every Tue from Aug 19 changed to Mondays starts on Mon Aug 18. Break: it waits for the first Monday after
  // the old Tuesday. "Every week" still takes its day from the card, and the words the card goes out with keep its start.
  it.each([
    ["Mondays", "2031-08-18", "2031-08-18", [1]],
    ["Mondays", null, "2031-07-21", [1]],
    ["every week", "2031-08-19", "2031-08-19", [2]],
    ["every tue from 2031-08-19", null, "2031-08-19", [2]],
  ])("changes an open card that repeats to %s", (day, dayAsDate, first, weekdays) => {
    expect(gym({ day, dayAsDate, openDay: "2031-08-19", openRepeats: true })).toMatchObject({ day: first, repeat: { interval: 1, weekdays }, needed: [] });
  });

  it("starts today or later when the words are in an old note", () => {
    expect(gym({ day: "every Tuesday", dayAsDate: "2031-07-15", dayFromNote: 1 })).toMatchObject({ day: "2031-07-22", needed: [] });
  });

  it("leaves one day alone", () => {
    expect(gym({ day: "Tuesday night", dayAsDate: "2031-07-22" })).not.toHaveProperty("repeat");
  });

  // Break: a date the model wrote as words ("next Tue") fails the whole message.
  it("goes by your words when the model's date isn't one", () => {
    expect(gym({ dayAsDate: "next Tue" })).toMatchObject({ day: "2031-07-22", repeat: { weekdays: [2] }, needed: [] });
  });

  // A day named for a ping is counted back from the date after it. Break: "the 10th" for the 15th, said on the 12th,
  // pings on the 15th; one too early for the save to take (a week at most) pings on the day itself without asking.
  it.each([
    ["the 10th", ["2031-07-10 09:00"], []],
    ["the 1st", [], ["pings"]],
  ])("pings on %s for the 15th of every month", (day, pinged, needed) => {
    const card = vitamins({ what: "Pay rent", happensOn: "every month on the 15th", pings: [{ day, time: "09:00" }] }, { today: "2031-07-12", now: "2031-07-12T19:00:00Z" });
    expect(card).toMatchObject({ happensOn: "2031-07-15", repeat: { every: "month", monthDay: 15 }, needed });
    expect(card?.kind === "reminder" && card.pings.map((ping) => `${ping.day} ${ping.time}`)).toEqual(pinged);
  });

  // Break: "every Monday" for every Tuesday pings on Tuesday.
  it("counts a ping's own day back from the plan's", () => {
    expect(gym({ pings: [{ day: "every Monday", time: "20:00" }] })).toMatchObject({ day: "2031-07-22", pings: [{ day: "2031-07-21", time: "20:00" }] });
  });

  // Mondays at 9 and Thursdays at 5 are two repeats. Break: Thursday's is saved as Monday's.
  it.each(["every Thursday", "Thursday", "every weekend"])("asks how often when a second ping is %s", (day) => {
    const card = vitamins({ pings: [{ day: "every Monday", time: "09:00" }, { day, time: "17:00" }] });
    expect(card).toMatchObject({ needed: ["repeats"] });
    expect(card).not.toHaveProperty("repeat");
  });

  // Asked how often, the card can still be saved for one day. Break: a ping gone by today, which the save refuses.
  it("goes on from tomorrow when it asks and today's time has gone by", () => {
    expect(vitamins({ pings: [{ day: "every weekend", time: "09:00" }] }, { today: "2031-07-19", now: "2031-07-19T19:00:00Z" })).toMatchObject({
      happensOn: "2031-07-20",
      pings: [{ day: "2031-07-20", time: "09:00" }],
      needed: ["repeats"],
    });
  });

  // 9 AM in London is 4 AM in New York. Break: said at 7 AM, it starts today, on a call three hours ago.
  it("starts on a time still to come on your clock", () => {
    const call = { what: "Call June", day: "every day", time: null, timeWords: "9 AM London time" };
    expect(gym(call, { now: "2031-07-16T11:00:00Z" })).toMatchObject({ day: "2031-07-17", time: "04:00", repeat: { startsOn: "2031-07-17" }, needed: [] });
  });

  // 1 AM after Monday is Monday night's. Break: every Monday changed to every Tuesday leaves that ping on its old date.
  it("keeps a ping after midnight on its night", () => {
    expect(gym({ pings: [{ day: "the day after", time: "01:00" }] })).toMatchObject({ day: "2031-07-22", pings: [{ day: "2031-07-23", time: "01:00" }] });
    expect(gym({ pings: [{ day: "every Wednesday", time: "01:00" }] })).toMatchObject({ day: "2031-07-22", pings: [{ day: "2031-07-23", time: "01:00" }] });
    // The card is for one day again: the ping stays that night's.
    expect(gym({ day: "2031-07-22", pings: [{ day: "the day after", time: "01:00" }] })).toMatchObject({ pings: [{ day: "2031-07-23", time: "01:00" }] });
    // 9 AM the day after is a day late, which the save refuses.
    expect(vitamins({ happensOn: "every Tuesday", pings: [{ day: "the day after", time: "09:00" }] })).toMatchObject({ pings: [], needed: ["pings"] });
  });

  // Every Tuesday from Aug 19, then "until Dec 31". Break: it starts next week.
  it("keeps the first date when only the end changes", () => {
    const open = { openDay: "2031-08-19", openRepeats: true };
    expect(gym({ day: "every Tuesday until Dec 31", ...open })).toMatchObject({ day: "2031-08-19", repeat: { startsOn: "2031-08-19", endsOn: "2031-12-31" } });
  });

  // Break: a ping too early for the save is lost without a word.
  it("never drops a ping that's too early", () => {
    const rent = { what: "Pay rent", pings: [{ day: "the 1st", time: "09:00" }] };
    expect(gym({ ...rent, day: "every month on the 15th" })).toMatchObject({ day: "2031-08-15", pings: [{ day: "2031-08-08", time: "09:00" }] });
    const two = [...rent.pings, { day: "the 14th", time: "09:00" }];
    expect(vitamins({ ...rent, happensOn: "every month on the 15th", pings: two })).toMatchObject({ pings: [{ day: "2031-08-14" }], needed: ["pings"] });
    // Not a repeat yet: the ping waits on the card's day.
    expect(gym({ day: "every weekend", openDay: "2031-08-19", pings: [{ day: "Friday", time: "09:00" }] })).toMatchObject({ day: "2031-08-19", pings: [{ day: "2031-08-19", time: "09:00" }], needed: ["repeats"] });
  });

  // Break: "Mondays" for every Tuesday pings on Tuesday.
  it.each(["Mondays", "each Monday", "every other Monday", "every Monday until Dec 31"])("pings the day before for %s", (day) => {
    expect(gym({ pings: [{ day, time: "20:00" }] })).toMatchObject({ day: "2031-07-22", pings: [{ day: "2031-07-21", time: "20:00" }] });
  });

  // Break: "remind me Sunday and Monday" for every Tuesday pings on Tuesday.
  it("pings on each of two days named alone", () => {
    const pings = [{ day: "2031-07-20", time: "20:00" }, { day: "2031-07-21", time: "20:00" }];
    expect(gym({ pings: [{ day: "Sunday and Monday", time: "20:00" }] })).toMatchObject({ day: "2031-07-22", pings, needed: [] });
  });

  // Break: two times on the same Mondays are taken for two repeats.
  it("takes a day named again as the same one", () => {
    const pings = [{ day: "every other Monday", time: "09:00" }, { day: "Monday", time: "17:00" }];
    expect(vitamins({ pings })).toMatchObject({ repeat: { interval: 2, weekdays: [1] }, pings: [{ time: "09:00" }, { time: "17:00" }], needed: [] });
    expect(vitamins({ pings: [...at9, { day: "Monday", time: "17:00" }] })).toMatchObject({ needed: ["repeats"] });
    const two = [{ day: "every other Tuesday and Thursday", time: "09:00" }, { day: "Tuesday and Thursday", time: "17:00" }];
    expect(vitamins({ pings: two })).toMatchObject({ repeat: { interval: 2, weekdays: [2, 4] }, pings: [{ time: "09:00" }, { time: "17:00" }], needed: [] });
  });

  // Asked how often, it keeps every time you gave. Break: 9 AM, gone by today, is lost; or 9 AM shows twice.
  it.each([
    ["17:00", ["09:00", "17:00"]],
    ["09:00", ["09:00"]],
  ])("keeps 9 AM Mondays and %s Thursdays while it asks", (time, kept) => {
    const card = vitamins({ pings: [{ day: "every Monday", time: "09:00" }, { day: "every Thursday", time }] });
    expect(card).toMatchObject({ happensOn: "2031-07-17", needed: ["repeats"] });
    expect(card?.kind === "reminder" && card.pings.map((ping) => ping.time)).toEqual(kept);
  });
});
