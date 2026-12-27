import { describe, expect, it } from "vitest";
import { todayFor } from "./day.js";
import { doneFrom, lateDays, lateFrom, daysLateFrom, type FriendHistory, type PromiseDay } from "./late.js";

// specs/008-stars-streak "Due days and being late". Leo is weekly and was last caught up Wed, Dec 23, so he is due Wed,
// Dec 30. Every expected day is worked out from the spec by hand.
const MON = "2026-12-28";
const TUE = "2026-12-29";
const WED = "2026-12-30";
const THU = "2026-12-31";
const FRI = "2027-01-01";
const SAT = "2027-01-02";

const leo: FriendHistory = {
  friendId: "leo",
  addedOn: "2026-10-01",
  rhythmDays: 7,
  rhythmChanges: [],
  breaks: [],
  removedOn: null,
  // Never missed before this week.
  catchUps: ["2026-10-07", "2026-10-14", "2026-10-21", "2026-10-28", "2026-11-04", "2026-11-11", "2026-11-18", "2026-11-25", "2026-12-02", "2026-12-09", "2026-12-16", "2026-12-23"],
  cancelledOn: [],
  promises: [],
};
const withLeo = (changes: Partial<FriendHistory>): FriendHistory => ({ ...leo, ...changes });
const alsoOn = (...days: string[]): string[] => [...leo.catchUps, ...days];
const promise = (day: string, answer: object = { state: "open" }): PromiseDay => ({ bubbleId: `on-${day}`, day, ...answer }) as PromiseDay;
const daysLate = (friend: FriendHistory, today: string): number => daysLateFrom(lateFrom(lateDays(friend, today).misses, today), today);

describe("late starts the day after the due day", () => {
  // Break: late on the due day itself, or a day later than the spec says.
  it("Leo, due Wednesday, is 1 day late on Thursday", () => {
    expect(daysLate(leo, WED)).toBe(0);
    expect(daysLate(leo, THU)).toBe(1);
    expect(daysLate(leo, SAT)).toBe(3);
  });

  // Break: reading the computer's date, or ending the day at midnight.
  it.each([
    // Auckland is 13 hours ahead of UTC in December, Honolulu 10 behind.
    ["Pacific/Auckland", "2026-12-30T13:59:00Z", "2026-12-30T14:00:00Z"],
    ["Pacific/Honolulu", "2026-12-31T12:59:00Z", "2026-12-31T13:00:00Z"],
  ])("nothing is late before 3 AM in %s", (timeZone, before, at3) => {
    expect(daysLate(leo, todayFor({ timeZone }, new Date(before)).date)).toBe(0);
    expect(daysLate(leo, todayFor({ timeZone }, new Date(at3)).date)).toBe(1);
  });

  // Break: a catch-up before the due day that doesn't move it.
  it("a text on Monday makes a weekly friend due next Monday", () => {
    expect(daysLate(withLeo({ catchUps: alsoOn(MON) }), "2027-01-04")).toBe(0);
    expect(daysLate(withLeo({ catchUps: alsoOn(MON) }), "2027-01-05")).toBe(1);
  });

  // Break: a friend with rhythm None treated as due.
  it("a friend with rhythm None is never late", () => {
    expect(lateDays(withLeo({ rhythmDays: null }), SAT).misses).toEqual([]);
  });

  // Break: the miss dropped, or left open, once you catch up late.
  it("catching up on Friday ends the miss on Friday", () => {
    expect(lateDays(withLeo({ catchUps: alsoOn(FRI) }), SAT).misses).toEqual([
      { day: WED, reason: "due_day", bubbleId: null, ended: { on: FRI, by: "caught_up" } },
    ]);
  });
});

describe("a missed promise", () => {
  const farOff = withLeo({ catchUps: alsoOn(MON) });

  // Break: a promise that only counts when the friend's own due day passed too, or that a text the same day saves.
  it("makes you late from its day, weeks before the due day, even if you texted that day", () => {
    const texted = withLeo({ catchUps: alsoOn(MON, TUE), promises: [promise(TUE)] });
    expect(daysLate(texted, TUE)).toBe(0);
    expect(daysLate(texted, WED)).toBe(1);
  });

  // Break: any catch-up closing an open promise that still needs an answer.
  it("still needs an answer after another catch-up", () => {
    const called = { ...farOff, catchUps: alsoOn(MON, THU), promises: [promise(TUE)] };
    expect(daysLate(called, FRI)).toBe(3);
    const kept = { ...farOff, promises: [promise(TUE, { state: "kept", on: THU })], catchUps: alsoOn(MON, THU) };
    expect(daysLate(kept, FRI)).toBe(0);
    expect(lateDays(kept, FRI).misses).toEqual([
      { day: TUE, reason: "promise", bubbleId: `on-${TUE}`, ended: { on: THU, by: "kept" } },
    ]);
  });

  // Break: the later of two reasons winning.
  it("with two reasons to be late, the earlier day counts", () => {
    expect(daysLate(withLeo({ promises: [promise(MON)] }), THU)).toBe(3);
  });

  // Break: a promise that puts the due day off.
  it("a promise for Friday leaves Leo late on Thursday", () => {
    expect(daysLate(withLeo({ promises: [promise(FRI)] }), THU)).toBe(1);
  });

  // Break: the promise and the due day counted as two misses for one missed day.
  it("on the due day is one miss, and it lasts until the promise is answered", () => {
    const both = withLeo({ promises: [promise(WED)] });
    expect(lateDays(both, THU).misses).toEqual([{ day: WED, reason: "promise", bubbleId: `on-${WED}`, ended: null }]);
    expect(daysLate({ ...both, catchUps: alsoOn(THU) }, FRI)).toBe(2);
  });

  // Break: a promise nobody can answer any more keeping you late for good.
  it("can't be answered after 6 days, and then any catch-up ends it", () => {
    const texted = withLeo({ catchUps: alsoOn(MON, SAT), promises: [promise(TUE)] });
    expect(daysLate(texted, "2027-01-04")).toBe(6);
    expect(daysLate(texted, "2027-01-05")).toBe(0);
  });

  // Break: "they cancelled" that leaves the due day where it was, or that counts twice in a row.
  it("cancelled counts as caught up from that day, once in a row", () => {
    expect(daysLate(withLeo({ cancelledOn: [WED] }), THU)).toBe(0);
    expect(daysLate(withLeo({ cancelledOn: [WED] }), "2027-01-07")).toBe(1);
    expect(daysLate(withLeo({ cancelledOn: [WED, "2027-01-06"] }), "2027-01-07")).toBe(1);
  });
});

describe("a rhythm change", () => {
  // Break: "more often" that makes you late at once, or that forgives the day that already passed.
  it("more often never makes you late at once and never ends being late", () => {
    const sooner = withLeo({ catchUps: alsoOn(MON), rhythmChanges: [{ on: WED, rhythmDays: 1 }] });
    expect(daysLate(sooner, THU)).toBe(0);
    expect(daysLate(sooner, FRI)).toBe(1);
    expect(daysLate(withLeo({ rhythmChanges: [{ on: FRI, rhythmDays: 3 }] }), SAT)).toBe(3);
  });

  // Break: "less often", then a call the same day, still due on the old rhythm.
  it("less often starts with the next catch-up, the same day's too when you logged it after", () => {
    const change = { on: MON, rhythmDays: 30 };
    const called = (thenCaughtUp: boolean) => withLeo({ catchUps: alsoOn(MON), rhythmChanges: [{ ...change, thenCaughtUp }] });
    expect(daysLate(called(true), "2027-01-05")).toBe(0);
    expect(daysLate(called(false), "2027-01-05")).toBe(1);
  });
});

describe("the first day you can say you kept a late promise", () => {
  // Break: a day before you made it, a 7th day back, or the first friend's part deciding for one added later.
  it.each([
    ["made on Monday for Tuesday", ["2026-12-28"], "2026-12-28"],
    ["made weeks ago", ["2026-12-01"], "2026-12-25"],
    ["made on Sunday, and with Mia since Monday", ["2026-12-27", "2026-12-28"], "2026-12-28"],
    // Its row was written after its day, so the day itself is the first that can count.
    ["a repeat's date written late", ["2026-12-30"], "2026-12-29"],
    ["with no day kept for when", [null], "2026-12-29"],
  ])("%s", (_, promisedOn, first) => {
    expect(doneFrom({ day: "2026-12-29", promisedOn }, "2026-12-31")).toBe(first);
  });
});
