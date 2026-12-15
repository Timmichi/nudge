import fc from "fast-check";
import { describe, expect, it } from "vitest";
import { atStake, dayResult, flameOf, monthRing, nextMilestone, streakOf, wentUp, type DayResult, type Settled } from "./streak.js";
import { addDays } from "./today.js";

// Every expected answer is the spec's (nudge-rebuild-spec F7 "The streak counts…", "Never miss twice"; specs/008-stars-
// streak "The rules"), written out by hand.
const start = "2026-12-01";
const run = (...results: DayResult[]): Settled[] => results.map((result, i) => ({ day: addDays(start, i), result }));
const results = fc.array(fc.constantFrom<DayResult>("showed_up", "quiet", "missed"), { maxLength: 60 });

describe("a day's result", () => {
  // Break: a day with something left, or something broken, counted as cleared.
  it("is missed with anything unanswered or broken, however much was done", () => {
    expect(dayResult({ unanswered: 1, broken: 0, didSomething: true })).toBe("missed");
    expect(dayResult({ unanswered: 0, broken: 1, didSomething: true })).toBe("missed");
  });

  // Break: a cleared day with nothing done for anyone adding one, or counting as a miss.
  it("is showed up when cleared with something done for someone, and quiet when cleared with nothing done", () => {
    expect(dayResult({ unanswered: 0, broken: 0, didSomething: true })).toBe("showed_up");
    expect(dayResult({ unanswered: 0, broken: 0, didSomething: false })).toBe("quiet");
  });
});

describe("never miss twice", () => {
  // Break: one miss ending the streak, or adding to it.
  it("keeps the streak through one missed day, adding nothing, and shows it at risk", () => {
    expect(streakOf(run("showed_up", "showed_up", "missed"))).toMatchObject({ days: 2, atRisk: true });
    expect(streakOf(run("showed_up", "showed_up", "missed", "showed_up"))).toMatchObject({ days: 3, atRisk: false });
  });

  // Break: two misses in a row leaving the streak standing, or the loss not recorded for the lost sheet.
  it("starts over at 0 on a second missed day in a row", () => {
    const lost = streakOf(run("showed_up", "showed_up", "showed_up", "missed", "missed"));
    expect(lost).toMatchObject({ days: 0, best: 3, atRisk: false, lastLost: { on: addDays(start, 4), from: 3 } });
  });

  // Break: two misses with no streak to lose showing the lost sheet.
  it("loses nothing when two misses come with no streak", () => {
    expect(streakOf(run("missed", "missed")).lastLost).toBeNull();
  });

  // "A quiet day isn't a miss, so missed, quiet, missed is not two in a row." Break: quiet days counted as misses.
  it("doesn't count missed, quiet, missed as two in a row, and quiet days add nothing", () => {
    expect(streakOf(run("showed_up", "missed", "quiet", "missed")).days).toBe(1);
    expect(streakOf(run("showed_up", "quiet", "quiet", "showed_up")).days).toBe(2);
  });

  // "Misses are judged by date": a day with no row was quiet. Break: rows read in the order they settled.
  it("judges by date, whatever order the days settled in, and a day with no row is quiet", () => {
    const days = run("showed_up", "missed", "missed");
    expect(streakOf([...days].reverse()).days).toBe(0);
    const gap: Settled[] = [{ day: start, result: "showed_up" }, { day: addDays(start, 1), result: "missed" }, { day: addDays(start, 3), result: "missed" }];
    expect(streakOf(gap).days).toBe(1);
  });

  // "Days showed up … never goes down, even when the streak starts over." Break: it counting quiet days or resetting.
  it("counts days showed up, which never goes down", () => {
    expect(streakOf(run("showed_up", "quiet", "showed_up", "missed", "missed", "showed_up")).daysShowedUp).toBe(3);
  });

  // Break: a single miss, alone or anywhere, ever lowering the streak.
  it("never drops after a single miss (property)", () => {
    fc.assert(
      fc.property(results, (before) => {
        const days = run(...before);
        const then = streakOf(days);
        // A miss right after a miss is the second in a row; otherwise it's a single miss.
        if (then.atRisk || before.at(-1) === "missed") return;
        expect(streakOf(run(...before, "missed")).days).toBe(then.days);
      }),
    );
  });

  // Break: a run of two misses that doesn't end it.
  it("always ends on two misses in a row, and the best never goes down (property)", () => {
    fc.assert(
      fc.property(results, results, (before, after) => {
        const ended = streakOf(run(...before, "missed", "missed"));
        expect(ended.days).toBe(0);
        const later = streakOf(run(...before, "missed", "missed", ...after));
        expect(later.best).toBeGreaterThanOrEqual(streakOf(run(...before)).best);
      }),
    );
  });
});

describe("the chip", () => {
  // Break: the ring shown after a miss, or on a month with nothing yet.
  it("rings a month with settled days and no missed day", () => {
    const today = "2026-12-10";
    expect(monthRing(run("showed_up", "quiet"), today)).toBe(true);
    expect(monthRing(run("showed_up", "missed", "showed_up"), today)).toBe(false);
    // "A calendar month with no missed day" (CodeRabbit on #353): a quiet-only month counts, nothing settled yet doesn't.
    expect(monthRing(run("quiet"), today)).toBe(true);
    expect(monthRing([], today)).toBe(false);
    // Last month's miss doesn't take this month's ring.
    expect(monthRing([{ day: "2026-11-30", result: "missed" }, { day: "2026-12-01", result: "showed_up" }], today)).toBe(true);
  });

  // "Milestones are 3, 7, 14, 30, 50, 100, 200 and 365 days, then every 100." Break: a milestone skipped.
  it("names the next milestone and the one reached on the way up", () => {
    expect([0, 3, 13, 30, 50, 364, 365, 401].map(nextMilestone)).toEqual([3, 7, 14, 50, 100, 365, 400, 500]);
    expect(wentUp(49, 50)).toEqual({ from: 49, to: 50, milestone: 50 });
    expect(wentUp(5, 7)).toEqual({ from: 5, to: 7, milestone: 7 });
    expect(wentUp(7, 8)).toEqual({ from: 7, to: 8, milestone: null });
    expect(wentUp(8, 8)).toBeNull();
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

// Tim, 2026-12-15: "Settle by 8:40 PM to keep your 12-day streak" when settling that day as missed would end it.
// Break (CodeRabbit on #359): a showed-up day between waiting days left out, or a settled day counted as missed again.
describe("what's at stake on a waiting day", () => {
  it("counts the days between as they'll settle, and never a day already settled", () => {
    const waiting = ["2026-12-04", "2026-12-06", "2026-12-07"];
    const saturday = [{ day: "2026-12-05", result: "showed_up" as const }];
    expect(waiting.map((d) => atStake([], saturday, waiting, d))).toEqual([false, false, true]);
    expect(waiting.map((d) => atStake([], [], waiting, d))).toEqual([false, false, false]);
    expect(atStake(run("showed_up", "missed"), [], ["2026-12-03"], "2026-12-03")).toBe(true);
    // A row that came back to a settled day: that day's result can't change, here or under a later day.
    expect(atStake(run("showed_up", "missed", "missed"), [], ["2026-12-03"], "2026-12-03")).toBe(false);
    expect(atStake(run("showed_up", "showed_up"), [], ["2026-12-02", "2026-12-03"], "2026-12-03")).toBe(false);
  });
});
