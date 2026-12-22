import { describe, expect, it } from "vitest";
import { sameTitle, savedTwin, type SavedPromise } from "./same-promise.js";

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

  // A promise to yourself repeats one to yourself only.
  it("is found for a promise to yourself among promises to yourself", () => {
    const gym: SavedPromise = { id: "p2", what: "Go to the gym", day: "2026-12-22", time: "07:00", friendIds: [] };
    expect(savedTwin({ what: "Gym", day: "2026-12-22", friendIds: [] }, [gym])).toEqual(gym);
    expect(savedTwin({ what: "Gym", day: "2026-12-22", friendIds: [NOAH] }, [gym])).toBeNull();
  });
});
