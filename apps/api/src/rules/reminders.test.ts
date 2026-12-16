import fc from "fast-check";
import { describe, expect, it } from "vitest";
import { defaultPromisePings, defaultReminderPings, momentOf, promiseMoment } from "./reminders.js";
import { dayAt } from "./day.js";
import { addDays } from "./today.js";

// Every expected answer below is the spec's (specs/012-reminders spec.md, "What you can do", "Acceptance criteria" and
// "Smaller rules"), written out by hand. Most run in New York on Mon Dec 14, 2026.
const NY = "America/New_York";
// Mon Dec 14 2026 at 10:00 AM in New York.
const MON_10AM = new Date("2026-12-14T15:00:00Z");
const at = (zone: string, day: string, time: string): Date => momentOf(zone, { day, time });

describe("a promise's default pings", () => {
  // Spec 7: "an hour before the time; 9 AM that day with no time; 7 days before and that morning for a promise more
  // than 7 days ahead"; "that morning" is 9 AM, or an hour before its time if that is earlier. Break: any of the
  // three cases wrong, or "more than 7" read as 7 or more.
  it.each([
    ["Dinner with Noah, Fri 7 PM, pings Fri 6 PM", "2026-12-18", "19:00", [{ day: "2026-12-18", time: "18:00" }]],
    ["no time: 9 AM that day", "2026-12-18", null, [{ day: "2026-12-18", time: "09:00" }]],
    ["exactly 7 days ahead: only the hour before", "2026-12-21", "19:00", [{ day: "2026-12-21", time: "18:00" }]],
    [
      "16 days ahead: a week before and that morning",
      "2026-12-30",
      "19:00",
      [
        { day: "2026-12-23", time: "09:00" },
        { day: "2026-12-30", time: "09:00" },
      ],
    ],
    [
      "16 days ahead at 7 AM: that morning is the hour before",
      "2026-12-30",
      "07:00",
      [
        { day: "2026-12-23", time: "09:00" },
        { day: "2026-12-30", time: "06:00" },
      ],
    ],
    // Acceptance: "a promise on Monday at 12:30 AM, Tuesday by the calendar, pings Monday at 11:30 PM".
    ["Monday 12:30 AM pings Monday 11:30 PM", "2026-12-21", "00:30", [{ day: "2026-12-21", time: "23:30" }]],
  ] as const)("%s", (_case, day, time, pings) => {
    expect(defaultPromisePings(NY, MON_10AM, { day, time })).toEqual(pings);
  });

  // "Smaller rules": "with no time, an hour from now; with a time, at the promise's time; if that has passed too, the
  // row starts off." Break: a ping in the past saved (it never comes), or a row left on with nothing to send.
  it.each([
    ["today, no time, after 9 AM: an hour from now", null, [{ day: "2026-12-14", time: "11:00" }]],
    ["today at 10:30 AM: at its time", "10:30", [{ day: "2026-12-14", time: "10:30" }]],
    ["today at 9:30 AM: passed, so none (off)", "09:30", []],
  ] as const)("%s", (_case, time, pings) => {
    expect(defaultPromisePings(NY, MON_10AM, { day: "2026-12-14", time })).toEqual(pings);
  });

  // Acceptance: daylight-saving nights. Sun Mar 8 2026, New York skips 2 AM to 3 AM: a promise at 3:30 AM, an hour
  // before in real time, is 1:30 AM. Break: the hour taken off the clock reading, giving 2:30 AM, a time that never
  // happens.
  it("is an hour before in real time on a daylight-saving night", () => {
    const sunday = new Date("2026-03-02T15:00:00Z");
    expect(defaultPromisePings(NY, sunday, { day: "2026-03-08", time: "03:30" })).toEqual([{ day: "2026-03-08", time: "01:30" }]);
  });

  // The tasks: in UTC−10 and UTC+14 (and around the clock). An hour before is an hour before wherever you are. Break:
  // the time zone ignored (pings worked out in UTC or the server's zone), or the 3 AM day end applied to the wrong day.
  it("comes an hour before the promise, anywhere, for any promise within the week", () => {
    const zones = ["Pacific/Honolulu", "Pacific/Kiritimati", "Asia/Kolkata", "UTC"];
    fc.assert(
      fc.property(
        fc.constantFrom(...zones),
        fc.integer({ min: Date.parse("2026-01-01"), max: Date.parse("2027-12-01") }),
        fc.integer({ min: 1, max: 7 }),
        fc.integer({ min: 0, max: 24 * 60 - 1 }),
        (zone, nowMs, ahead, minute) => {
          const now = new Date(nowMs);
          const today = dayAt(zone, now).date;
          const time = `${String(Math.floor(minute / 60)).padStart(2, "0")}:${String(minute % 60).padStart(2, "0")}`;
          const day = addDays(today, ahead);
          const promise = momentOf(zone, promiseMoment(day, time)).getTime();
          // Between midnight and 3 AM, tomorrow's earliest promises are less than an hour away: then the default has
          // passed, and the test above covers it.
          fc.pre(promise - 60 * 60_000 > now.getTime());
          const [ping, ...more] = defaultPromisePings(zone, now, { day, time });
          if (ping === undefined) return false;
          return more.length === 0 && momentOf(zone, ping).getTime() === promise - 60 * 60_000;
        },
      ),
    );
  });
});

describe("a reminder's default pings", () => {
  // F11: "With no time picked it pings at 9 AM, or an hour from now if 9 AM has passed." Break: a 9 AM in the past
  // offered, or "an hour from now" not rounded to a minute the card can show.
  it("is 9 AM on the day picked, or an hour from now once 9 AM has passed", () => {
    expect(defaultReminderPings(NY, MON_10AM, { day: "2026-12-17" })).toEqual([{ day: "2026-12-17", time: "09:00" }]);
    expect(defaultReminderPings(NY, at(NY, "2026-12-14", "08:00"), { day: "2026-12-14" })).toEqual([
      { day: "2026-12-14", time: "09:00" },
    ]);
    expect(defaultReminderPings(NY, new Date(MON_10AM.getTime() + 30_000), { day: "2026-12-14" })).toEqual([
      { day: "2026-12-14", time: "11:01" },
    ]);
  });

  // The day Today shows ends at 3 AM: at 1:30 AM on Tuesday it's still Monday, so a blank card for today pings an hour
  // from now, not Tuesday at 9 AM. Break: the calendar date used for today.
  it("reads today as the day the app shows, until 3 AM", () => {
    expect(defaultReminderPings(NY, at(NY, "2026-12-15", "01:30"), {})).toEqual([{ day: "2026-12-15", time: "02:30" }]);
  });

  // F11a and spec 1: "With WHEN IT HAPPENS set ('Noah leaves for Indonesia', Mar 28), it pings a week before at 9 AM";
  // "less than a week away pings today at 9 AM (or an hour from now)". Break: the week counted from today, not back
  // from the day, or a ping before today offered.
  it("is a week before WHEN IT HAPPENS at 9 AM, or today when that's sooner", () => {
    expect(defaultReminderPings(NY, MON_10AM, { happensOn: "2027-03-28" })).toEqual([{ day: "2027-03-21", time: "09:00" }]);
    expect(defaultReminderPings(NY, MON_10AM, { happensOn: "2026-12-18" })).toEqual([{ day: "2026-12-14", time: "11:00" }]);
    expect(defaultReminderPings(NY, at(NY, "2026-12-14", "07:00"), { happensOn: "2026-12-18" })).toEqual([
      { day: "2026-12-14", time: "09:00" },
    ]);
  });
});
