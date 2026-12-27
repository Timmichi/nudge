import { describe, expect, it } from "vitest";
import { dueTodayNote, inTheHourAfter, reviewNote } from "../src/rules/notifications.js";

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
  // Spec 9's words: "Tomorrow: Basketball with Sam, and Leo is due", and with nobody promised "Leo is due tomorrow".
  // Break: the count taking in the first promise, "and 1 more" next to a name, which reads as another person, or an
  // empty "Tomorrow:", or a tap opening tomorrow with nothing on it.
  it("lists tomorrow's promises and who is due in the review", () => {
    const [basketball, gym] = ["Basketball with Sam", "Gym with Priya"];
    expect(reviewNote([basketball], ["Leo"])).toEqual({
      title: "Tomorrow: Basketball with Sam, and Leo is due",
      body: "Moving or calling off a promise tonight won't count against you.",
      open: "tomorrow",
    });
    expect(reviewNote(null, ["Leo"])).toEqual({ title: "Leo is due tomorrow", body: "Anything you do for Leo counts.", open: "today" });
    expect([
      reviewNote([basketball], null)?.title,
      reviewNote([basketball, gym], null)?.title,
      reviewNote([basketball, gym, gym], ["Leo", "Mom"])?.title,
      reviewNote(null, ["Leo", "Mom", "Noah"]),
      reviewNote(null, null),
    ]).toEqual([
      "Tomorrow: Basketball with Sam",
      "Tomorrow: Basketball with Sam, and 1 more plan",
      "Tomorrow: Basketball with Sam, 2 more plans, and Leo & Mom are due",
      { title: "Leo +2 are due tomorrow", body: "Anything you do for Leo, Mom & Noah counts.", open: "today" },
      null,
    ]);
  });

  // Spec 9: several friends share one. Break: "Leo & Mom is due".
  it("says who is due today, one friend or several", () => {
    expect([dueTodayNote(["Leo"]), dueTodayNote(["Leo", "Mom"]).title]).toEqual([
      { title: "Leo is due today", body: "A call or a text is enough.", open: "today" },
      "Leo & Mom are due today",
    ]);
  });
});
