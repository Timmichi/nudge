import { describe, expect, it } from "vitest";
import { sameTitle, savedClash, savedTwin, type SavedPromise } from "./same-promise.js";

// specs/010-nudge-agent, "No second copy of a saved promise": a promise card the chat would offer for a friend on a day
// where an open promise with the same or nearly the same words is saved. Tim's two "Call Rachel about Bible reading"
// promises (staging, 2026-12-22) are the worked example.
const RACHEL = "rachel";
const NOAH = "noah";
const saved: SavedPromise = { id: "p1", what: "Call Rachel about Bible reading", day: "2026-12-22", time: null, friendIds: [RACHEL] };

describe("the same plan", () => {
  // Break: comparing titles letter for letter, so a changed word or case lets a second copy through.
  it("is the same words in any case, or nearly the same words", () => {
    expect(sameTitle("Call Rachel about Bible reading", "call rachel about bible reading")).toBe(true);
    expect(sameTitle("Call Rachel about Bible reading", "Call Rachel about Bible study")).toBe(true);
    expect(sameTitle("Call Rachel", "Call Rachel about Bible reading")).toBe(true);
    expect(sameTitle("Dinner with Noah", "Have dinner with Noah")).toBe(true);
    expect(sameTitle("Call Rachel's mom", "Call Rachel’s mom")).toBe(true);
  });

  // Break: a looser match (any word in common) that blocks a second, different plan with the same friend.
  it("is another plan when the thing to do differs", () => {
    expect(sameTitle("Call Rachel", "Text Rachel")).toBe(false);
    expect(sameTitle("Dinner with Noah", "Call Noah")).toBe(false);
    expect(sameTitle("Call Rachel about Bible reading", "Get Rachel a birthday card")).toBe(false);
  });
});

describe("a card repeating a saved promise", () => {
  // Tim's message: the same promise, same day, same friend.
  it("is found by the same day, a friend in common and the same plan", () => {
    const card = { what: "Call Rachel about Bible reading", day: "2026-12-22", friendIds: [RACHEL] };
    expect(savedTwin(card, [saved])).toEqual(saved);
    expect(savedTwin({ ...card, what: "Call Rachel about Bible study" }, [saved])).toEqual(saved);
    expect(savedTwin({ ...card, friendIds: [NOAH, RACHEL] }, [saved])).toEqual(saved);
  });

  // Break: matching by title alone, so a call with Rachel tomorrow or a call with Noah today looks like a copy.
  it("is none on another day, with another friend, or with no day yet", () => {
    const card = { what: "Call Rachel about Bible reading", day: "2026-12-22", friendIds: [RACHEL] };
    expect(savedTwin({ ...card, day: "2026-12-23" }, [saved])).toBeNull();
    expect(savedTwin({ ...card, friendIds: [NOAH] }, [saved])).toBeNull();
    expect(savedTwin({ ...card, friendIds: [] }, [saved])).toBeNull();
    expect(savedTwin({ ...card, day: null }, [saved])).toBeNull();
  });
});

describe("a plan at about the same time", () => {
  const dinner: SavedPromise = { id: "p2", what: "Dinner with Noah", day: "2026-12-25", time: "19:00", friendIds: [NOAH] };

  // Break: checking only the same minute, so dinner at 7 and dinner at 8 raise nothing (Tim, golden set #2).
  it("is one under 2 hours away, whoever it's with", () => {
    expect(savedClash({ day: "2026-12-25", time: "20:00" }, [dinner])).toEqual(dinner);
    expect(savedClash({ day: "2026-12-25", time: "17:01" }, [dinner])).toEqual(dinner);
  });

  // From a review. Break: 12:30 AM taken for the day's start, 23 hours from 11:30 PM on the same Nudge day (until 3 AM).
  it("counts past midnight as the end of the same day", () => {
    const late = { ...dinner, time: "23:30" };
    expect(savedClash({ day: "2026-12-25", time: "00:30" }, [late])).toEqual(late);
    expect(savedClash({ day: "2026-12-25", time: "01:30" }, [late])).toBeNull();
    expect(savedClash({ day: "2026-12-25", time: "03:00" }, [{ ...dinner, time: "02:30" }])).toBeNull();
  });

  // Break: warning about every plan on the day, or about one with no time.
  it("is not one 2 hours away, on another day, or with no time", () => {
    expect(savedClash({ day: "2026-12-25", time: "21:00" }, [dinner])).toBeNull();
    expect(savedClash({ day: "2026-12-26", time: "19:00" }, [dinner])).toBeNull();
    expect(savedClash({ day: "2026-12-25", time: null }, [dinner])).toBeNull();
    expect(savedClash({ day: "2026-12-25", time: "19:00" }, [{ ...dinner, time: null }])).toBeNull();
  });

  // Break: naming the first plan saved, not the one nearest the new time.
  it("is the closest of two", () => {
    const drinks = { ...dinner, id: "p3", what: "Drinks with Rachel", time: "20:30" };
    expect(savedClash({ day: "2026-12-25", time: "20:00" }, [dinner, drinks])).toEqual(drinks);
  });
});
