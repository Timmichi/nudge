import { describe, expect, it } from "vitest";
import { groupOf, standingNow, statusOf } from "../src/modules/friends/standing.js";

// A friend's section on Friends and status line. The words are nudge-rebuild-spec section 3's; who comes first is
// specs/008-stars-streak "The tag": far away, drifting, then soonest due. Sunday 6 December 2026 is "today" throughout.
const sunday = { date: "2026-12-06", hour: 10 };
const friend = (
  rhythmDays: number | null,
  lastCaughtUpOn: string | null,
  addedOn = "2026-10-01",
  breakStartedOn: string | null = null,
  breakUntil: string | null = null,
) => ({ rhythmDays, lastCaughtUpOn, addedOn, breakStartedOn, breakUntil, rhythmDueOn: null, nextRhythmDays: null, cancelledOn: [] });

// The section of a friend nobody missed anything with.
const groupNow = (sam: ReturnType<typeof friend>) =>
  groupOf(standingNow(sam, { misses: [], lastCounted: sam.lastCaughtUpOn }, sunday.date), sunday.date);

describe("a friend's standing", () => {
  it.each([
    ["due today", friend(7, "2026-11-29"), "needs_you", "Rhythm due today"],
    ["due Wednesday", friend(7, "2026-12-02"), "this_week", "Rhythm due Wed"],
    ["due in exactly a week, shown by date", friend(7, "2026-12-06"), "this_week", "Rhythm due Dec 13"],
    ["due in 8 days", friend(30, "2026-11-14"), "everyone_else", "Rhythm due Dec 14"],
    ["no rhythm, never caught up", friend(null, null), "everyone_else", "No rhythm"],
    ["no rhythm, caught up", friend(null, "2026-12-03"), "everyone_else", "Caught up Dec 3"],
  ])("%s", (_case, sam, group, status) => {
    expect([groupNow(sam), statusOf(sam, sunday)]).toEqual([group, status]);
  });

  // Break: someone late from a promise left out of Needs you because their own due day is weeks away.
  it("a friend late from a promise needs you, however far off their due day", () => {
    const priya = friend(30, "2026-12-01");
    const missed = { day: "2026-12-05", reason: "promise" as const, bubbleId: "dinner", ended: null };
    const standing = standingNow(priya, { misses: [missed], lastCounted: "2026-12-01" }, sunday.date);
    expect(standing).toEqual({ tag: "drifting", daysLate: 1, dueOn: "2026-12-31" });
    expect(groupOf(standing, sunday.date)).toBe("needs_you");
  });

  it("says how many days overdue", () => {
    expect(statusOf(friend(14, "2026-11-20"), sunday)).toBe("Rhythm 2 days overdue");
    expect(statusOf(friend(7, "2026-11-28"), sunday)).toBe("Rhythm 1 day overdue");
  });

  it("says tonight from 6 pm on the due day until the day ends at 3 AM", () => {
    expect(statusOf(friend(7, "2026-11-29"), { date: "2026-12-06", hour: 18 })).toBe("Rhythm due tonight");
    expect(statusOf(friend(7, "2026-11-29"), { date: "2026-12-06", hour: 17 })).toBe("Rhythm due today");
    // 1 AM Monday is still Sunday's night: the day ends at 3 AM.
    expect(statusOf(friend(7, "2026-11-29"), { date: "2026-12-06", hour: 1 })).toBe("Rhythm due tonight");
  });

  // Break: a new friend's rhythm counting from nothing (always overdue) or never starting (never due).
  it("counts a new friend's rhythm from the day they were added", () => {
    expect(statusOf(friend(7, null, "2026-12-04"), sunday)).toBe("Rhythm due Fri");
    expect(statusOf(friend(7, null, "2026-11-25"), sunday)).toBe("Rhythm 4 days overdue");
  });
});

// Taking a break (specs/003-friends): never overdue while it lasts; afterwards the rhythm counts from the day it ended.
describe("a friend on a break", () => {
  it("is in the folded group, never overdue, with the day they're back", () => {
    const away = friend(7, "2026-10-01", "2026-10-01", "2026-12-01", "2027-01-05");
    expect([groupNow(away), statusOf(away, sunday)]).toEqual(["taking_a_break", "Taking a break until Jan 5"]);
    expect(statusOf(friend(7, null, "2026-10-01", "2026-12-01", null), sunday)).toBe("Taking a break");
  });

  // Break: counting from the last catch-up, so a friend comes back from a break already overdue.
  it("counts the rhythm again from the day the break ended", () => {
    // Weekly, last caught up in October; the break ended Friday the 4th, so due Friday the 11th.
    const back = friend(7, "2026-10-01", "2026-10-01", "2026-11-01", "2026-12-04");
    expect([groupNow(back), statusOf(back, sunday)]).toEqual(["this_week", "Rhythm due Fri"]);
  });

  // Break: the break's end standing in for a catch-up, so "Caught up" moves although nobody caught up.
  it("keeps the last catch-up for the status", () => {
    const noRhythm = friend(null, "2026-10-01", "2026-09-01", "2026-11-01", "2026-12-04");
    expect(statusOf(noRhythm, sunday)).toBe("Caught up Oct 1");
  });

  // A catch-up after the break ends counts from the catch-up.
  it("counts from a catch-up after the break", () => {
    expect(statusOf(friend(7, "2026-12-05", "2026-10-01", "2026-11-01", "2026-12-01"), sunday)).toBe(
      "Rhythm due Sat",
    );
  });

  it("is back on the day the break was until", () => {
    expect(groupNow(friend(null, null, "2026-10-01", "2026-11-01", "2026-12-06"))).toBe("everyone_else");
  });
});
