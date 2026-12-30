import { describe, expect, it } from "vitest";
import { dueTodayNote, inTheHourAfter, lastDayNote, reviewNote, saveNote } from "../src/rules/notifications.js";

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
      { title: "Leo +2 are due tomorrow", body: "Do something for Leo, Mom & Noah. Anything counts.", open: "today" },
      null,
    ]);
  });

  // Spec 9: several friends share one. Break: "Leo & Mom is due", or words that sound as if a text to Leo covers Mom too
  // (from /code-review).
  it("says who is due today, one friend or several", () => {
    expect([dueTodayNote(null, ["Leo"]), dueTodayNote(null, ["Leo", "Mom"]), dueTodayNote(null, null)]).toEqual([
      { title: "Leo is due today", body: "Anything you do for Leo counts.", open: "today" },
      { title: "Leo & Mom are due today", body: "Do something for Leo & Mom. Anything counts.", open: "today" },
      null,
    ]);
  });

  // The words Tim approved on 2026-12-28 (spec "The words"). Break: "anything you do counts" for a promise to meet, or
  // a friend who is due left out beside one.
  it("names today's open promises first", () => {
    expect(dueTodayNote(["Call Leo"], null)).toEqual({
      title: "Promised for today: Call Leo",
      body: "If you've done it, tap Did it in Nudge.",
      open: "today",
    });
    expect([dueTodayNote(["Call Leo"], ["Mom"])?.title, dueTodayNote(["Call Leo", "Gym with Sam"], null)]).toEqual([
      "Promised for today: Call Leo, and Mom is due",
      { title: "Promised for today: Call Leo, and 1 more plan", body: "If you've done one, tap Did it in Nudge.", open: "today" },
    ]);
  });

  // Spec 9's words, and several friends in one. Break: a friend who has to be caught up with left out, or words that make
  // a call or a text sound like the only things that count (Tim, 2026-12-29).
  it("says who the flame waits for", () => {
    const leo = { catchUp: ["Leo"], promised: [] };
    const both = { catchUp: ["Leo", "Mom"], promised: [] };
    expect([lastDayNote(leo, 22), lastDayNote(both, 22).body]).toEqual([
      { title: "Today is the last day to save your 22-day flame", body: "Anything you do for Leo counts.", open: "today" },
      "Do something for Leo & Mom. Anything counts.",
    ]);
    expect([saveNote(leo, 22), saveNote(both, 22).body]).toEqual([
      { title: "Your flame is going out", body: "Catch up with Leo today and it stays at 22.", open: "today" },
      "Catch up with Leo & Mom today and it stays at 22.",
    ]);
  });

  // From /code-review and specs/008-stars-streak, "Coming back": a missed promise needs keeping, so a call isn't enough.
  // Break: telling you a call to Mom saves the flame when it doesn't.
  it("asks for what you promised when that's what the flame waits for", () => {
    const mom = { catchUp: [], promised: ["Mom"] };
    const mixed = { catchUp: ["Leo"], promised: ["Mom"] };
    expect([mom, mixed].flatMap((late) => [lastDayNote(late, 22).body, saveNote(late, 22).body])).toEqual([
      "Do what you promised Mom to save it.",
      "Do what you promised Mom today and it stays at 22.",
      "Catch up with Leo and do what you promised Mom to save it.",
      "Catch up with Leo and do what you promised Mom today and it stays at 22.",
    ]);
  });
});
