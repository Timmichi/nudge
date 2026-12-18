import { describe, expect, it } from "vitest";
import { evalDay } from "../evals/client.js";

// The evals run on a Wednesday, whatever the real day (2026-12-18: "remind me the day before" a Friday dinner failed
// on a Friday, as the dinner was today and the day before had passed). Each account is set that many pretend days
// ahead (days_ahead, on for the Mac's API), so the server's today and the checks' today are the same Wednesday.
// Break: an eval answer that depends on the real weekday again.
describe("evalDay", () => {
  it("is the next Wednesday, or today on a Wednesday", () => {
    // Fri Dec 18 2026, 9 AM in New York → Wed Dec 23, 5 days ahead.
    expect(evalDay(new Date("2026-12-18T14:00:00Z"))).toEqual({ today: "2026-12-23", daysAhead: 5 });
    expect(evalDay(new Date("2026-12-23T14:00:00Z"))).toEqual({ today: "2026-12-23", daysAhead: 0 });
    expect(evalDay(new Date("2026-12-24T14:00:00Z"))).toEqual({ today: "2026-12-30", daysAhead: 6 });
    // 1 AM Thursday is still Wednesday's Nudge day.
    expect(evalDay(new Date("2026-12-24T06:00:00Z"))).toEqual({ today: "2026-12-23", daysAhead: 0 });
  });
});
