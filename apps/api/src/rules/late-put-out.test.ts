import { describe, expect, it } from "vitest";
import { lateDays, lateFrom, daysLateFrom, type FriendHistory, type PromiseDay } from "./late.js";

// specs/008-stars-streak "The streak": letting go, a break, None and deleting. Leo is weekly and was last caught up Wed, Dec 23, so he is due Wed,
// Dec 30. Every expected day is worked out from the spec by hand.
const MON = "2026-12-28";
const TUE = "2026-12-29";
const WED = "2026-12-30";
const THU = "2026-12-31";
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

describe("what puts the flame out", () => {
  // Break: letting go that costs nothing, or that leaves you late.
  it("letting go of a missed promise ends the miss and puts it out that day", () => {
    const letGo = withLeo({ catchUps: alsoOn(MON), promises: [promise(TUE, { state: "let_go", on: THU, loggedSince: [] })] });
    expect(lateDays(letGo, THU)).toMatchObject({
      misses: [{ day: TUE, ended: { on: THU, by: "let_go" } }],
      putOuts: [{ on: THU, why: "let_go" }],
    });
    expect(daysLate(letGo, THU)).toBe(0);
  });

  // Break: a let go that still counts after the call is logged for the promise's day (effect 7).
  it("a call logged for the promise's day after letting go takes it back", () => {
    const logged = withLeo({
      catchUps: alsoOn(MON, TUE),
      promises: [promise(TUE, { state: "let_go", on: THU, loggedSince: [TUE] })],
    });
    expect(lateDays(logged, THU)).toMatchObject({ misses: [], putOuts: [] });
    // One on the day you let go came too late.
    const after = withLeo({ promises: [promise(TUE, { state: "let_go", on: THU, loggedSince: [THU] })] });
    expect(lateDays(after, THU).putOuts).toEqual([{ on: THU, why: "let_go" }]);
  });

  const ways: [string, "break" | "removed", (on: string) => Partial<FriendHistory>][] = [
    ["a break", "break", (on) => ({ breaks: [{ startedOn: on, until: "2027-01-14" }] })],
    ["rhythm None", "removed", (on) => ({ rhythmChanges: [{ on, rhythmDays: null }] })],
    ["deleting", "removed", (on) => ({ removedOn: on })],
  ];
  // Break: one of the three dodging the due day, or costing something for a friend who isn't due yet.
  it.each(ways)("%s, for a friend who is due or late", (_, why, change) => {
    expect(lateDays(withLeo(change(TUE)), SAT)).toMatchObject({ misses: [], putOuts: [] });
    expect(lateDays(withLeo(change(WED)), SAT)).toMatchObject({ misses: [], putOuts: [{ on: WED, why }] });
    expect(lateDays(withLeo(change(THU)), SAT)).toMatchObject({
      misses: [{ day: WED, ended: { on: THU, by: why } }],
      putOuts: [{ on: THU, why }],
    });
    expect(lateDays(withLeo({ ...change(THU), catchUps: alsoOn(WED) }), SAT)).toMatchObject({ misses: [], putOuts: [] });
  });

  // Break: a break started and ended the same day clearing the late friend for nothing.
  it("a break that ends the day it starts still puts it out", () => {
    const dodge = withLeo({ breaks: [{ startedOn: THU, until: THU }] });
    expect(lateDays(dodge, THU).putOuts).toEqual([{ on: THU, why: "break" }]);
  });

  // Break: None dodging a missed promise when their due day is still to come.
  it.each(ways)("%s ends a missed promise and puts it out", (_, why, change) => {
    const missed = withLeo({ catchUps: alsoOn(MON), promises: [promise(TUE)], ...change(THU) });
    expect(lateDays(missed, SAT)).toMatchObject({ misses: [{ day: TUE, ended: { on: THU, by: why } }], putOuts: [{ on: THU, why }] });
  });

  // Break: a promise left open keeping a friend on a break late.
  it("a break ends a missed promise too, and coming back starts the rhythm again", () => {
    const away = withLeo({ catchUps: alsoOn(MON), promises: [promise(TUE)], breaks: [{ startedOn: THU, until: "2027-01-07" }] });
    expect(lateDays(away, SAT)).toMatchObject({ misses: [{ day: TUE, ended: { on: THU, by: "break" } }], putOuts: [{ on: THU, why: "break" }] });
    expect(daysLate(away, "2027-01-14")).toBe(0);
    expect(daysLate(away, "2027-01-15")).toBe(1);
  });

  // Break: a promise dated after you deleted them making you late with someone you can't see.
  it("a promise for a day after you deleted them is no miss", () => {
    expect(lateDays(withLeo({ removedOn: TUE, promises: [promise(WED)] }), SAT)).toMatchObject({ misses: [], putOuts: [] });
  });
});
