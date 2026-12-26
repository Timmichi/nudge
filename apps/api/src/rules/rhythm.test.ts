import { describe, expect, it } from "vitest";
import { todayFor } from "./day.js";
import {
  afterBreak,
  nextRhythmNudge,
  changeRhythm,
  daysOverdue,
  dueBubbleShows,
  renew,
  renewsRhythm,
  standsIn,
  stretchOf,
  type RhythmFriend,
} from "./rhythm.js";

// specs/006-nudges "The rules" and its worked example: Noah weekly, last caught up Mon Dec 7, so due Mon Dec 14.
// Every expected day below is worked out from the spec's rules by hand.
const noah: RhythmFriend = {
  rhythmDays: 7,
  rhythmDueOn: null,
  nextRhythmDays: null,
  addedOn: "2026-10-01",
  lastCaughtUpOn: "2026-12-07",
  cancelledOn: [],
  breakStartedOn: null,
  breakUntil: null,
};
const withNoah = (changes: Partial<RhythmFriend>): RhythmFriend => ({ ...noah, ...changes });
const stretch = (friend: RhythmFriend, today: string) => {
  const s = stretchOf(friend, today);
  if (s === null) throw new Error("expected a running rhythm");
  return s;
};

describe("the due day", () => {
  // Break: counting from the wrong day.
  it("is the last catch-up plus the rhythm", () => {
    expect(stretchOf(noah, "2026-12-08")).toEqual({ start: "2026-12-07", dueOn: "2026-12-14" });
    const twoWeeks = withNoah({ rhythmDays: 14, lastCaughtUpOn: "2026-12-01" });
    expect(stretch(twoWeeks, "2026-12-02")).toMatchObject({ dueOn: "2026-12-15" });
    const monthly = withNoah({ rhythmDays: 30, lastCaughtUpOn: "2026-12-01" });
    expect(stretch(monthly, "2026-12-02")).toMatchObject({ dueOn: "2026-12-31" });
  });

  // Break: a daily rhythm due the day its clock starts, so Did it never closes its nudge.
  it("is tomorrow for a daily rhythm caught up today", () => {
    expect(stretch(withNoah({ rhythmDays: 1 }), "2026-12-07")).toMatchObject({ dueOn: "2026-12-08" });
    expect(renew(withNoah({ rhythmDays: 1 }), "2026-12-08", "catch_up", "2026-12-08").nudge).toBe("close");
  });

  // Break: counting from the last catch-up alone, so a friend added (or a break ended) later is due at once.
  it("counts from the latest of the last catch-up, the day you added them and a break's end", () => {
    expect(stretch(withNoah({ lastCaughtUpOn: null, addedOn: "2026-12-09" }), "2026-12-10").dueOn).toBe("2026-12-16");
    const backFromBreak = withNoah({ lastCaughtUpOn: "2026-11-20", breakStartedOn: "2026-12-01", breakUntil: "2026-12-10" });
    // Break: no pause during a break, so Noah is overdue while you're taking one.
    expect(stretchOf(backFromBreak, "2026-12-05")).toBeNull();
    expect(stretch(backFromBreak, "2026-12-10").dueOn).toBe("2026-12-17");
    expect(stretchOf(withNoah({ breakStartedOn: "2026-12-01", breakUntil: null }), "2026-12-20")).toBeNull();
    expect(stretchOf(withNoah({ rhythmDays: null }), "2026-12-08")).toBeNull();
  });

  // Break: reading the server's date instead of your own. At 23:30 UTC on Dec 14 it's 8:30 AM Dec 15 in Tokyo and
  // 3:30 PM Dec 14 in Los Angeles: the same Noah is a day overdue for one and due today for the other.
  it("follows your own time zone", () => {
    const now = new Date("2026-12-14T23:30:00Z");
    const tokyo = todayFor({ timeZone: "Asia/Tokyo" }, now).date;
    const losAngeles = todayFor({ timeZone: "America/Los_Angeles" }, now).date;
    expect(daysOverdue(stretch(noah, tokyo), tokyo)).toBe(1);
    expect(daysOverdue(stretch(noah, losAngeles), losAngeles)).toBe(0);
  });
});

describe('"Sam cancelled"', () => {
  // Break: every cancel restarting the clock, so cancelling every week keeps a rhythm going with no catch-up.
  it("renews the rhythm once in a row; a second in a row lets it run out", () => {
    const once = withNoah({ lastCaughtUpOn: "2026-12-01", cancelledOn: ["2026-12-05"] });
    expect(stretch(once, "2026-12-06").dueOn).toBe("2026-12-12");
    const twice = withNoah({ lastCaughtUpOn: "2026-12-01", cancelledOn: ["2026-12-10", "2026-12-05"] });
    expect(stretch(twice, "2026-12-11").dueOn).toBe("2026-12-12");
    // A catch-up between them makes the next cancel count again.
    const again = withNoah({ lastCaughtUpOn: "2026-12-11", cancelledOn: ["2026-12-05", "2026-12-10", "2026-12-15"] });
    expect(stretch(again, "2026-12-16").dueOn).toBe("2026-12-22");
  });

  // Break: a "more often" due day outliving the cancel that restarted the clock. Monthly from Nov 24 (due Dec 24),
  // weekly from Dec 20 (still due Dec 24); then the check-in records Sam cancelling on Dec 15: weekly from Dec 15.
  it("starts the clock again like a catch-up, and a second in a row changes nothing", () => {
    const monthly = withNoah({ rhythmDays: 30, lastCaughtUpOn: "2026-11-24" });
    const weekly = { ...monthly, ...changeRhythm(monthly, "2026-12-20", 7) };
    expect(stretch(weekly, "2026-12-20").dueOn).toBe("2026-12-24");
    const cancelled = renew(weekly, "2026-12-15", "cancelled", "2026-12-20");
    expect(cancelled.nudge).toBe("close");
    expect(stretch(cancelled.friend, "2026-12-20").dueOn).toBe("2026-12-22");
    expect(renew(cancelled.friend, "2026-12-19", "cancelled", "2026-12-20").nudge).toBe("unchanged");
  });
});

// Noah's break starts on Sat Dec 12, with a nudge open. Back on Mon Dec 21: the new stretch is due Mon Dec 28
// (specs/003-friends "Taking a break from a friend").
describe("an open rhythm nudge after a break", () => {
  const back = withNoah({ breakStartedOn: "2026-12-12", breakUntil: "2026-12-21" });
  const opened = { day: "2026-12-12", dueOn: "2026-12-14" };
  it.each([
    ["the day they're back", back, opened, "2026-12-21", { day: "2026-12-28", dueOn: "2026-12-28" }],
    // Break: a day already gone, so it's on no board.
    ["found late, once he's late again", back, opened, "2026-12-29", { day: "2026-12-29", dueOn: "2026-12-28" }],
    ["overdue before the break", { ...back, breakStartedOn: "2026-12-16" }, { day: "2026-12-15", dueOn: "2026-12-14" }, "2026-12-21", { day: "2026-12-28", dueOn: "2026-12-28" }],
    ["still on the break", back, opened, "2026-12-20", null],
    ["Until I'm ready", { ...back, breakUntil: null }, opened, "2026-12-21", null],
    ["with rhythm None", { ...back, rhythmDays: null }, opened, "2026-12-21", null],
    ["already on the new stretch", back, { day: "2026-12-28", dueOn: "2026-12-28" }, "2026-12-27", null],
    // Weekly now, chosen during the break, so due the same day as before it. Break: the old day kept, on no board for good.
    ["due the same day as before the break", back, { day: "2026-12-12", dueOn: "2026-12-28" }, "2026-12-21", { day: "2026-12-28", dueOn: "2026-12-28" }],
    ["moved to today the day they're back", back, { day: "2026-12-21", dueOn: "2026-12-28" }, "2026-12-22", null],
    ["caught up since the break", { ...back, lastCaughtUpOn: "2026-12-23" }, opened, "2026-12-24", null],
    ["left open the day before the break", { ...back, breakStartedOn: "2026-12-13" }, opened, "2026-12-21", { day: "2026-12-28", dueOn: "2026-12-28" }],
    ["never on a break", noah, opened, "2026-12-21", null],
  ])("%s", (_name, friend, nudge, today, dates) => {
    expect(afterBreak(friend, nudge, today)).toEqual(dates);
  });
});

// specs/008-stars-streak, "Due days and being late" and "The bubbles". Leo is due Wed Dec 16.
describe('when "Catch up with Leo" shows', () => {
  const due = "2026-12-16";
  const nothing = { otherBubbleToday: false, promisedForDueDay: false };
  const other = { ...nothing, otherBubbleToday: true };
  // Break: showing it early, dropping it once he's late, or a second bubble for him on the due day.
  it("comes on the due day when he has no other bubble there, and stays while he's late", () => {
    expect(dueBubbleShows(due, "2026-12-15", nothing)).toBe(false);
    expect(dueBubbleShows(due, due, nothing)).toBe(true);
    expect(dueBubbleShows(due, due, other)).toBe(false);
    expect(dueBubbleShows(due, "2026-12-17", nothing)).toBe(true);
    expect(dueBubbleShows(due, "2026-12-17", other)).toBe(true);
  });

  // "One missed day is never two misses." Break: Thursday asking about both Wednesday's promise and Wednesday.
  it("leaves a missed promise for the due day to be asked about alone", () => {
    expect(dueBubbleShows(due, "2026-12-17", { otherBubbleToday: true, promisedForDueDay: true })).toBe(false);
  });

  // "You promise a call on Friday: Leo is late on Thursday." Break: Friday's promise hiding him, or one that has
  // passed still standing in.
  it("a promise from today to the due day stands in; a later one, or one whose day has gone, doesn't", () => {
    expect(standsIn(due, "2026-12-14", "2026-12-14")).toBe(true);
    expect(standsIn(due, due, "2026-12-14")).toBe(true);
    expect(standsIn(due, "2026-12-18", "2026-12-14")).toBe(false);
    expect(standsIn(due, "2026-12-13", "2026-12-14")).toBe(false);
  });
});

// "When will you nudge me about Noah?" (specs/010-nudge-agent, "Answers about Nudge itself").
describe("the next rhythm nudge", () => {
  const next = (today: string, more: Partial<Parameters<typeof nextRhythmNudge>[2]> = {}, friend = noah) =>
    nextRhythmNudge(friend, today, { madeFor: today, openOn: null, openDueOn: null, promised: [], behindAnother: false, ...more });

  // Break: giving the due day for the day the nudge comes, or a day whose nudges are made already.
  it("comes on the due day, or the next night once that has gone by", () => {
    expect(next("2026-12-09")).toEqual({ on: "2026-12-14", made: false });
    // Not there on the 14th, whose nudges are made: tomorrow's are next.
    expect(next("2026-12-14")).toEqual({ on: "2026-12-15", made: false });
    // Today's nudges aren't made yet, so it isn't on Today.
    expect(next("2026-12-14", { madeFor: "2026-12-13" })).toEqual({ on: "2026-12-14", made: false });
    expect(next("2026-12-14", { madeFor: null })).toEqual({ on: "2026-12-14", made: false });
  });

  // Break: promising a second one while the first waits on Today, or saying one the server made early is there already.
  it("is the open one: today until it's answered, or its due day while that's ahead", () => {
    const open = (day: string) => ({ openOn: day, openDueOn: "2026-12-14" });
    expect(next("2026-12-14", open("2026-12-14"))).toEqual({ on: "2026-12-14", made: true });
    expect(next("2026-12-16", open("2026-12-14"))).toEqual({ on: "2026-12-16", made: true });
    expect(next("2026-12-12", open("2026-12-12"))).toEqual({ on: "2026-12-14", made: true });
  });

  // specs/003-friends, "Taking a break from a friend": one a break hid comes back on the new stretch's day. Break: its
  // old day named, before the nightly job has moved it, also when the break began after that day.
  it("comes back after a break on the new stretch's due day", () => {
    const left = { openOn: "2026-12-05", openDueOn: "2026-12-07" };
    const after = (breakStartedOn: string) => nextRhythmNudge({ ...noah, breakStartedOn, breakUntil: "2026-12-11" }, "2026-12-12", { madeFor: "2026-12-12", promised: [], behindAnother: false, ...left });
    expect(after("2026-12-05")).toEqual({ on: "2026-12-18", made: true });
    expect(after("2026-12-06")).toEqual({ on: "2026-12-18", made: true });
  });

  // Break: saying it's on Today while Noah's birthday nudge shows there in its place.
  it("waits behind another bubble of theirs", () => {
    const open = { openOn: "2026-12-14", openDueOn: "2026-12-14", behindAnother: true };
    expect(next("2026-12-14", open)).toEqual({ none: "behind another" });
  });

  // Break: promising a nudge Today hides, or letting a promise after the due day, or one whose day has gone, hide it.
  it("doesn't come while a promise stands in for it", () => {
    expect(next("2026-12-09", { promised: ["2026-12-13"] })).toEqual({ coveredBy: "2026-12-13" });
    expect(next("2026-12-12", { openOn: "2026-12-12", promised: ["2026-12-14", "2026-12-13"] })).toEqual({ coveredBy: "2026-12-14" });
    expect(next("2026-12-09", { promised: ["2026-12-18"] })).toEqual({ on: "2026-12-14", made: false });
    expect(next("2026-12-09", { promised: ["2026-12-05"] })).toEqual({ on: "2026-12-14", made: false });
  });

  // Break: a day given for a friend Nudge won't nudge you about.
  it("is none with no rhythm or on a break, and says which", () => {
    expect(next("2026-12-09", {}, withNoah({ rhythmDays: null }))).toEqual({ none: "no rhythm" });
    expect(next("2026-12-09", {}, withNoah({ breakStartedOn: "2026-12-01", breakUntil: null }))).toEqual({ none: "break" });
  });
});

describe("a rhythm change (5a), Mon Dec 14", () => {
  const today = "2026-12-14";
  const monthly = withNoah({ rhythmDays: 30, lastCaughtUpOn: "2026-11-24" });

  // Break: more often counting from the last catch-up, which would make Noah overdue at once (due Dec 1).
  it("more often applies now: monthly due Dec 24 to weekly is due Dec 21", () => {
    const weekly = { ...monthly, ...changeRhythm(monthly, today, 7) };
    expect(stretch(weekly, today)).toMatchObject({ dueOn: "2026-12-21" });
    // From the next catch-up on, weekly from that day.
    expect(stretch(renew(weekly, "2026-12-18", "catch_up", "2026-12-18").friend, "2026-12-18").dueOn).toBe("2026-12-25");
  });

  // Break: more often pushing an overdue rhythm out to today + the new rhythm, so changing it clears what's due.
  it("more often never helps with what's already due", () => {
    const overdue = withNoah({ rhythmDays: 30, lastCaughtUpOn: "2026-11-10" });
    expect(stretch({ ...overdue, ...changeRhythm(overdue, today, 7) }, today).dueOn).toBe("2026-12-10");
  });

  // Break: less often applying now, so weekly due tomorrow becomes due in a month with no catch-up.
  it("less often waits for the next catch-up: weekly due tomorrow stays due tomorrow", () => {
    const weekly = withNoah({ lastCaughtUpOn: "2026-12-08" });
    const changed = { ...weekly, ...changeRhythm(weekly, today, 30) };
    expect(stretch(changed, today)).toMatchObject({ dueOn: "2026-12-15" });
    expect(stretch(renew(changed, "2026-12-15", "catch_up", "2026-12-15").friend, "2026-12-15").dueOn).toBe("2027-01-14");
  });

  // Break: a "more often" due day outliving a break that ended after it: weekly due Dec 21, then a break from Dec 20
  // to Jan 1, and Noah would be back 11 days overdue instead of weekly from Jan 1.
  it("a break ending after the change starts the clock again", () => {
    const weekly = { ...monthly, ...changeRhythm(monthly, today, 7) };
    const back = { ...weekly, breakStartedOn: "2026-12-20", breakUntil: "2027-01-01" };
    expect(stretch(back, "2027-01-02").dueOn).toBe("2027-01-08");
  });

  // Break: None leaving a due day behind, so a rhythm nudge still comes.
  it("None applies now", () => {
    expect(stretchOf({ ...monthly, ...changeRhythm(monthly, today, null) }, today)).toBeNull();
  });
});

describe("a catch-up and the open rhythm nudge", () => {
  // Break: closing the nudge on a catch-up that leaves him due already, or re-dating it on one that doesn't.
  it("closes it when the new due day is after today, and re-dates it when backdated", () => {
    expect(renew(noah, "2026-12-13", "catch_up", "2026-12-13").nudge).toBe("close");
    // Monthly, last caught up Nov 10 (due Dec 10); on Dec 23, "We caught up" on Nov 20 makes it due Dec 20: still
    // late, re-dated.
    const overdue = withNoah({ rhythmDays: 30, lastCaughtUpOn: "2026-11-10" });
    const backdated = renew(overdue, "2026-11-20", "catch_up", "2026-12-23");
    expect(backdated.nudge).toBe("redate");
    expect(stretch(backdated.friend, "2026-12-23").dueOn).toBe("2026-12-20");
  });

  // Break: a catch-up from before a break's end moving the clock back, or being lost (Friends says "Caught up" from it).
  it("leaves the nudge when dated before the clock's start, but still records the catch-up", () => {
    const back = withNoah({ lastCaughtUpOn: "2026-11-20", breakStartedOn: "2026-11-22", breakUntil: "2026-12-01" });
    const result = renew(back, "2026-11-21", "catch_up", "2026-12-05");
    expect(result.nudge).toBe("unchanged");
    expect(result.friend.lastCaughtUpOn).toBe("2026-11-21");
    expect(stretch(result.friend, "2026-12-05").dueOn).toBe("2026-12-08");
  });
});

// nudge-rebuild-spec F5: "anything that would renew it carries a small '↻ Renews rhythm' mark", from the due day on now
// that nothing about it shows before (specs/008-stars-streak, "Due days and being late"). Noah due Mon Dec 14. Break:
// the mark before the due day, on the rhythm nudge itself, or the wrong next due day (done on its day + the rhythm, a
// waiting one first).
describe("what a bubble renews (the ↻ Renews rhythm mark)", () => {
  const nudge = { kind: "nudge" as const, nudgeType: "just_in_time", day: "2026-12-14" };
  const promiseOn = (day: string) => ({ kind: "promise" as const, nudgeType: null, day });
  it("marks his other bubbles from the due day on, due a week after the day it's done", () => {
    expect(renewsRhythm(noah, nudge, "2026-12-13")).toBeNull();
    expect(renewsRhythm(noah, nudge, "2026-12-14")).toEqual({ nextDueOn: "2026-12-21" });
    expect(renewsRhythm(noah, { kind: "nudge", nudgeType: "rhythm", day: "2026-12-14" }, "2026-12-14")).toBeNull();
  });
  it("counts from the promise's day while it's ahead, else from today", () => {
    expect(renewsRhythm(noah, promiseOn("2026-12-14"), "2026-12-14")).toEqual({ nextDueOn: "2026-12-21" });
    expect(renewsRhythm(noah, promiseOn("2026-12-17"), "2026-12-15")).toEqual({ nextDueOn: "2026-12-24" });
    expect(renewsRhythm(noah, promiseOn("2026-12-14"), "2026-12-15")).toEqual({ nextDueOn: "2026-12-22" });
  });
  it("counts the next due day with a waiting less-often rhythm", () => {
    expect(renewsRhythm(withNoah({ nextRhythmDays: 30 }), promiseOn("2026-12-14"), "2026-12-14")).toEqual({
      nextDueOn: "2027-01-13",
    });
  });
});
