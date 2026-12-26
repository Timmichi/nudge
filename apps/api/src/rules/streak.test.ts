import fc from "fast-check";
import { describe, expect, it } from "vitest";
import { flameOf, isMilestone, nextMilestone, wentUp } from "./streak.js";

// Every expected answer is the spec's (nudge-rebuild-spec F7; specs/008-stars-streak), written out by hand.

describe("the chip (properties)", () => {
  // Break: a milestone skipped on a jump of several days, or a later one named next.
  it("names a milestone on the way up exactly when one lies between, and the next is the first above (property)", () => {
    fc.assert(
      fc.property(fc.integer({ min: 0, max: 1200 }), fc.integer({ min: 0, max: 40 }), (from, by) => {
        const up = wentUp(from, from + by);
        if (by === 0) {
          expect(up).toBeNull();
          return;
        }
        const passed = Array.from({ length: by }, (_, i) => from + 1 + i).filter(isMilestone);
        expect(up).toEqual({ from, to: from + by, milestone: passed.at(-1) ?? null });
        const next = nextMilestone(from);
        expect(next).toBeGreaterThan(from);
        expect(isMilestone(next)).toBe(true);
        for (let d = from + 1; d < next; d += 1) expect(isMilestone(d)).toBe(false);
      }),
    );
  });
});

describe("the chip", () => {
  // "Milestones are 3, 7, 14, 30, 50, 100, 200 and 365 days, then every 100." Break: a milestone skipped.
  it("names the next milestone and the one reached on the way up", () => {
    expect([0, 3, 13, 30, 50, 364, 365, 401].map(nextMilestone)).toEqual([3, 7, 14, 50, 100, 365, 400, 500]);
    expect(wentUp(49, 50)).toEqual({ from: 49, to: 50, milestone: 50 });
    expect(wentUp(5, 7)).toEqual({ from: 5, to: 7, milestone: 7 });
    expect(wentUp(7, 8)).toEqual({ from: 7, to: 8, milestone: null });
    expect(wentUp(8, 8)).toBeNull();
    // Out, then started again: 1, and later 7 again. An Undo of the 7th day only waits for it to come back.
    expect(wentUp(22, 1)).toEqual({ from: 0, to: 1, milestone: null });
    expect(wentUp(22, 7)).toEqual({ from: 0, to: 7, milestone: 7 });
    expect([wentUp(22, 0), wentUp(7, 6), wentUp(7, 7)]).toEqual([null, null, null]);
    // After 365, every 100: 400 and 500 are, 300 (before 365) and 450 aren't.
    expect([wentUp(299, 300), wentUp(399, 400), wentUp(449, 450)].map((u) => u?.milestone)).toEqual([null, 400, null]);
  });

  // "A smaller starter flame for days 0 to 6, orange from 7, gold from 30, blue from 100, violet from 365."
  it("colours the flame by the streak", () => {
    expect([0, 6, 7, 29, 30, 99, 100, 364, 365].map(flameOf)).toEqual(
      ["starter", "starter", "orange", "orange", "gold", "gold", "blue", "blue", "violet"],
    );
  });
});
