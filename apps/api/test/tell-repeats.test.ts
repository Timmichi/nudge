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

  // Spec 010, "Days and times come from code": a weekday you typed that the model counted a day off is code's.
  it("keeps the day you typed when the model only miscounted it", () => {
    const day = "every Tuesday";
    expect(gym({ day, dayAsDate: "2031-07-23" }, { yours: ["gym with June every Tuesday"] })).toMatchObject({ day: "2031-07-22", needed: [] });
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
});
