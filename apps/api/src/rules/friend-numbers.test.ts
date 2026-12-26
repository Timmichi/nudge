import { expect, it } from "vitest";
import { byNumbers, friendNumbers, rhythmWords, type NumbersOf, type Ranked } from "./friend-numbers.js";

// specs/010-nudge-agent/tools.md, friend_numbers: expected numbers worked out by hand from its rules, on Dec 22 2026.
const today = "2026-12-22";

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
  expect(friendNumbers({ done, promises }, today, 90)).toMatchObject({
    lastDid: "2026-12-19", lastMetUp: "2026-05-02", done: 2, metUp: 0, promises: { made: 2, kept: 1, broken: 1 },
  });
});

// Break: a friend with nothing on time yet first, or one you've never done anything with missing from "longest".
it("sorts by each number, ties by name", () => {
  const one = (name: string, some: Partial<Ranked>): Ranked => ({ ...friendNumbers({ done: [], promises: [] }, today, 90), name, addedOn: "2026-01-01", onTime: null, ...some });
  const all = [
    one("Noah", { done: 3, metUp: 0, lastDid: "2026-12-01", onTime: null }),
    one("Ana", { done: 1, metUp: 2, lastDid: "2026-11-01", onTime: { good: 9, of: 10 } }),
    one("Bea", { done: 3, metUp: 1, lastDid: null, onTime: { good: 13, of: 16 } }),
  ];
  const names = (sort: Parameters<typeof byNumbers>[0]) => [...all].sort(byNumbers(sort)).map((f) => f.name);
  expect(names("most_done")).toEqual(["Bea", "Noah", "Ana"]);
  expect(names("most_met_up")).toEqual(["Ana", "Bea", "Noah"]);
  expect(names("on_time")).toEqual(["Ana", "Bea", "Noah"]);
  expect(names("longest_since")).toEqual(["Bea", "Ana", "Noah"]);
});

it("says a rhythm as the app does", () => {
  expect([7, 14, 10, null].map(rhythmWords)).toEqual(["every week", "every 2 weeks", "every 10 days", "none"]);
});
