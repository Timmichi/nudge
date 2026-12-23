import { describe, expect, it } from "vitest";
import { byNumbers, friendNumbers, rhythmWords, type NumbersOf, type Ranked } from "./friend-numbers.js";
import type { RhythmFriend } from "./rhythm.js";
import { addDays } from "./today.js";

// specs/010-nudge-agent/tools.md, friend_numbers: expected numbers worked out by hand from its rules, on Dec 22 2026.
const today = "2026-12-22";
const weekly: RhythmFriend = { rhythmDays: 7, rhythmDueOn: null, nextRhythmDays: null, addedOn: "2026-01-01", lastCaughtUpOn: null, cancelledOn: [], breakStartedOn: null, breakUntil: null };
const kept = (friend: Partial<RhythmFriend>, days: string[] = []) => {
  const done: NumbersOf["done"] = days.map((on) => ({ on, countsAs: "call" }));
  return friendNumbers({ friend: { ...weekly, ...friend }, done, promises: [] }, today, 90).rhythmKept;
};
// Every `step` days back from `last`, past the window's start.
const every = (step: number, last: string) => Array.from({ length: Math.ceil(110 / step) }, (_, i) => addDays(last, -step * i));

describe("how much of the time their rhythm was kept", () => {
  // Break: a day judged by catch-ups that came after it, or the due day itself counted as overdue.
  it("counts the days it wasn't overdue", () => {
    expect(kept({}, every(6, today))).toEqual({ days: 90, of: 90 });
    // Last caught up Dec 5: due Dec 12, so overdue Dec 13 to 22, 10 days.
    expect(kept({}, every(6, "2026-12-05"))).toEqual({ days: 80, of: 90 });
    expect(kept({ rhythmDays: null }, every(6, today))).toBeNull();
  });

  // Break: a new friend judged on days before you added them, or a break's days counted either way.
  it("leaves out days before they were added and on a break", () => {
    expect(kept({ addedOn: "2026-12-13" })).toEqual({ days: 8, of: 10 });
    expect(kept({ breakStartedOn: "2026-12-01", breakUntil: null }, every(6, "2026-11-30"))).toEqual({ days: 68, of: 68 });
    // Back Dec 11: 10 days out, then the rhythm runs from Dec 11 and is overdue Dec 19 to 22.
    expect(kept({ breakStartedOn: "2026-12-01", breakUntil: "2026-12-11" }, every(6, "2026-11-30"))).toEqual({ days: 76, of: 80 });
    expect(kept({ addedOn: "2026-12-01", breakStartedOn: "2026-12-01" })).toBeNull();
  });

  // Break: "Sam cancelled" not restarting the clock, or a changed rhythm's new due day covering old overdue days.
  it("counts their cancels and a changed rhythm as the rhythm does", () => {
    expect(kept({ cancelledOn: ["2026-12-11"] }, every(6, "2026-12-05"))).toEqual({ days: 86, of: 90 });
    // Caught up Oct 1 and Dec 5 only: overdue Sep 24 to 30 (7 days, added Jan 1) and Oct 9 to Dec 4 (57). Due Dec 25
    // since the change: nothing after.
    expect(kept({ rhythmDueOn: "2026-12-25", lastCaughtUpOn: "2026-12-05" }, ["2026-10-01"])).toEqual({ days: 26, of: 90 });
  });
});

// Break: two things on one day counted as two times, or the last time lost because it's before the window.
it("counts days you did something, meet-ups apart, and the last of each ever", () => {
  const done: NumbersOf["done"] = [
    { on: "2026-05-02", countsAs: "meet_up" },
    { on: "2026-12-01", countsAs: "call" },
    { on: "2026-12-01", countsAs: "text" },
    { on: "2026-12-19", countsAs: "text" },
  ];
  const promises: NumbersOf["promises"] = [
    { day: "2026-12-01", outcome: "kept" },
    { day: "2026-12-02", outcome: "broken" },
    { day: "2026-05-02", outcome: "kept" },
  ];
  expect(friendNumbers({ friend: weekly, done, promises }, today, 90)).toMatchObject({
    lastDid: "2026-12-19", lastMetUp: "2026-05-02", done: 2, metUp: 0, promises: { made: 2, kept: 1, broken: 1 },
  });
});

// Break: a friend with no rhythm first in "best kept", or one you've never done anything with missing from "longest".
it("sorts by each number, ties by name", () => {
  const one = (name: string, some: Partial<Ranked>): Ranked => ({ ...friendNumbers({ friend: weekly, done: [], promises: [] }, today, 90), name, addedOn: "2026-01-01", ...some });
  const all = [
    one("Noah", { done: 3, metUp: 0, lastDid: "2026-12-01", rhythmKept: null }),
    one("Ana", { done: 1, metUp: 2, lastDid: "2026-11-01", rhythmKept: { days: 9, of: 10 } }),
    one("Bea", { done: 3, metUp: 1, lastDid: null, rhythmKept: { days: 45, of: 90 } }),
  ];
  const names = (sort: Parameters<typeof byNumbers>[0]) => [...all].sort(byNumbers(sort)).map((f) => f.name);
  expect(names("most_done")).toEqual(["Bea", "Noah", "Ana"]);
  expect(names("most_met_up")).toEqual(["Ana", "Bea", "Noah"]);
  expect(names("rhythm_kept")).toEqual(["Ana", "Bea", "Noah"]);
  expect(names("longest_since")).toEqual(["Bea", "Ana", "Noah"]);
});

it("says a rhythm as the app does", () => {
  expect([7, 14, 10, null].map(rhythmWords)).toEqual(["every week", "every 2 weeks", "every 10 days", "none"]);
});
