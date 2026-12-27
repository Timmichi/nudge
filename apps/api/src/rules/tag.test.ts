import { describe, expect, it } from "vitest";
import type { Miss, PromiseDay } from "./late.js";
import { byStanding, onTime, pipsOf, standingOf, type Standing } from "./tag.js";

// specs/008-stars-streak "The tag" and "On time, last 90 days". Today is Sat, Jan 2, 2027.
const SAT = "2027-01-02";
const miss = (day: string, ended: Miss["ended"] = null, reason: Miss["reason"] = "due_day"): Miss => ({ day, reason, bubbleId: null, ended });
const leo = { onBreak: false, dueOn: "2027-01-08", lastCaughtUpOn: "2027-01-01", misses: [] as Miss[] };
const tagOf = (changes: Partial<typeof leo>): Standing => standingOf({ ...leo, ...changes }, SAT);

describe("the tag", () => {
  // Break: a tag that turns a day early or late, or a day count that starts on the due day.
  it.each([
    ["caught up", {}, "caught_up", 0],
    ["due today", { dueOn: SAT }, "due", 0],
    ["1 day late", { dueOn: "2027-01-01", misses: [miss("2027-01-01")] }, "drifting", 1],
    ["2 days late", { dueOn: "2026-12-31", misses: [miss("2026-12-31")] }, "drifting", 2],
    ["3 days late", { dueOn: "2026-12-30", misses: [miss("2026-12-30")] }, "far_away", 3],
  ])("%s", (_, changes, tag, daysLate) => {
    expect(tagOf(changes)).toMatchObject({ tag, daysLate });
  });

  // Break: letting go that puts a friend straight back to Caught up, or that never clears (waiting 3).
  it("letting go leaves them drifting until you catch up", () => {
    const misses = [miss("2026-12-30", { on: SAT, by: "let_go" }, "promise")];
    expect(tagOf({ lastCaughtUpOn: "2026-12-28", misses })).toMatchObject({ tag: "drifting", daysLate: 0 });
    // A text before you let go doesn't clear it.
    expect(tagOf({ lastCaughtUpOn: "2026-12-30", misses }).tag).toBe("drifting");
    expect(tagOf({ lastCaughtUpOn: SAT, misses }).tag).toBe("caught_up");
  });

  it("on a break shows no due day", () => {
    expect(tagOf({ onBreak: true })).toEqual({ tag: "on_break", daysLate: 0, dueOn: null });
  });
});

// Break: Friends putting someone due next month above someone waiting.
it("Friends: far away, drifting, then due soonest, None after those and breaks last", () => {
  const rows: [string, Standing][] = [
    ["break", { tag: "on_break", daysLate: 0, dueOn: null }],
    ["none", { tag: "caught_up", daysLate: 0, dueOn: null }],
    ["next week", { tag: "caught_up", daysLate: 0, dueOn: "2027-01-08" }],
    ["today", { tag: "due", daysLate: 0, dueOn: SAT }],
    ["let go", { tag: "drifting", daysLate: 0, dueOn: "2027-01-05" }],
    ["2 days", { tag: "drifting", daysLate: 2, dueOn: "2026-12-31" }],
    ["3 days", { tag: "far_away", daysLate: 3, dueOn: "2026-12-30" }],
    ["9 days", { tag: "far_away", daysLate: 9, dueOn: "2026-12-24" }],
  ];
  const sorted = [...rows].sort((a, b) => byStanding(a[1], b[1])).map(([name]) => name);
  expect(sorted).toEqual(["9 days", "3 days", "2 days", "let go", "today", "next week", "none", "break"]);
});

describe("on time, last 90 days", () => {
  const kept = (day: string, on = day): PromiseDay => ({ bubbleId: day, day, state: "kept", on });
  const count = (friend: Partial<Parameters<typeof onTime>[0]>): { good: number; of: number } =>
    onTime({ promises: [], misses: [], catchUps: [], ...friend }, SAT);

  // Break: a late catch-up counted twice (the miss, then the call), or a kept promise's day counted again as a catch-up.
  it("counts each thing once", () => {
    // A kept promise, a text on another day, and a due day missed then called about 2 days later: 2 of 3.
    const misses = [miss("2026-12-20", { on: "2026-12-22", by: "caught_up" })];
    const catchUps = ["2026-12-10", "2026-12-15", "2026-12-15", "2026-12-22"];
    expect(count({ promises: [kept("2026-12-10")], misses, catchUps })).toEqual({ good: 2, of: 3 });
  });

  // Break: a missed promise and a late catch-up costing different amounts.
  it("a missed promise costs the same as a late catch-up", () => {
    expect(count({ promises: [{ bubbleId: "a", day: "2027-01-01", state: "open" }] })).toEqual({ good: 0, of: 1 });
    expect(count({ promises: [kept("2026-12-20", "2026-12-22")], catchUps: ["2026-12-22"] })).toEqual({ good: 0, of: 1 });
    expect(count({ misses: [miss("2027-01-01")] })).toEqual({ good: 0, of: 1 });
  });

  // Break: the page and the flame telling two stories: a let go still counted once the call for its day is logged.
  it("a let go stops counting once you log a call for its day", () => {
    const letGo = (loggedSince: string[]): PromiseDay => ({ bubbleId: "a", day: "2026-12-29", state: "let_go", on: "2026-12-31", loggedSince });
    expect(count({ promises: [letGo([])] })).toEqual({ good: 0, of: 1 });
    expect(count({ promises: [letGo(["2026-12-29"])], catchUps: ["2026-12-29"] })).toEqual({ good: 1, of: 1 });
  });

  // Break: a late text counted as good because the missed due day was a promise's day too.
  it("a promise missed on the due day, then a late text, is one miss", () => {
    const misses = [{ ...miss("2026-12-30", null, "promise"), dueDayEndedOn: "2026-12-31" }];
    expect(count({ promises: [{ bubbleId: "a", day: "2026-12-30", state: "open" }], misses, catchUps: ["2026-12-31"] })).toEqual({ good: 0, of: 1 });
  });

  // Break: a promise still to come, or for today and not done yet, counted against you.
  it("leaves out a promise whose day hasn't passed", () => {
    expect(count({ promises: [{ bubbleId: "a", day: SAT, state: "open" }, { bubbleId: "b", day: "2027-01-09", state: "open" }] })).toEqual({ good: 0, of: 0 });
  });

  // Break: a window of another length. 90 days up to Jan 2 start on Oct 5.
  it("a miss leaves after 90 days", () => {
    expect(count({ misses: [miss("2026-10-05")] }).of).toBe(1);
    expect(count({ misses: [miss("2026-10-04")] }).of).toBe(0);
  });
});

// Break: the TestFlight app drawing a friend who is late as fine.
it("the old app's pips come from the tag", () => {
  expect([pipsOf("caught_up"), pipsOf("due"), pipsOf("drifting"), pipsOf("far_away")]).toEqual([5, 5, 2, 1]);
});
