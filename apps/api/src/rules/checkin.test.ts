import fc from "fast-check";
import { describe, expect, it } from "vitest";
import {
  ANSWERED_WAIT_ON_TODAY_MS,
  answersFor,
  closedBy,
  closesAt,
  clockFor,
  dayEndsAt,
  needsAnswer,
  stepsAt,
  type UnsettledDay,
} from "./checkin.js";
import { dayAt } from "./day.js";
import { addDays } from "./today.js";
import { localThreeAM } from "../../test/support/local-time.js";

// Every expected answer is the spec's (nudge-rebuild-spec F7 "Settling a day", "In the check-in each row has two
// answers"; specs/008-stars-streak "Settling"), written out by hand.
const la = "America/Los_Angeles";
const zones = ["Pacific/Honolulu", "Pacific/Kiritimati", "America/New_York", "Europe/London", la];
const at = (iso: string): Date => new Date(iso);
const day = (d: string, rest: Partial<UnsettledDay> = {}): UnsettledDay => ({ day: d, required: 0, optional: 0, firstShownAt: null, closesAt: null, ...rest });

describe("rows and answers", () => {
  // Break: a row offering the wrong pair (a rhythm nudge with Skip, which it never has).
  it("offers two answers a row, by what it is", () => {
    expect(answersFor({ kind: "promise", nudgeType: null })).toEqual(["yes", "no"]);
    expect(answersFor({ kind: "nudge", nudgeType: "rhythm" })).toEqual(["yes", "move_to_today"]);
    expect(answersFor({ kind: "nudge", nudgeType: "birthday" })).toEqual(["yes", "skip"]);
    expect(answersFor({ kind: "nudge", nudgeType: "just_in_time" })).toEqual(["yes", "skip"]);
  });

  // "A promise to yourself, and a nudge Nudge itself made, re-dated or reopened after that day had started … can be
  // left unanswered." Break (review of #366): a rhythm nudge the check-in moved to today required on today.
  it("needs no answer for a promise to yourself or a nudge made or re-dated after the day started", () => {
    const started = at("2026-12-14T11:00:00Z");
    const row = { kind: "promise" as const, nudgeType: null, friendId: "sam", createdAt: at("2026-12-10T00:00:00Z"), movedAt: null };
    expect(needsAnswer(row, started)).toBe(true);
    expect(needsAnswer({ ...row, friendId: null }, started)).toBe(false);
    const nudge = { ...row, kind: "nudge" as const, nudgeType: "rhythm" as const };
    expect(needsAnswer(nudge, started)).toBe(true);
    expect(needsAnswer({ ...nudge, createdAt: at("2026-12-14T15:00:00Z") }, started)).toBe(false);
    expect(needsAnswer({ ...nudge, movedAt: at("2026-12-14T15:00:00Z") }, started)).toBe(false);
    expect(needsAnswer({ ...nudge, movedAt: at("2026-12-13T15:00:00Z") }, started)).toBe(true);
  });
});

describe("the clocks", () => {
  // Break: the day ending at midnight, or an hour off on a daylight-saving night.
  it("ends your day at 3 AM on your clock, daylight-saving nights included", () => {
    expect(dayEndsAt(la, "2026-12-14")).toEqual(at("2026-12-15T11:00:00Z"));
    // Clocks go forward at 2 AM on Sun Mar 8 2026 in Los Angeles: 3 AM is then PDT.
    expect(dayEndsAt(la, "2026-03-07")).toEqual(at("2026-03-08T10:00:00Z"));
    // And back at 2 AM on Sun Nov 1: 3 AM is PST.
    expect(dayEndsAt(la, "2026-10-31")).toEqual(at("2026-11-01T11:00:00Z"));
  });

  // CodeRabbit on #355: Chatham's clocks jump from 2:45 to 3:45 on Sun Sep 27 2026, so there's no 3 AM; the day ends
  // at the jump (14:00 UTC), when dayAt says the next day has started. Break: the day ending at 4 AM, 15 minutes late.
  it("ends your day when the clock jumps past 3 AM", () => {
    const chatham = "Pacific/Chatham";
    expect(dayAt(chatham, at("2026-09-26T13:59:00Z")).date).toBe("2026-09-26");
    expect(dayAt(chatham, at("2026-09-26T14:00:00Z")).date).toBe("2026-09-27");
    expect(dayEndsAt(chatham, "2026-09-26")).toEqual(at("2026-09-26T14:00:00Z"));
  });

  // "first seen at 11:50 pm, it stays open until 11:50 am; first seen 10 minutes before the 7-day limit, it has 10
  // minutes." Break: no 7-day cap, or 12 hours counted from the day's end.
  it("keeps a shown day open 12 hours, never past 7 days after it ended", () => {
    expect(closesAt(la, "2026-12-14", at("2026-12-16T07:50:00Z"))).toEqual(at("2026-12-16T19:50:00Z"));
    const limit = at("2026-12-22T11:00:00Z");
    expect(closesAt(la, "2026-12-14", new Date(limit.getTime() - 600_000))).toEqual(limit);
  });

  // "Next day counts as 24 hours passing." Break: Next day not reaching the check-in's clocks.
  it("runs the check-in's clock a day on for each Next day", () => {
    expect(clockFor({ daysAhead: 2 }, at("2026-12-15T12:00:00Z"))).toEqual(at("2026-12-17T12:00:00Z"));
    expect(clockFor({}, at("2026-12-15T12:00:00Z"))).toEqual(at("2026-12-15T12:00:00Z"));
  });

  // Break: a shown day never closing, or one never shown closing before its 7 days.
  it("closes a shown day at its time, and one nobody came back to at its last chance", () => {
    const shown = day("2026-12-14", { firstShownAt: at("2026-12-15T16:00:00Z"), closesAt: at("2026-12-16T04:00:00Z") });
    expect(closedBy(la, shown, at("2026-12-16T03:59:00Z"))).toBeNull();
    expect(closedBy(la, shown, at("2026-12-16T04:00:00Z"))).toBe("closed");
    expect(closedBy(la, day("2026-12-14"), at("2026-12-22T10:59:00Z"))).toBeNull();
    expect(closedBy(la, day("2026-12-14"), at("2026-12-22T11:00:00Z"))).toBe("unvisited");
  });
});

describe("which days settle", () => {
  const now = at("2026-12-16T18:00:00Z"); // Wed Dec 16, 10 AM in Los Angeles

  // "every day that ended (3 AM) with nothing waiting, at once". Break: waiting days settling, or today settling.
  it("settles a day with nothing waiting at once, and never today", () => {
    expect(stepsAt(la, [day("2026-12-14"), day("2026-12-15", { optional: 2 }), day("2026-12-16")], now)).toEqual([
      { day: "2026-12-14", close: null },
      { day: "2026-12-15", close: null },
    ]);
  });

  // "days always settle in date order … a later finished day waits for the earlier check-in". Break: Tuesday
  // settling while Monday's check-in is still open.
  it("holds later days behind an open check-in, then settles them when it closes", () => {
    const shown = { required: 1, firstShownAt: at("2026-12-16T17:00:00Z"), closesAt: at("2026-12-17T05:00:00Z") };
    const days = [day("2026-12-14", shown), day("2026-12-15")];
    expect(stepsAt(la, days, now)).toEqual([]);
    expect(stepsAt(la, days, at("2026-12-17T05:00:00Z"))).toEqual([
      { day: "2026-12-14", close: "closed" },
      { day: "2026-12-15", close: null },
    ]);
  });

  // specs/008-stars-streak "Each tap counts": a day all answered by tap settles once its last answer is 10 s old on
  // Today's read, 15 minutes on any other, so an answer can still change while the sheet is open; a later day waits
  // behind it. Break: the day settling on the tap itself, or Tuesday settling before Monday.
  it("holds a day answered by tap until its last answer is old enough, and later days behind it", () => {
    const days = [day("2026-12-14", { lastAnswerAt: at("2026-12-16T17:59:55Z") }), day("2026-12-15")];
    expect(stepsAt(la, days, now, ANSWERED_WAIT_ON_TODAY_MS)).toEqual([]);
    expect(stepsAt(la, days, at("2026-12-16T18:00:05Z"), ANSWERED_WAIT_ON_TODAY_MS)).toHaveLength(2);
    expect(stepsAt(la, days, at("2026-12-16T18:10:00Z"))).toEqual([]);
    expect(stepsAt(la, days, at("2026-12-16T18:14:55Z"))).toEqual([
      { day: "2026-12-14", close: null },
      { day: "2026-12-15", close: null },
    ]);
  });

  // "A day nobody comes back for settles itself the same way after 7 days" (Dec 5 ended Dec 6, so its 7 days are up;
  // Dec 9's are not). Break: an unvisited day waiting forever, or settling early.
  it("settles a day nobody came back to after 7 days", () => {
    const days = [day("2026-12-05", { required: 2 }), day("2026-12-09", { required: 1 })];
    expect(stepsAt(la, days, now)).toEqual([{ day: "2026-12-05", close: "unvisited" }]);
  });

  // "nothing settles before 3 AM", in UTC−10, UTC+14 and on both daylight-saving nights. Break: a day settled on
  // UTC's date, or by taking 3 hours off the moment.
  it("never settles a day before it has ended on your clock (property)", () => {
    const moments = fc.date({ min: at("2026-01-01T00:00:00Z"), max: at("2026-12-31T00:00:00Z"), noInvalidDate: true });
    fc.assert(
      fc.property(fc.constantFrom(...zones), moments, fc.integer({ min: -2, max: 2 }), (zone, moment, back) => {
        const today = dayAt(zone, moment).date;
        const d = addDays(today, back);
        const settled = stepsAt(zone, [day(d)], moment).length === 1;
        expect(settled).toBe(d < today);
      }),
    );
  });

  // The test helper and the rule agree on 3 AM (one is checked by hand above, the other by the day rules' own tests).
  it("puts the day's end where the test helper puts 3 AM", () => {
    for (const zone of zones) expect(dayEndsAt(zone, "2026-03-07").getTime()).toBe(localThreeAM(zone, "2026-03-08"));
  });
});
