import { describe, expect, it } from "vitest";
import { claimsSave, fittedTalk, openings, quotedMessages, TALK_MAX, withoutTimeOffer, withPlainDates } from "./talk-reply.js";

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

  // The same offer in other words (fresh review, 2026-12-23). Break: an honest answer dropped for the can't-help line.
  it.each([
    "Ana's birthday isn't saved yet. Or tell me the date and I'll make a reminder for it.",
    "Want a reminder too? Just tell me when it is, and I'll make one.",
    "If you tell me when it is, I'll make a reminder.",
    "Add it on Ana's page, or give me the date and I'll make a reminder.",
    "If you give me the date, I'll set one up for you.",
    "Or tell me her birthday and I will add a reminder for the week before!",
    "You can also tell me the date, and I'll make you a reminder instead.",
    "Once you tell me the date, I'll set you a reminder.",
    "I'll make a reminder if you tell me the date.",
    "I don't have a birthday for Ana. Let me know the date and I'll add a reminder.",
    "Want a reminder? Tell me the date and I'll add it.",
    "I can make a reminder for it. Tell me the date and I'll add it.",
    "If you'd like a reminder, tell me the date and I'll add one.",
    "Tell me the date and I'll make a reminder for 3 days before.",
    "Tell me what time you'd like, and I'll set a reminder for Friday.",
    "Let me know which day works and I'll set a reminder.",
    "Happy to set a reminder. Tell me the date and I'll add it.",
    "Do you want a reminder for Ana's birthday? It isn't saved. Tell me the date and I'll add it.",
    // The question asks for the day or time (evals, 2026-12-25).
    "Birthday nudges are off for Ana, so nothing will come for it. What's the date? I'll make a reminder.",
    "Ana's birthday isn't saved yet. When is it? Then I'll make a reminder for it.",
    "Which day works for you? I'll set a reminder.",
    "What's the date? I'll make a reminder for 2 days before.",
  ])("lets through %s", (reply) => {
    expect(claimsSave(reply)).toBe(false);
  });

  // Break: a claim let through because the answer also asks for something, or an offer of what the chat can't do (it saves
  // no birthday and has no calendar).
  it.each([
    "I'll make a reminder for Friday.",
    "Got it, I'll set one.",
    "You didn't tell me the time, so I'll make a reminder for 9 AM.",
    "No need to tell me the date, I'll make a reminder.",
    "Tell me the date and I'll make a reminder, and I'll text Noah.",
    "Tell me more, I've added the note, and I'll make a reminder.",
    "Give me the date and I'll make one. Saved.",
    "Ana's birthday isn't saved. Tell me the date and I'll add it.",
    "I don't have a birthday for Ana. Tell me the date and I'll add one.",
    "Want a reminder? Tell me the date and I'll add it to your calendar.",
    "Want a reminder? Give me the date and I'll add it to Ana's page.",
    "Tell me the date and I'll text Ana.",
    // Asks for something else, or has its day already.
    "Let me know how it goes, and I'll set a reminder for Friday at 9.",
    "Let me know how it goes, and I'll set a reminder.",
    "Let me know when you've talked, and I'll set a reminder for Friday.",
    // The question asks for something else, or the reminder has its day or time, or more is done.
    "What's new with Noah? I'll make a reminder.",
    "What's the date? I'll make a reminder for Friday.",
    "What time works? I'll set a reminder for 9.",
    "What time works? I'll set a reminder at noon.",
    "Tell me what time works and I'll set a reminder for 9:30.",
    "What's the date? I'll text Ana.",
    "What's the date? I'll make a reminder, and I'll text Ana.",
    "What's the date? No matter. I'll make a reminder.",
    // The birthday is what "it" is: the reminder is only talked about.
    "Ana's birthday isn't saved, and you have no reminder for it. Tell me the date and I'll add it.",
    "I can't see a reminder for Ana's birthday. Tell me the date and I'll add it.",
    "You have a reminder for dinner. Ana's birthday isn't saved. Tell me the date and I'll add it.",
  ])("still catches %s", (reply) => {
    expect(claimsSave(reply)).toBe(true);
  });

  it.each(talk)("lets through %s", (reply) => {
    expect(claimsSave(reply)).toBe(false);
  });

  // How Nudge works: something is saved when you tap (fresh review, 2026-12-23). Break: "When does it save?" answered with
  // can't help.
  it.each([
    "Your note is saved when you tap Save.",
    "Your reminder is set once you tap Save.",
    "Your promise is done after you tap Did it on Today.",
    "It's added to your reminders as soon as you tap Save.",
    "When you tap Save, your note is saved.",
    "Tap Save on the card and it's added to your notes.",
    "Your reminder is set for Friday once you tap Save.",
    "I can't save it for you, but tap Promise it, and then your promise is made.",
    "You need to tap Add to notes, and it's added to your notes.",
    "Your reminder is set for Friday once you tap Remind me.",
    "Tap **Save** and it's added to your notes.",
    "Tap ‘Remind me’ and your reminder is set.",
  ])("lets through %s", (reply) => {
    expect(claimsSave(reply)).toBe(false);
  });

  // Break: a claim let through because its answer also says where to tap.
  it.each([
    "Your note is saved.",
    "Your note is saved, and when you tap it you can change it.",
    "Your note is saved and opens when you tap it.",
    "Your reminder is set. When you tap it, you can change its day.",
    "Tap the card to change it. Your note is saved.",
    "Added to your notes. Tap one to change it.",
    "Tap the card to change it, your note is saved.",
    "No need to tap Save, your note is saved.",
    "You don't have to tap Save, and it's added to your notes.",
    "Your note is saved so it opens when you tap it.",
    "Your reminder is set for Friday so you can change it once you tap it.",
    "Your reminder is set for Friday, and you can change it when you tap Save.",
  ])("still catches %s", (reply) => {
    expect(claimsSave(reply)).toBe(true);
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

// Break: "can't help" in place of an answer that only offers (evals, 2026-12-24: 5 answers of 32 were thrown away).
describe("an offer of a promise, or of feedback, that waits for you", () => {
  it.each([
    "What's the plan with Noah, and what day is it for? Tell me and I'll put it together as a promise you can save with a tap.",
    "You can still plan something: tell me what and when, and I'll set up a promise you can keep track of.",
    "Tell me the plan and its day, like \"dinner with Noah Fri 7\", and I'll make it ready for you to save with a tap.",
    "Tell me what you want to do with Noah and when, and I'll set up a promise for it.",
    "I don't know that one yet. Do you want to send it as feedback to the Nudge team? If so, I'll send your question as it is.",
    "Tell me what and when, and I'll set up a promise so you can save it with a tap.",
    "Tell me what and when, and I'll set up a promise with Noah and Mia.",
    "Tell me the plan, and I'll set up a promise.",
    "I'll set up a promise if you tell me the day.",
    "Want to send it as feedback? Say yes and I'll send it.",
    "Want to send it as feedback? If so, I'll send the question.",
    "I don't know that one yet. If you'd like, I'll send your question to the makers as feedback.",
    "I don't know that one yet. I'll send it as feedback if you want.",
  ])("lets through: %s", (reply) => {
    expect(claimsSave(reply)).toBe(false);
  });

  it.each([
    "I'll set up a promise for dinner with Noah.",
    "Let me know how it goes, and I'll set up a promise. I'll remind you too.",
    "Tell me the day, and I'll make a promise for Friday.",
    "Tell me the plan and its day, and I'll set up a promise. I've saved your note.",
    "I'll save it so you can save time.",
    "I'll make a note for Friday you can save.",
    "I've made a promise you can save with a tap.",
    "I'll send your question as feedback.",
    "If you'd like, I'll send it to Noah.",
    "I'll send it to Noah if you want.",
    "I'll send your question to the makers as feedback.",
    "Want to send it as feedback? If so, I'll send your question. I'll text Noah too.",
    "Want to send it as feedback? If so, I'll send it to Noah too.",
    "Want to send it as feedback? If so, I'll send it and add a reminder for Friday.",
    "I'll make it ready for you to save, and text Noah for you.",
    "I'll put it in your notes for you to save.",
    "I'll set a reminder for 9 AM for you to save Noah a seat.",
    "Tell me the day, and I'll set up a promise, and add it to your calendar.",
    "Tell me the day, and I'll set up a promise, then text Noah.",
    "Let me know how your day goes, and I'll set up a promise to call Noah at 5 PM.",
    "I'll set up a promise for Friday if you tell me the time.",
  ])("still catches: %s", (reply) => {
    expect(claimsSave(reply)).toBe(true);
  });

  // Break: a reply that repeats itself holds up the server (16 seconds at 8,000 characters, from the review).
  it.each(["I'll make ", "I'll make a promise ", "tell me what day and ", "what day? I'll make a reminder ", "as feedback "])("reads a long run of %j quickly", (piece) => {
    const from = performance.now();
    claimsSave(piece.repeat(Math.ceil(8_000 / piece.length)));
    expect(performance.now() - from).toBeLessThan(3_000);
  });
});

// From /code-review: help with a text comes as one message in quotes.
describe("a message in quotes, for the user to send", () => {
  // Break: "I'll text you" in a message from the user to a friend read as Nudge's own promise, so the help is thrown away.
  it.each(["You could send: \"I'll text you tomorrow, I've booked the table.\"", "Try “I'll remind you!” and see."])("claims nothing: %s", (reply) => {
    expect(claimsSave(reply)).toBe(false);
  });

  // Break: a claim of Nudge's own let through because a title, a button or a message is in quotes beside it.
  it.each([
    "I've added \"Dinner with Noah on Friday\".",
    "You could send \"How did it go today?\" I've added a reminder.",
    "Tap \"Save\". I've added \"Dinner\" too.",
  ])("still catches %s", (reply) => {
    expect(claimsSave(reply)).toBe(true);
  });

  // Break: half a message shown, with its closing quote gone.
  it("is never cut in the middle", () => {
    const reply = "That's hard. Send \"I'm so sorry. Call me any time.\" I've added a reminder.";
    expect(openings(reply)).toEqual([reply, "That's hard. Send \"I'm so sorry. Call me any time.\"", "That's hard."]);
  });

  // Break: a button or a title taken for a message.
  it("is 3 words or more", () => {
    expect(quotedMessages("Tap \"Save\" or “Add to notes”, then send “How are you?”")).toEqual(["How are you?"]);
  });
});

// From /code-review. Break: "You got it!" left alone once the untrue "I've added it" after it is dropped.
it.each(["You got it!", "Sure thing!", "On it!", "Consider it done!"])("keeps no opening after %s", (yes) => {
  expect(openings(`${yes} I've added it.`)).toHaveLength(1);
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
