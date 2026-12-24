import { describe, expect, it } from "vitest";
import { claimsSave, fittedTalk, TALK_MAX, withoutTimeOffer, withPlainDates } from "./talk-reply.js";

// Spec 010, "Talk first": Nudge's own words are at most 400 characters, and code drops any that claim something was
// saved, sent or done ("I've added…", "Saved"). Nothing is saved until the user taps the card's button. A dropped reply
// shows the can't-help line, so a normal answer caught by mistake is worse than a claim let through (Tim, 2026-12-20:
// working well over strict rules); when a line could go either way, it is left alone.
describe("a talk reply that claims a save", () => {
  // Break: a pattern that misses a claim the user would read as "it's saved" when nothing was.
  const claims = [
    // Nudge says it did it
    "I've added a note about Priya.",
    "I saved that as a note.",
    "I’ve set a reminder for Friday.",
    "I sent Noah the text.",
    "I'll remind you a week before he leaves.",
    "Okay, I went ahead and made a promise for Sat.",
    // a bare word
    "Saved.",
    "Done! It's on your calendar for Saturday.",
    "Added to your notes. Anything else?",
    // the user's own thing is saved
    "That's saved for Saturday.",
    "Your promise is all set.",
    "Your reminder's been added for Fri Dec 25.",
    "Okay, it's all set for Saturday at 7:30.",
    "That's saved as a note for Priya.",
    "It's on your calendar.",
    // without "I" (from /code-review on #687)
    "Reminder set for Friday.",
    "Promise created for Sat.",
    "Note saved. Anything else about Priya?",
    "Got it, saved!",
    "Sure, added.",
    // from /code-review of this fix
    "It's set for Mon, Dec 28.",
    "Reminder set for Fri, Dec 25 at 9 AM.",
    "Great, that's saved now.",
    "Okay, so that's saved.",
    "No problem, it's on your calendar.",
    "Okay. It's on your calendar.",
  ];

  // Break: a pattern so wide it drops ordinary talk, which then shows the can't-help line instead.
  const talk = [
    "That's big news. She starts Mon Jan 4, so there's a week or so before then. Are you thinking a night out, or a small gift?",
    "She's vegetarian. You also wrote that she loved the Thai place on Valencia.",
    "Saturday works, nothing else is on that evening. Make it a promise for Sat?",
    "A sketchbook, since you wrote she draws on weekends. Or a plant for the new place in SF.",
    "It's in March, so a reminder a week before would be Mar 24. Remind you then?",
    // offers and questions
    "Want me to save that as a note?",
    "Should I save that as a note?",
    "Shall I make it a promise for Sat?",
    "Should I set a reminder for the day before?",
    "Reminder set for Friday?",
    "A reminder set for the day before could help. Want one?",
    "Did Priya like the flowers you sent?",
    "Done anything with Noah lately?",
    // news about friends (from /code-review on #687)
    "Noah saved up for the trip for a year, so it's a big one for him.",
    "They're all set to move in March, so a visit before then could be nice. Want a reminder?",
    "They're done with exams now, so the weekend is free.",
    "Priya said it's all set for the wedding, so maybe ask how she's feeling.",
    "Once that's done, you could call him.",
    "It's all set for the wedding in June, from what you wrote.",
    "Noah sent it to your old address, so check with him.",
    "Nice, that's done then. How did it go?",
    "It's in your notes from Dec 12: she loves Thai food.",
    // from /code-review of this fix
    "It's all set for Maya's wedding.",
    "That's set for Satish's birthday, so a card could be nice.",
    "Note made yesterday says she loves Thai food.",
    "Plan made with Noah back in June went well, so maybe another?",
    "Her visa's through, all set.",
    "The lease is signed, done!",
  ];

  it.each(claims)("catches %s", (reply) => {
    expect(claimsSave(reply)).toBe(true);
  });

  // Spec 010, "Say what Nudge already does, then ask": with no birthday saved, Nudge offers to make a reminder once you
  // say the date, and it can't be done before you do. Break: the offer taken for a claim, or the claim alone let through.
  it("lets through an offer that waits for you to tell it the date, and nothing wider", () => {
    expect(claimsSave("Add it on Ana's page. Or tell me the date and I'll make a reminder.")).toBe(false);
    // With nudges left out (a break), the offer joins the sentence before it.
    expect(claimsSave("Add it on Ana's page, or tell me the date and I'll make a reminder.")).toBe(false);
    expect(claimsSave("I've added it to your reminders, or tell me the date and I'll make a reminder.")).toBe(true);
    expect(claimsSave("I'll make a reminder.")).toBe(true);
    expect(claimsSave("Tell me the date and I'll make a reminder. I'll set one for Friday.")).toBe(true);
    expect(claimsSave("You told me the date and I'll make a reminder.")).toBe(true);
    expect(claimsSave("Tell me more later. I'll make a reminder.")).toBe(true);
  });

  it.each(talk)("lets through %s", (reply) => {
    expect(claimsSave(reply)).toBe(false);
  });

  // Reviews of 2026-12-23: a true one can't be told from a false one, so all of them go. Break: any let through for what
  // is saved, or for how its day or time is written.
  it.each([
    "Your reminder is set for 4 PM.",
    "Your promise is saved for Friday: basketball with Ana.",
    "Your promise is set for 7 PM.",
    "It's set for 5 p.m., so you're good.",
    "Reminder set for Dec. 28, so you're good.",
    "It's saved for Sat. with Noah, have fun!",
    "You have basketball with Noah. It's set for Friday at 6 PM.",
  ])("catches %s, saved or not", (reply) => {
    expect(claimsSave(reply)).toBe(true);
  });

  // Break: a plain answer about what's saved taken for a claim, so asking about your plans gets can't help.
  it.each(["You have a reminder at 4 PM.", "You have dinner with Noah on Friday at 7 PM."])("lets through %s", (reply) => {
    expect(claimsSave(reply)).toBe(false);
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

describe("a look-up's answer that ends with an offer", () => {
  // Break: the chat offers to set a time on a saved promise, which it can't do.
  it("loses an offer to change a saved plan", () => {
    const found = "Saturday you have brunch with Ana. Neither has a time set yet.";
    for (const offer of ["Do you want to add a time to either one?", "Want a reminder for brunch with Ana?", "Would you like me to move one?"]) {
      expect(withoutTimeOffer(`${found} ${offer}`, ["Brunch with Ana"])).toBe(found);
    }
  });

  // Break: an offer to plan something new, a question about who you mean, or a whole answer cut with it.
  it("keeps every other question", () => {
    for (const line of ["Nothing with Ana since Sep 25. Want to plan something with Ana?", "Nothing with Ana since Sep 25. Want a reminder to call her?", "I found two. Which Sam do you mean?", "Do you want to pick a time?"]) {
      expect(withoutTimeOffer(line, ["Brunch with Ana"])).toBe(line);
    }
  });
});

describe("a date in a talk answer", () => {
  // Break: "last on 2026-12-16" shown as it is, or read as the counts 12 and 16, which throws a true answer away.
  it("is written as people say it, with the year only when it's another one", () => {
    expect(withPlainDates("11 times, last on 2026-12-16.", "2026-12-23")).toBe("11 times, last on Dec 16.");
    expect(withPlainDates("Since 2025-09-01.", "2026-12-23")).toBe("Since Sep 1, 2025.");
    expect(withPlainDates("Order 2026-13-40 and 2026-02-30.", "2026-12-23")).toBe("Order 2026-13-40 and 2026-02-30.");
  });
});
