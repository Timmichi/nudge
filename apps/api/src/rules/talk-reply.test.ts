import { describe, expect, it } from "vitest";
import { claimsSave, fittedTalk, TALK_MAX } from "./talk-reply.js";

// Spec 010, "Talk first": Nudge's own words are at most 400 characters, and code drops any that claim something was
// saved, sent or done ("I've added…", "Saved"). Nothing is saved until the user taps the card's button.
describe("a talk reply that claims a save", () => {
  // Break: a pattern that misses a first-person "I've added" or a bare "Saved." (the spec's own two examples).
  it("is caught when Nudge says it saved, added, sent or set something", () => {
    for (const reply of [
      "I've added a note about Priya.",
      "Saved.",
      "Done! It's on your calendar for Saturday.",
      "I saved that as a note.",
      "I’ve set a reminder for Friday.",
      "Added to your notes. Anything else?",
      "That's saved for Saturday.",
      "I sent Noah the text.",
      "Your promise is all set.",
      "I'll remind you a week before he leaves.",
      "Okay, I went ahead and made a promise for Sat.",
    ]) expect(claimsSave(reply), reply).toBe(true);
  });

  // Break: a pattern so wide it drops ordinary talk, which then shows the can't-help line instead (the board's lines).
  it("lets ordinary talk and offers through", () => {
    for (const reply of [
      "That's big news. She starts Mon Jan 4, so there's a week or so before then. Are you thinking a night out, or a small gift?",
      "She's vegetarian. You also wrote that she loved the Thai place on Valencia.",
      "Saturday works, nothing else is on that evening. Make it a promise for Sat?",
      "Want me to save that as a note?",
      "Should I save that as a note?",
      "Shall I make it a promise for Sat?",
      "Should I set a reminder for the day before?",
      "Did Priya like the flowers you sent?",
      "Noah saved up for the trip for a year, so it's a big one for him.",
      "It's in March, so a reminder a week before would be Mar 24. Remind you then?",
      "A sketchbook, since you wrote she draws on weekends. Or a plant for the new place in SF.",
      // From /code-review: news about friends that reads like "all set" or "done".
      "They're all set to move in March, so a visit before then could be nice. Want a reminder?",
      "They're done with exams now, so the weekend is free.",
      "Done anything with Noah lately?",
    ]) expect(claimsSave(reply), reply).toBe(false);
  });
});

describe("a talk reply over 400 characters", () => {
  const sentence = (n: number) => `${"a".repeat(n - 1)}.`;

  // Break: an off-by-one at 400, or counting UTF-16 units so an emoji or accent makes a fitting reply too long.
  it("is kept whole up to 400 characters, counted as a person counts them", () => {
    expect(TALK_MAX).toBe(400);
    expect(fittedTalk(sentence(400))).toBe(sentence(400));
    const accented = `${"é".repeat(399)}.`;
    expect(fittedTalk(accented)).toBe(accented);
  });

  // Break: cutting mid-sentence, or throwing a long reply away when its first sentences fit (Tim: working well over
  // strict rules, 2026-12-20).
  it("is cut at the last full sentence that ends within 400", () => {
    const first = "Priya starts the new job on Mon Jan 4.";
    const second = `${"b".repeat(300)}?`;
    const third = `${"c".repeat(100)}!`;
    expect(fittedTalk(`${first} ${second} ${third}`)).toBe(`${first} ${second}`);
  });

  // Break: cutting after "Dr." as if it ended a sentence, leaving "…ask Dr." as Nudge's reply.
  it("never cuts after a title like Dr. or Mrs.", () => {
    expect(fittedTalk(`Ask Dr. ${"p".repeat(395)} about it.`)).toBeNull();
    expect(fittedTalk(`Ask Mrs. Patel. ${"q".repeat(400)}.`)).toBe("Ask Mrs. Patel.");
  });

  // Break: keeping a cut word or half a sentence when no full sentence fits.
  it("is dropped when no full sentence fits", () => {
    expect(fittedTalk(`${"f".repeat(401)}.`)).toBeNull();
    expect(fittedTalk("g ".repeat(250))).toBeNull();
  });

  // Break: an empty reply shown as Nudge's line.
  it("is dropped when empty", () => {
    expect(fittedTalk("   ")).toBeNull();
  });
});
