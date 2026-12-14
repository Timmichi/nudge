import { describe, expect, it } from "vitest";
import type { BoardBubble } from "./today.js";
import { backLine, birthdayWords, clockWord, dayWord, wordsOf } from "./words.js";

// The words on a bubble (spec F5's rhythm words; specs/004-today, question D). Break: a wrong day word, a time written
// wrong, or a label for the wrong kind.
const today = "2026-12-08"; // a Tuesday
const createdAt = new Date("2026-12-01T00:00:00Z");
const promise = (time: string | null = null): BoardBubble => ({
  id: "p",
  kind: "promise",
  nudgeType: null,
  day: today,
  time,
  createdAt,
});
const nudge = (nudgeType: BoardBubble["nudgeType"], day: string | null = null): BoardBubble => ({
  id: "n",
  kind: "nudge",
  nudgeType,
  day,
  time: null,
  createdAt,
});

describe("the words on a bubble", () => {
  const now = { date: today, hour: 10 };
  it.each([
    ["a promise with a time", promise("18:00"), "Promise · 6 PM", null],
    ["a promise at half past", promise("18:30"), "Promise · 6:30 PM", null],
    ["a promise with no time", promise(), "Promise", null],
    ["a birthday today", nudge("birthday", today), "Birthday · today", null],
    ["a birthday on Saturday", nudge("birthday", "2026-12-12"), "Birthday · Sat", null],
    ["a rhythm due Friday", nudge("rhythm", "2026-12-11"), "Rhythm · due Fri", "This, or any catch-up by Fri"],
    ["a rhythm due today", nudge("rhythm", today), "Rhythm · due today", "This, or any catch-up today"],
    ["a rhythm 2 days overdue", nudge("rhythm", "2026-12-06"), "Rhythm · 2 days overdue", "This, or any catch-up"],
    ["a rhythm 1 day overdue", nudge("rhythm", "2026-12-07"), "Rhythm · 1 day overdue", "This, or any catch-up"],
    ["a rhythm due in 8 days", nudge("rhythm", "2026-12-16"), "Rhythm · due Dec 16", "This, or any catch-up by Dec 16"],
    ["a just-in-time nudge for today only", nudge("just_in_time"), "Nudge · today only", null],
    ["a just-in-time nudge about Thursday", nudge("just_in_time", "2026-12-10"), "Nudge · Thu", null],
  ] as [string, BoardBubble, string, string | null][])("%s", (_case, bubble, label, line) => {
    expect(wordsOf(bubble, now)).toEqual({ label, line });
  });

  // specs/006-nudges: a rhythm nudge shows from its day and is due on its due_on. Break: the words reading the day it
  // shows from (one showing from Tuesday, due Friday, would say "due today" on Tuesday).
  it("reads a rhythm nudge's due day, not the day it shows from", () => {
    const shown = { ...nudge("rhythm", today), dueOn: "2026-12-11" };
    expect(wordsOf(shown, { date: today, hour: 10 })).toEqual({
      label: "Rhythm · due Fri",
      line: "This, or any catch-up by Fri",
    });
  });

  // Spec F2's words: "due tonight" from 6 pm.
  it("says tonight for a rhythm due today from 6 pm", () => {
    expect(wordsOf(nudge("rhythm", today), { date: today, hour: 18 }).label).toBe(
      "Rhythm · due tonight",
    );
  });

  it("names a weekday only within the next 6 days", () => {
    expect(dayWord("2026-12-14", today)).toBe("Mon");
    expect(dayWord("2026-12-15", today)).toBe("Dec 15");
  });

  it("writes midnight and noon as 12", () => {
    expect(clockWord("00:00")).toBe("12 AM");
    expect(clockWord("12:05")).toBe("12:05 PM");
  });
});

// specs/006-nudges "Birthday" (decided 2026-12-12): "BIRTHDAY · DEC 19" the week before, "Birthday · today" on the day
// (the app hides it when birthdayToday is true), "Turns 30" with a year, else no line. Break: a weekday in the label,
// the age off by one, birthdayToday on the week-before nudge, or Feb 29 not falling on Feb 28.
describe("a birthday nudge's words", () => {
  const leo = { month: 12, day: 19, year: 1996 };
  it("names the date the week before, with the age it turns", () => {
    expect(birthdayWords(leo, "2026-12-12", "2026-12-12")).toEqual({
      label: "Birthday · Dec 19",
      line: "Turns 30",
      birthdayToday: false,
    });
  });
  it("says today on the day, and marks the birthday's own nudge", () => {
    expect(birthdayWords(leo, "2026-12-19", "2026-12-19")).toEqual({
      label: "Birthday · today",
      line: "Turns 30",
      birthdayToday: true,
    });
  });
  // Review of #229. Break: the rainbow (and no label) the day after, on a birthday nudge left open.
  it("isn't the birthday's own look the day after", () => {
    expect(birthdayWords(leo, "2026-12-19", "2026-12-20")).toMatchObject({ label: "Birthday · Dec 19", birthdayToday: false });
  });
  it("has no line without a year, and Feb 29 falls on Feb 28", () => {
    expect(birthdayWords({ month: 2, day: 29, year: null }, "2027-02-21", "2027-02-21")).toEqual({
      label: "Birthday · Feb 28",
      line: null,
      birthdayToday: false,
    });
  });
});

// nudge-rebuild-spec F5: the rhythm nudge comes back "the moment it stops covering the rhythm (moved past the due
// day, called off ...), with a one-time line saying why ('Back: dinner moved to Sat')". Due Fri Dec 11, today Tue
// Dec 8. Break: a line for a move that still covers (or never did), the wrong day word, or a name lowercased.
describe("the back line on a rhythm nudge", () => {
  const moved = (text: string, oldDay: string, day: string) => ({ kind: "moved" as const, text, oldDay, day, names: ["Noah"] });
  const due = { start: "2026-11-27", dueOn: "2026-12-11" };
  it("says what took the cover away", () => {
    expect(backLine(due, today, [moved("Dinner", "2026-12-11", "2026-12-12")])).toBe("Back: dinner moved to Sat");
    expect(backLine(due, today, [{ kind: "cancelled", text: "BBQ", day: "2026-12-10", oldDay: null, names: [] }])).toBe(
      "Back: BBQ called off",
    );
    // Review of #231: a friend's name at the start stays as written.
    expect(backLine(due, today, [moved("Noah's drinks", "2026-12-11", "2026-12-12")])).toBe(
      "Back: Noah's drinks moved to Sat",
    );
  });
  it("says nothing for a move that still covers, or one that never did", () => {
    expect(backLine(due, today, [moved("Dinner", "2026-12-10", "2026-12-11")])).toBeNull();
    expect(backLine(due, today, [moved("Dinner", "2026-12-12", "2026-12-13")])).toBeNull();
  });
});
