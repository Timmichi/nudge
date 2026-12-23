import fc from "fast-check";
import { describe, expect, it } from "vitest";
import {
  daysLate,
  defaultPromisePings,
  defaultReminderPings,
  inTray,
  momentOf,
  movedPings,
  newDayDate,
  promiseMoment,
  reminderDay,
  shiftPings,
} from "./reminders.js";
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
  // A ping asked for on a day with no time ("ping me Friday") is at 9 AM, or an hour from now once 9 AM has passed.
  // Break: a 9 AM in the past offered, or "an hour from now" not rounded to a minute the card can show.
  it("is 9 AM on the day picked, or an hour from now once 9 AM has passed", () => {
    expect(defaultReminderPings(NY, MON_10AM, { day: "2026-12-17" })).toEqual([{ day: "2026-12-17", time: "09:00" }]);
    expect(defaultReminderPings(NY, at(NY, "2026-12-14", "08:00"), { day: "2026-12-14" })).toEqual([
      { day: "2026-12-14", time: "09:00" },
    ]);
    expect(defaultReminderPings(NY, new Date(MON_10AM.getTime() + 30_000), { day: "2026-12-14" })).toEqual([
      { day: "2026-12-14", time: "11:01" },
    ]);
  });

  // One-tap Remind me ("Smaller rules": today at the default time). The day Today shows ends at 3 AM: at 1:30 AM on
  // Tuesday it's still Monday, so it pings an hour from now, not Tuesday at 9 AM. Break: the calendar date used for
  // today.
  it("reads today as the day the app shows, until 3 AM", () => {
    expect(defaultReminderPings(NY, at(NY, "2026-12-15", "01:30"), {})).toEqual([{ day: "2026-12-15", time: "02:30" }]);
  });

  // Spec 1 (Tim, 2026-12-22): "A reminder pings only when it has a time"; "No ping is ever added by itself", never a
  // week before. Break: the old week-before default ("Noah leaves for Indonesia", Mar 28, pinging Mar 21) coming back.
  it("is none for a day with no time, and that day at the time with one", () => {
    expect(defaultReminderPings(NY, MON_10AM, { happensOn: "2027-03-28" })).toEqual([]);
    expect(defaultReminderPings(NY, MON_10AM, { happensOn: "2026-12-18" })).toEqual([]);
    expect(defaultReminderPings(NY, MON_10AM, { happensOn: "2026-12-24", time: "18:00" })).toEqual([
      { day: "2026-12-24", time: "18:00" },
    ]);
  });
});

describe("a reminder's day", () => {
  // Spec 2: "Send Sam the photos" for Sunday with a ping on Friday is on Sunday; with no WHEN IT HAPPENS, its last
  // ping's day; neither, No day yet. A ping at 1 AM Tuesday is still Monday's (the 3 AM day end). Break: the first
  // ping's day used, or the calendar date of a late-night ping.
  it("is WHEN IT HAPPENS, else its last ping's day, else none", () => {
    const friday = { day: "2026-12-18", time: "09:00" };
    expect(reminderDay("2026-12-20", [friday])).toBe("2026-12-20");
    expect(reminderDay(null, [{ day: "2026-12-20", time: "09:00" }, friday])).toBe("2026-12-20");
    expect(reminderDay(null, [{ day: "2026-12-22", time: "01:00" }])).toBe("2026-12-21");
    expect(reminderDay(null, [])).toBeNull();
  });
});

describe("the tray", () => {
  const photos = { day: "2026-12-20", pings: [{ day: "2026-12-18", time: "09:00" }] };

  // Spec 2 and 4: "Friday's ping comes, it's in the tray from Friday, marked 'Sun'", and stays until ticked; No day
  // yet is in it every day (Tim, 2026-12-22). Break: the tray reading the reminder's day instead of its first ping's
  // when that is earlier, dropping it after its day, or leaving out one with no day.
  it("holds a reminder from its first ping's day until it's ticked", () => {
    expect(["2026-12-17", "2026-12-18", "2026-12-20", "2026-12-30"].map((d) => inTray(photos, d))).toEqual([
      false,
      true,
      true,
      true,
    ]);
    expect(inTray({ day: null, pings: [] }, "2026-12-18")).toBe(true);
  });

  // Spec 1 and 4 (Tim, 2026-12-22): a day with no ping "waits quietly in the tray on its day", from its day, "ping or
  // not". Break: the tray still asking for a first ping, so a day-only reminder never shows.
  it("holds a reminder with no ping from its day", () => {
    const jersey = { day: "2026-12-24", pings: [] };
    expect(["2026-12-23", "2026-12-24", "2026-12-28"].map((d) => inTray(jersey, d))).toEqual([false, true, true]);
  });
});

describe("Still need it?", () => {
  // Acceptance: "shows on the 3rd day after a reminder's day, not before". Break: off by one, or shown on No day yet.
  it("asks from the 3rd day after the reminder's day", () => {
    expect(daysLate("2026-12-20", "2026-12-22")).toBeNull();
    expect(daysLate("2026-12-20", "2026-12-23")).toBe(3);
    expect(daysLate("2026-12-20", "2026-12-30")).toBe(10);
    expect(daysLate(null, "2026-12-30")).toBeNull();
  });
});

describe("New day", () => {
  // "This weekend is the coming Saturday (on a Saturday or Sunday, the next one); Next week is next Monday." Dec 2026:
  // Wed 16, Sat 19, Sun 20, Mon 21. Break: This weekend on a Saturday giving that same day, or Next week on a Monday
  // giving today.
  it.each([
    ["Wednesday", "2026-12-16", { tomorrow: "2026-12-17", this_weekend: "2026-12-19", next_week: "2026-12-21" }],
    ["Saturday", "2026-12-19", { tomorrow: "2026-12-20", this_weekend: "2026-12-26", next_week: "2026-12-21" }],
    ["Sunday", "2026-12-20", { tomorrow: "2026-12-21", this_weekend: "2026-12-26", next_week: "2026-12-21" }],
    ["Monday", "2026-12-21", { tomorrow: "2026-12-22", this_weekend: "2026-12-26", next_week: "2026-12-28" }],
  ] as const)("on a %s", (_day, today, dates) => {
    expect(newDayDate("tomorrow", today)).toBe(dates.tomorrow);
    expect(newDayDate("this_weekend", today)).toBe(dates.this_weekend);
    expect(newDayDate("next_week", today)).toBe(dates.next_week);
  });

});

describe("a reminder's day moving", () => {
  // "The day and its pings": "Noah's moves to Sat Apr 3, so 'a week before' at 9 AM moves from Mar 21 to Mar 27. A
  // ping that would then be in the past is left off." Break: pings left where they were, a moved ping changing its
  // clock time, or a ping in the past kept.
  it("moves each ping as many days as the day, at the same time, leaving off any in the past", () => {
    const noah = [
      { day: "2027-03-21", time: "09:00" },
      { day: "2027-03-27", time: "18:00" },
    ];
    expect(movedPings(NY, MON_10AM, noah, "2027-03-28", "2027-04-03")).toEqual([
      { day: "2027-03-27", time: "09:00" },
      { day: "2027-04-02", time: "18:00" },
    ]);
    // "Send Sam the photos", Sun Dec 20 with a ping Friday Dec 18 at 9 AM, moved on Mon Dec 14 to Tue Dec 15: Sunday
    // 9 AM the 13th is gone, so no ping.
    expect(movedPings(NY, MON_10AM, [{ day: "2026-12-18", time: "09:00" }], "2026-12-20", "2026-12-15")).toEqual([]);
  });
});

describe("Move it too", () => {
  // Acceptance: "'Move it too' shifts every ping by the same amount". Fri 7 PM to Sat 8 PM is a day and an hour.
  // Break: only the day moved, or only the first ping.
  it("shifts every ping by as much as the promise moved", () => {
    const pings = [
      { day: "2026-12-11", time: "09:00" },
      { day: "2026-12-18", time: "18:00" },
    ];
    expect(shiftPings(pings, { day: "2026-12-18", time: "19:00" }, { day: "2026-12-19", time: "20:00" })).toEqual([
      { day: "2026-12-12", time: "10:00" },
      { day: "2026-12-19", time: "19:00" },
    ]);
    expect(shiftPings(pings, { day: "2026-12-18", time: null }, { day: "2026-12-20", time: "20:00" })).toEqual([
      { day: "2026-12-13", time: "09:00" },
      { day: "2026-12-20", time: "18:00" },
    ]);
  });

  // The 3 AM day end: Monday 11 PM to Monday 12:30 AM (Tuesday on the calendar) is an hour and a half later. Break:
  // 12:30 AM read as the start of Monday, shifting the ping 22 and a half hours back.
  it("reads a time before 3 AM as the end of its day", () => {
    expect(shiftPings([{ day: "2026-12-21", time: "22:00" }], { day: "2026-12-21", time: "23:00" }, { day: "2026-12-21", time: "00:30" })).toEqual([
      { day: "2026-12-21", time: "23:30" },
    ]);
  });

  // Moving back where it was brings every ping back. Break: rounding or the day end making a round trip drift.
  it("comes back to the same pings when moved back", () => {
    const clock = fc.integer({ min: 0, max: 24 * 60 - 1 }).map((m) => `${String(Math.floor(m / 60)).padStart(2, "0")}:${String(m % 60).padStart(2, "0")}`);
    const day = fc.integer({ min: 0, max: 800 }).map((n) => addDays("2026-01-01", n));
    const when = fc.record({ day, time: fc.option(clock, { nil: null }) });
    fc.assert(
      fc.property(fc.array(fc.record({ day, time: clock }), { maxLength: 4 }), when, when, (pings, from, to) => {
        expect(shiftPings(shiftPings(pings, from, to), to, from)).toEqual(pings);
      }),
    );
  });
});
