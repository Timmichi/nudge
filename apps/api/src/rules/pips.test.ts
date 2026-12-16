import fc from "fast-check";
import { describe, expect, it } from "vitest";
import { pipsForDay, rhythmLoss, type FriendDay, type LossReason } from "./pips.js";
import type { RhythmFriend } from "./rhythm.js";
import { addDays } from "./today.js";

// Every expected answer is the spec's (nudge-rebuild-spec F7 "Each friend has five pips", Q34 a to e; F5 "If the
// rhythm runs out…", Q35 c), written out by hand.
const quiet: FriendDay = { pips: 3, losses: [], didSomething: false, progress: 0, madeUp: [] };
const broke = { reason: "broken_promise" as const, bubbleId: "soup" };

describe("pips for a settled day", () => {
  // Break: a broken promise costing nothing, or two pips for a promise broken as the rhythm ran out.
  it("takes one for a loss, one at most however many losses", () => {
    const both = pipsForDay({ ...quiet, losses: [broke, { reason: "rhythm_ran_out", bubbleId: null }] });
    expect(both.changes).toEqual([{ from: 3, to: 2, reason: "broken_promise", bubbleId: "soup" }]);
  });

  // "Up one for every three separate days you did anything for that friend." Break: a pip every day, or never.
  it("gives one on the third day you did something for them, and starts counting again", () => {
    expect(pipsForDay({ ...quiet, didSomething: true, progress: 1 })).toEqual({ changes: [], progress: 2 });
    // A day with nothing done doesn't count; at 5 there's no sixth.
    expect(pipsForDay({ ...quiet, progress: 2 })).toEqual({ changes: [], progress: 2 });
    expect(pipsForDay({ ...quiet, pips: 5, didSomething: true, progress: 2 }).changes).toEqual([]);
    expect(pipsForDay({ ...quiet, didSomething: true, progress: 2 })).toEqual({
      changes: [{ from: 3, to: 4, reason: "earned", bubbleId: null }],
      progress: 0,
    });
  });

  // Q34 e: "a day you broke a promise with a friend … doesn't count towards that friend's next pip. Their -1 still
  // happens." Break: the gain winning, or the day still counted.
  it("lets a loss beat a gain on the same day, and the day doesn't count", () => {
    const day = pipsForDay({ ...quiet, losses: [broke], didSomething: true, progress: 2 });
    expect(day.changes.map((c) => c.reason)).toEqual(["broken_promise"]);
    expect(day.progress).toBe(0);
    // At 1 nothing comes off, and the day still doesn't count.
    expect(pipsForDay({ ...quiet, pips: 1, losses: [broke], didSomething: true, progress: 2 })).toEqual({ changes: [], progress: 2 });
  });

  // "A broken promise made up cancels its own loss (F4); that isn't a gain, so the one-a-day limit never blocks it."
  it("gives a made-up promise its pip back, even beside another change that day", () => {
    const day = pipsForDay({ ...quiet, losses: [broke], madeUp: ["dinner"] });
    expect(day.changes).toEqual([
      { from: 3, to: 2, reason: "broken_promise", bubbleId: "soup" },
      { from: 2, to: 3, reason: "made_up", bubbleId: "dinner" },
    ]);
    const earned = pipsForDay({ ...quiet, pips: 4, didSomething: true, progress: 2, madeUp: ["dinner", "lunch"] });
    expect(earned.changes.map((c) => [c.reason, c.to])).toEqual([["earned", 5]]);
  });

  // "never below 1", "up to 5". Break: a limit missing.
  it("keeps pips between 1 and 5, whatever the day (property)", () => {
    const loss = fc.record({ reason: fc.constantFrom<LossReason>("broken_promise", "rhythm_ran_out", "overdue"), bubbleId: fc.constant(null) });
    const days = fc.record({
      pips: fc.integer({ min: 1, max: 5 }),
      losses: fc.array(loss, { maxLength: 3 }),
      didSomething: fc.boolean(),
      progress: fc.integer({ min: 0, max: 10 }),
      madeUp: fc.array(fc.uuid(), { maxLength: 3 }),
    });
    fc.assert(
      fc.property(days, (day) => {
        const { changes } = pipsForDay(day);
        for (const c of changes) {
          expect(c.to).toBeGreaterThanOrEqual(1);
          expect(c.to).toBeLessThanOrEqual(5);
        }
        // At most one change that isn't a make-up, and never down and up from the same day's gain and loss.
        expect(changes.filter((c) => c.reason !== "made_up").length).toBeLessThanOrEqual(1);
        if (day.losses.length > 0) expect(changes.some((c) => c.reason === "earned")).toBe(false);
      }),
    );
  });

  // "A broken promise made up cancels its own loss": each one gives a pip back, after the day's own change, up to 5.
  // Break: a make-up blocked by the day's loss or gain, or one giving two.
  it("gives each make-up one pip back after the day's own change, up to 5 (property)", () => {
    const day = fc.record({
      pips: fc.integer({ min: 1, max: 5 }),
      losses: fc.array(fc.constant(broke), { maxLength: 2 }),
      didSomething: fc.boolean(),
      progress: fc.integer({ min: 0, max: 5 }),
      madeUp: fc.uniqueArray(fc.uuid(), { maxLength: 4 }),
    });
    fc.assert(
      fc.property(day, (d) => {
        const { changes } = pipsForDay(d);
        const own = changes.filter((c) => c.reason !== "made_up");
        const made = changes.filter((c) => c.reason === "made_up");
        const after = own.at(-1)?.to ?? d.pips;
        expect(made.map((c) => c.bubbleId)).toEqual(d.madeUp.slice(0, Math.min(d.madeUp.length, 5 - after)));
        made.forEach((c, i) => {
          expect([c.from, c.to]).toEqual([after + i, after + i + 1]);
        });
      }),
    );
  });
});

describe("what a rhythm costs", () => {
  // Weekly with Noah, last caught up Dec 1: due Dec 8.
  const noah: RhythmFriend = {
    rhythmDays: 7, rhythmDueOn: null, nextRhythmDays: null, addedOn: "2026-11-01", lastCaughtUpOn: "2026-12-01",
    cancelledOn: [], breakStartedOn: null, breakUntil: null,
  };

  // Break: nothing on the due day, or a pip every day overdue.
  it("costs one on the due day, then one every rhythm length while overdue", () => {
    const due = "2026-12-08";
    expect([-7, -1, 0, 1, 6, 7, 14].map((n) => rhythmLoss(noah, addDays(due, n), []))).toEqual(
      [null, null, "rhythm_ran_out", null, null, "overdue", "overdue"],
    );
  });

  // Q34 b: "one more pip every rhythm length (at least 7 days)". Break: a 3-day rhythm losing a pip every 3 days.
  it("waits at least 7 days between overdue pips, and a monthly rhythm waits a month", () => {
    const often = { ...noah, rhythmDays: 3 };
    expect(rhythmLoss(often, "2026-12-07", [])).toBeNull();
    expect(rhythmLoss(often, "2026-12-11", [])).toBe("overdue");
    const monthly = { ...noah, rhythmDays: 30 };
    expect(rhythmLoss(monthly, "2026-12-31", [])).toBe("rhythm_ran_out");
    expect(rhythmLoss(monthly, "2027-01-07", [])).toBeNull();
    expect(rhythmLoss(monthly, "2027-01-30", [])).toBe("overdue");
  });

  // Q35 c: "a promise made for it covers it … no more pips come off until that promise's day". Break, and rhythm None
  // or a break taking pips.
  it("takes nothing while a promise covers it, with rhythm None, or on a break", () => {
    expect(rhythmLoss(noah, "2026-12-15", ["2026-12-18"])).toBeNull();
    expect(rhythmLoss(noah, "2026-12-15", ["2026-12-30"])).toBe("overdue");
    expect(rhythmLoss({ ...noah, rhythmDays: null }, "2026-12-08", [])).toBeNull();
    expect(rhythmLoss({ ...noah, breakStartedOn: "2026-12-05", breakUntil: null }, "2026-12-08", [])).toBeNull();
  });
});

describe("what a rhythm costs (property)", () => {
  // Q34 b: on the due day, then every rhythm length (at least 7 days) while overdue, and nothing while a promise on or
  // before the next pip's day covers it. Break: a pip off a day early or late, or one taken under a promise.
  it("takes a pip on the due day and every max(rhythm, 7) days after, never in between (property)", () => {
    fc.assert(
      fc.property(fc.integer({ min: 1, max: 60 }), fc.integer({ min: -30, max: 400 }), (rhythmDays, late) => {
        const friend: RhythmFriend = {
          rhythmDays, rhythmDueOn: null, nextRhythmDays: null, addedOn: "2026-11-01", lastCaughtUpOn: "2026-12-01",
          cancelledOn: [], breakStartedOn: null, breakUntil: null,
        };
        const due = addDays("2026-12-01", rhythmDays);
        const day = addDays(due, late);
        const step = Math.max(rhythmDays, 7);
        const expected = late === 0 ? "rhythm_ran_out" : late > 0 && late % step === 0 ? "overdue" : null;
        expect(rhythmLoss(friend, day, [])).toBe(expected);
        if (expected === "overdue") expect(rhythmLoss(friend, day, [addDays(day, 3)])).toBeNull();
      }),
    );
  });
});
