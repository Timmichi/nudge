import { describe, expect, it } from "vitest";
import { clockFor, dayEndsAt } from "./checkin.js";
import { dayAt } from "./day.js";
import { localThreeAM } from "../../test/support/local-time.js";

// Every expected answer is the spec's (nudge-rebuild-spec F7 "Settling a day"), written out by hand.
const la = "America/Los_Angeles";
const zones = ["Pacific/Honolulu", "Pacific/Kiritimati", "America/New_York", "Europe/London", la];
const at = (iso: string): Date => new Date(iso);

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

  // "Next day counts as 24 hours passing." Break: Next day not reaching the check-in's clocks.
  it("runs the check-in's clock a day on for each Next day", () => {
    expect(clockFor({ daysAhead: 2 }, at("2026-12-15T12:00:00Z"))).toEqual(at("2026-12-17T12:00:00Z"));
    expect(clockFor({}, at("2026-12-15T12:00:00Z"))).toEqual(at("2026-12-15T12:00:00Z"));
  });

  // The test helper and the rule agree on 3 AM (one is checked by hand above, the other by the day rules' own tests).
  it("puts the day's end where the test helper puts 3 AM", () => {
    for (const zone of zones) expect(dayEndsAt(zone, "2026-03-07").getTime()).toBe(localThreeAM(zone, "2026-03-08"));
  });
});
