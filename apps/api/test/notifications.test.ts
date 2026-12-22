import { describe, expect, it } from "vitest";
import { checkInNote, inTheHourAfter, reviewNote, stillOpenNote } from "../src/rules/notifications.js";

// Nudge's own notifications (specs/012-reminders, spec 9): when they're due and what they say.
describe("inTheHourAfter", () => {
  // Due at its time and for the hour after, so a missed minute's run is caught up and none comes an hour late. Across
  // midnight too: a review set for 11:30 PM is still due at 12:10 AM. Break: a window that ends at midnight, or none.
  it("is the hour from its time", () => {
    expect([
      inTheHourAfter("20:00", "19:59"),
      inTheHourAfter("20:00", "20:00"),
      inTheHourAfter("20:00", "20:59"),
      inTheHourAfter("20:00", "21:00"),
      inTheHourAfter("23:30", "00:10"),
    ]).toEqual([false, true, true, false, true]);
  });
});

describe("the words", () => {
  // Spec 9 and docs/copy.md: "Tomorrow: Dinner with Noah, and 2 more plans", and the reason to look tonight. Break: the
  // count counting the first one too, or "and 1 more" next to a name, which reads as another person.
  it("lists tomorrow's promises in the review", () => {
    const dinner = "Dinner with Noah";
    const gym = "Gym";
    expect(reviewNote([dinner, gym, gym])).toEqual({
      title: "Tomorrow: Dinner with Noah, and 2 more plans",
      body: "Moving or calling one off tonight won't count against you.",
      open: "tomorrow",
    });
    expect([reviewNote([gym]).title, reviewNote(["Hotpot with Rachel", gym]).title]).toEqual([
      "Tomorrow: Gym",
      "Tomorrow: Hotpot with Rachel, and 1 more plan",
    ]);
  });

  // Spec 9: "Basketball with Sam is still open", and how many more, by 3 AM when the day ends. Break: "and 0 more".
  it("names what's still open", () => {
    const basketball = "Basketball with Sam";
    expect([stillOpenNote([basketball]), stillOpenNote([basketball, basketball]).body]).toEqual([
      { title: "Basketball with Sam is still open", body: "Answer by 3 AM", open: "today" },
      "And 1 more · answer by 3 AM",
    ]);
  });

  // Spec 9: "Check-in closes at 8:40 PM" with what's left ("Basketball with Sam, and 2 more to answer from Monday": nudges
  // wait there too, and aren't plans). Break: the time in 24 hours, the day as a date, or "2 more plans".
  it("says when the check-in closes and what's left", () => {
    const basketball = "Basketball with Sam";
    expect(checkInNote("20:40", "2026-12-14", [basketball, basketball, basketball])).toEqual({
      title: "Check-in closes at 8:40 PM",
      body: "Basketball with Sam, and 2 more to answer from Monday",
      open: "check_in",
    });
  });
});
