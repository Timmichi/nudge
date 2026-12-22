import { describe, expect, it } from "vitest";
import { isPatternKey, patternsFor, type Answered } from "./patterns.js";

// specs/015-notes, "What Nudge knows": patterns counted by code from done, skipped and expired bubbles in the last 90
// days, never guessed by the AI; a removed one is never shown again. Thresholds as agreed for S6 (2026-12-21). Today
// is Mon Dec 21 2026; Dec 19 and Dec 12 are Saturdays.
const today = "2026-12-21";
const done = (countsAs: Answered["countsAs"], on: string): Answered => ({ countsAs, state: "done", on });
const skipped = (countsAs: Answered["countsAs"], on: string): Answered => ({ countsAs, state: "skipped", on });

describe("patternsFor", () => {
  // Break: the share counted wrong, or a pattern from fewer than 4 catch-ups.
  it("says You mostly text Priya when most of 4 or more catch-ups were texts", () => {
    const rows = [done("text", "2026-12-18"), done("text", "2026-12-10"), done("text", "2026-11-30"), done("call", "2026-11-20")];
    expect(patternsFor(rows, "Priya", [], today)).toEqual([{ key: "mostly:text", text: "You mostly text Priya" }]);
    expect(patternsFor(rows.slice(0, 3), "Priya", [], today)).toEqual([]);
  });

  // Break: half counted as most, so 2 texts and 2 calls says "mostly".
  it("says nothing when no kind is more than half", () => {
    const rows = [done("text", "2026-12-18"), done("text", "2026-12-10"), done("call", "2026-11-30"), done("call", "2026-11-20")];
    expect(patternsFor(rows, "Priya", [], today)).toEqual([]);
  });

  // Break: rows from before the 90 days counted.
  it("counts only the last 90 days", () => {
    // Sep 22 is 90 days before Dec 21: counted. Sep 21 is 91 days before: not.
    const recent = [done("call", "2026-12-18"), done("call", "2026-11-11"), done("call", "2026-10-01")];
    expect(patternsFor([...recent, done("call", "2026-09-22")], "Noah", [], today)).toEqual([
      { key: "mostly:call", text: "You mostly call Noah" },
    ]);
    expect(patternsFor([...recent, done("call", "2026-09-21")], "Noah", [], today)).toEqual([]);
  });

  // Break: "Usually Saturdays" from done days spread over the week, from skipped ones, or from one busy Saturday.
  it("says Usually Saturdays when most catch-ups were on a Saturday", () => {
    const rows = [done("think_of_them", "2026-12-19"), done("give", "2026-12-12"), done("help", "2026-12-05"), done("play", "2026-12-02")];
    expect(patternsFor(rows, "Priya", [], today)).toEqual([{ key: "usually:saturday", text: "Usually Saturdays" }]);
    // Several catch-ups on one Saturday are one Saturday: Sat Dec 19 three times and Tue Dec 15 isn't "usually".
    const oneSaturday = [done("text", "2026-12-19"), done("call", "2026-12-19"), done("give", "2026-12-19"), done("help", "2026-12-15")];
    expect(patternsFor(oneSaturday, "Priya", [], today)).toEqual([]);
    const skippedSaturdays = [...rows.slice(0, 3).map((r) => ({ ...r, state: "skipped" as const })), done("play", "2026-12-02")];
    expect(patternsFor(skippedSaturdays, "Priya", [], today)).toEqual([]);
  });

  // Break: skips counted from fewer than 3, or when calls mostly happen anyway.
  it("says You often skip calls with Priya when 3 or more calls were skipped or let expire, at least half of them", () => {
    const skips = [skipped("call", "2026-12-18"), { countsAs: "call" as const, state: "expired" as const, on: "2026-12-11" }, skipped("call", "2026-12-04")];
    expect(patternsFor([...skips, done("call", "2026-11-27"), done("call", "2026-11-20")], "Priya", [], today)).toEqual([
      { key: "skips:call", text: "You often skip calls with Priya" },
    ]);
    // 3 skipped of 7 calls: under half.
    const most = [done("call", "2026-11-27"), done("call", "2026-11-19"), done("call", "2026-11-10"), done("call", "2026-11-02")];
    expect(patternsFor([...skips, ...most], "Priya", [], today).map((p) => p.key)).toEqual(["mostly:call"]);
    expect(patternsFor(skips.slice(0, 2), "Priya", [], today)).toEqual([]);
  });

  // Break: a removed pattern shown again (spec: "never shown or sent again").
  it("leaves out patterns you removed", () => {
    const rows = [done("text", "2026-12-19"), done("text", "2026-12-12"), done("text", "2026-12-05"), done("text", "2026-11-28")];
    expect(patternsFor(rows, "Priya", [], today).map((p) => p.key)).toEqual(["mostly:text", "usually:saturday"]);
    expect(patternsFor(rows, "Priya", ["mostly:text"], today)).toEqual([{ key: "usually:saturday", text: "Usually Saturdays" }]);
  });

  // Break: "You mostly think of them Priya": kinds with no plain sentence shown.
  it("names only texts, calls and meetups in a sentence", () => {
    const rows = [done("give", "2026-12-18"), done("give", "2026-12-10"), done("give", "2026-11-30"), done("give", "2026-11-20")];
    expect(patternsFor(rows, "Priya", [], today)).toEqual([]);
    const meetups = rows.map((r) => ({ ...r, countsAs: "meet_up" as const }));
    expect(patternsFor(meetups, "Priya", [], today)).toEqual([{ key: "mostly:meet_up", text: "You mostly meet up with Priya" }]);
  });
});

describe("isPatternKey", () => {
  // Break: DELETE taking any text into hidden_patterns.
  it("takes only the three kinds of key", () => {
    expect(["mostly:text", "skips:meet_up", "usually:sunday"].every(isPatternKey)).toBe(true);
    expect(["mostly:give", "often:call", "usually:someday", "mostly:text:x", ""].some(isPatternKey)).toBe(false);
  });
});
