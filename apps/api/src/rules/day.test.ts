import fc from "fast-check";
import { describe, expect, it } from "vitest";
import { dayAt, isTonight, todayFor, writtenDay } from "./day.js";

// specs/006-nudges "The rules": Nudge's day ends at 3 AM, read on the local clock. The expected days come from the
// spec's own example (12:40 AM Tuesday is still Monday) and the dates of each daylight-saving change.
describe("your Nudge day", () => {
  const newYork = { timeZone: "America/New_York" };

  // Break: the day ending at midnight.
  it("is still Monday at 12:40 AM Tuesday, and Tuesday from 3 AM", () => {
    // Tuesday 15 December 2026, New York is UTC-5.
    expect(todayFor(newYork, new Date("2026-12-15T05:40:00Z"))).toEqual({ date: "2026-12-14", hour: 0 });
    expect(todayFor(newYork, new Date("2026-12-15T07:59:59Z"))).toEqual({ date: "2026-12-14", hour: 2 });
    expect(todayFor(newYork, new Date("2026-12-15T08:00:00Z"))).toEqual({ date: "2026-12-15", hour: 3 });
  });

  // Break: taking 3 hours off the moment instead of reading the local clock. On 8 March 2026 New York's clocks jump
  // from 2 AM to 3 AM: 3 AM comes one real hour after 1 AM, and taking 3 hours off it lands on Saturday evening.
  it("starts on time the night the clocks go forward", () => {
    expect(todayFor(newYork, new Date("2026-03-08T06:59:00Z"))).toEqual({ date: "2026-03-07", hour: 1 });
    expect(todayFor(newYork, new Date("2026-03-08T07:00:00Z"))).toEqual({ date: "2026-03-08", hour: 3 });
  });

  // Break: the same. On 1 November 2026 1 AM happens twice, and 2 AM after it is still Saturday's night, where
  // taking 3 hours off the moment lands on Sunday.
  it("starts on time the night the clocks go back", () => {
    expect(todayFor(newYork, new Date("2026-11-01T05:30:00Z"))).toEqual({ date: "2026-10-31", hour: 1 });
    expect(todayFor(newYork, new Date("2026-11-01T06:30:00Z"))).toEqual({ date: "2026-10-31", hour: 1 });
    expect(todayFor(newYork, new Date("2026-11-01T07:00:00Z"))).toEqual({ date: "2026-10-31", hour: 2 });
    expect(todayFor(newYork, new Date("2026-11-01T08:00:00Z"))).toEqual({ date: "2026-11-01", hour: 3 });
  });

  // Break: working "today" out in UTC or the server's zone. India is UTC+5:30, so its 3 AM is 9:30 PM UTC the day
  // before; Tokyo and Los Angeles are on different dates at the same moment.
  it("follows your own time zone", () => {
    expect(dayAt("Asia/Kolkata", new Date("2026-12-14T21:29:00Z"))).toEqual({ date: "2026-12-14", hour: 2 });
    expect(dayAt("Asia/Kolkata", new Date("2026-12-14T21:30:00Z"))).toEqual({ date: "2026-12-15", hour: 3 });
    const now = new Date("2026-12-06T23:30:00Z");
    expect(dayAt("Asia/Tokyo", now)).toEqual({ date: "2026-12-07", hour: 8 });
    expect(dayAt("America/Los_Angeles", now)).toEqual({ date: "2026-12-06", hour: 15 });
  });

  // Break: "tonight" stopping at midnight while the day goes on until 3 AM.
  it("is tonight from 6 PM until the day ends", () => {
    expect([17, 18, 23, 0, 2, 3].map((hour) => isTonight({ date: "2026-12-14", hour }))).toEqual([
      false,
      true,
      true,
      true,
      true,
      false,
    ]);
  });
  // Break: todayFor ignoring days_ahead (Next day wouldn't move anything), or moving the hour with it.
  it("adds your pretend days to the date, not the hour", () => {
    const ahead = { timeZone: "America/New_York", daysAhead: 3 };
    // 12:40 AM Tuesday Dec 15 is Monday Dec 14; three pretend days on is Thursday Dec 17, still at 12 AM.
    expect(todayFor(ahead, new Date("2026-12-15T05:40:00Z"))).toEqual({ date: "2026-12-17", hour: 0 });
    expect(todayFor({ ...ahead, daysAhead: 20 }, new Date("2026-12-15T15:00:00Z")).date).toBe("2027-01-04");
  });
});

// specs/015-notes, "One running list": words sent late keep the day they were typed.
describe("the day a note sent late was written", () => {
  // Break: a phone's wrong clock filing a note under a day to come or years back, where nobody would find it; or a day
  // it can really have waited since refused.
  it("is the day the app says, up to 30 days back, and today otherwise", () => {
    const day = (said?: string) => writtenDay(said, "2026-12-21");
    expect(day()).toBe("2026-12-21");
    expect(day("2026-12-20")).toBe("2026-12-20");
    expect(day("2026-11-21")).toBe("2026-11-21");
    expect(day("2026-11-20")).toBe("2026-12-21");
    expect(day("2026-12-22")).toBe("2026-12-21");
  });
});

// specs/008-stars-streak "The rules": every rule gives the same answer in UTC−10, UTC+14 and on both daylight-saving
// nights. Break: a day that ends at midnight, twice in one night, or skips a date where the clocks change.
describe("your Nudge day, anywhere (property)", () => {
  const zones = ["Pacific/Honolulu", "Pacific/Kiritimati", "America/New_York", "Europe/Berlin", "Australia/Sydney"];
  const nextDate = (date: string): string => new Date(Date.parse(`${date}T00:00:00Z`) + 86_400_000).toISOString().slice(0, 10);

  it("moves on by one date at a time, only when the local clock reaches 3 AM (property)", () => {
    const start = Date.UTC(2026, 0, 1);
    fc.assert(
      fc.property(fc.constantFrom(...zones), fc.integer({ min: 0, max: 365 * 24 }), (timeZone, hours) => {
        let previous = dayAt(timeZone, new Date(start + hours * 3_600_000));
        const changedAt: number[] = [];
        // Two days in hourly steps (every zone here changes its clocks on the hour): each change is to the next date,
        // at 3 AM, and they come a day apart: 24 hours, or 23 or 25 across a daylight-saving night.
        for (let step = 1; step <= 48; step += 1) {
          const now = dayAt(timeZone, new Date(start + (hours + step) * 3_600_000));
          if (now.date !== previous.date) {
            changedAt.push(step);
            expect(now.date).toBe(nextDate(previous.date));
            expect(now.hour).toBe(3);
          }
          previous = now;
        }
        expect(changedAt[0]).toBeLessThanOrEqual(25);
        changedAt.slice(1).forEach((step, i) => {
          expect(step - (changedAt[i] ?? 0)).toBeGreaterThanOrEqual(23);
          expect(step - (changedAt[i] ?? 0)).toBeLessThanOrEqual(25);
        });
      }),
    );
  });
});
