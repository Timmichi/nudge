import { describe, expect, it } from "vitest";
import { standingOf, todayIn } from "../src/modules/friends/standing.js";

// Where a friend stands, from nudge-rebuild-spec F2 ("Who needs you": Needs you is overdue or due today, This week is
// due in the next 7 days) and the on-screen words in section 3. Sunday 6 December 2026 is "today" throughout.
const sunday = { date: "2026-12-06", hour: 10 };
const friend = (
  rhythmDays: number | null,
  lastCaughtUpOn: string | null,
  addedOn = "2026-10-01",
  breakStartedOn: string | null = null,
  breakUntil: string | null = null,
) => ({ name: "Sam", rhythmDays, lastCaughtUpOn, addedOn, breakStartedOn, breakUntil });

describe("a friend's standing", () => {
  it.each([
    ["2 days overdue", friend(14, "2026-11-20"), "needs_you", "Rhythm 2 days overdue"],
    ["1 day overdue", friend(7, "2026-11-28"), "needs_you", "Rhythm 1 day overdue"],
    ["due today", friend(7, "2026-11-29"), "needs_you", "Rhythm due today"],
    ["due Wednesday", friend(7, "2026-12-02"), "this_week", "Rhythm due Wed"],
    ["due in exactly a week, shown by date", friend(7, "2026-12-06"), "this_week", "Rhythm due Dec 13"],
    ["due in 8 days", friend(30, "2026-11-14"), "everyone_else", "Rhythm due Dec 14"],
    ["no rhythm, never caught up", friend(null, null), "everyone_else", "No rhythm"],
    ["no rhythm, caught up", friend(null, "2026-12-03"), "everyone_else", "Caught up Dec 3"],
  ])("%s", (_case, sam, group, status) => {
    expect(standingOf(sam, sunday)).toMatchObject({ group, status });
  });

  it("says tonight from 6 pm on the due day", () => {
    expect(standingOf(friend(7, "2026-11-29"), { date: "2026-12-06", hour: 18 }).status).toBe("Rhythm due tonight");
    expect(standingOf(friend(7, "2026-11-29"), { date: "2026-12-06", hour: 17 }).status).toBe("Rhythm due today");
  });

  // Break: a new friend's rhythm counting from nothing (always overdue) or never starting (never due).
  it("counts a new friend's rhythm from the day they were added", () => {
    expect(standingOf(friend(7, null, "2026-12-04"), sunday).status).toBe("Rhythm due Fri");
    expect(standingOf(friend(7, null, "2026-11-25"), sunday).status).toBe("Rhythm 4 days overdue");
  });

  it("puts the longest overdue first, and the longest since caught up first in everyone else", () => {
    const rank = (sam: ReturnType<typeof friend>) => standingOf(sam, sunday).rank;
    expect(rank(friend(7, "2026-11-20"))).toBeLessThan(rank(friend(7, "2026-11-27")));
    expect(rank(friend(null, "2026-09-01"))).toBeLessThan(rank(friend(null, "2026-11-01")));
  });
});

// Taking a break (specs/003-friends): never overdue while it lasts; afterwards the rhythm counts from the day it ended.
describe("a friend on a break", () => {
  it("is in the folded group, never overdue, with the day they're back", () => {
    expect(standingOf(friend(7, "2026-10-01", "2026-10-01", "2026-12-01", "2027-01-05"), sunday)).toMatchObject({
      group: "taking_a_break",
      status: "Taking a break until Jan 5",
    });
    expect(standingOf(friend(7, null, "2026-10-01", "2026-12-01", null), sunday).status).toBe("Taking a break");
  });

  // Break: counting from the last catch-up, so a friend comes back from a break already overdue.
  it("counts the rhythm again from the day the break ended", () => {
    // Weekly, last caught up in October; the break ended Friday the 4th, so due Friday the 11th.
    expect(standingOf(friend(7, "2026-10-01", "2026-10-01", "2026-11-01", "2026-12-04"), sunday)).toMatchObject({
      group: "this_week",
      status: "Rhythm due Fri",
    });
  });

  // Break: the break's end standing in for a catch-up, so "Caught up" and the order move although nobody caught up.
  it("keeps the last catch-up for the status and the order", () => {
    const noRhythm = friend(null, "2026-10-01", "2026-09-01", "2026-11-01", "2026-12-04");
    expect(standingOf(noRhythm, sunday)).toMatchObject({ status: "Caught up Oct 1" });
    const seenInNovember = friend(null, "2026-11-15");
    expect(standingOf(noRhythm, sunday).rank).toBeLessThan(standingOf(seenInNovember, sunday).rank);
  });

  // A catch-up after the break ends counts from the catch-up.
  it("counts from a catch-up after the break", () => {
    expect(standingOf(friend(7, "2026-12-05", "2026-10-01", "2026-11-01", "2026-12-01"), sunday).status).toBe(
      "Rhythm due Sat",
    );
  });

  it("is back on the day the break was until", () => {
    expect(standingOf(friend(null, null, "2026-10-01", "2026-11-01", "2026-12-06"), sunday).group).toBe("everyone_else");
  });
});

// Break: working "today" out in UTC, which for someone in Tokyo or Los Angeles is the wrong day for hours each day.
describe("today in your time zone", () => {
  it("is the local date and hour", () => {
    const now = new Date("2026-12-06T23:30:00Z");
    expect(todayIn("Asia/Tokyo", now)).toEqual({ date: "2026-12-07", hour: 8 });
    expect(todayIn("America/Los_Angeles", now)).toEqual({ date: "2026-12-06", hour: 15 });
  });
});
