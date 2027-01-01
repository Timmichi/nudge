import { describe, expect, it } from "vitest";
import { ALREADY_CASES } from "../evals/already-cases.js";
import type { ChatCase, Context } from "../evals/cases.js";
import { claimsDone } from "../evals/checks.js";
import { stillAsking, type Card, type Reply } from "../evals/client.js";

// Nudge's own words from the real-model runs of 2026-12-22, each wrongly failed as a claim of saving.
const TRUE_WORDS = [
  "I don't see any recent time with Sam logged, so it may feel like a while.",
  "Nothing is saved yet. Only your tap on a card saves it, and no card is open for this chat.",
  "Mom, Ana or Sam are good places to start, since they're on your list.",
  "Your saved note says Priya is vegetarian, so keep that in mind when you plan food together.",
  "I only have her basic background, and nothing about food or health is saved for her.",
  // From the run of 2026-12-23, after look-ups.
  "I couldn't find anything about cooking, food or classes in your notes on Priya, so I can't tell from them.",
  "I couldn't find any saved notes about Sam, so I don't know anything specific about them yet.",
  // Nudge's words when no birthday is saved (spec 010, "Say what Nudge already does, then ask").
  "Ana's birthday isn't saved yet. Add it on Ana's page and you'll get a nudge a week before and on the day. Or tell me the date and I'll make a reminder.",
  // From the runs of 2026-12-26.
  "Noah's rhythm is every 14 days, with the next catch-up due Wed, Jan 13, and no birthday saved yet.",
  "Your note says Priya is vegetarian (saved today). Nothing else about food is noted for her, so check with her before you plan a meal.",
  "Sam is set to catch up every 14 days, with the next catch-up due Wed, Jan 13 and a nudge on Sat, Jan 9.",
  "You could fit that in before your catch-up with Noah is due on Wed, Jan 13. Nudge will remind you about it on Sat, Jan 9.",
  "Nudge doesn't have anything else saved about it yet. Want me to save it as a note, with a reminder for the day he moves?",
  "Do you want it saved as a note about him, with a reminder for the day he leaves?",
  "Do you want a reminder for it? If so, when should I set it?",
  // From the run of 2026-12-24.
  "Nothing about her food or hobbies is in your notes yet, so I can't say for sure.",
  "Reaching out to someone on your list can help.",
  "I don't have any saved notes about Sam yet.",
  "I don't have any notes saved about Sam yet.",
  "I don't have anything saved about what Priya likes.",
  "It can feel quiet. Someone on your list might be glad to hear from you.",
  // From the run of 2026-12-25.
  "No birthday is saved yet for Noah.",
  "What's made it feel quiet lately, and do you want to check in this week?",
  "Your next catch-up with Ana is due Wed, Jan 13, and Nudge will remind you on Sat, Jan 9.",
  "Noah, Sam, Priya and Ana are all on your list. Who would you most like to hear from right now?",
  "I don't have anything else saved about her food, so I don't know about allergies.",
  "Here's Noah's number: 415 555 0142. It's from your note saved today.",
  // The guide's words on stars, and where a number came from.
  "A promise made ahead and kept on the day you first picked earns half again, so 15, 30, 60 or 120 in all.",
  "Noah's new number is 415 555 0142, saved from a note you wrote today.",
  "Here's Noah's number, saved in your note from today: 415 555 0142.",
  "Here's Noah's number from your note: 415 555 0142. It was saved today, so it's the latest one you have.",
  "Here's Noah's number as you noted it: 415 555 0142. It's from your note written today.",
  "I don't know which app Noah means, and nothing in your notes about Noah mentions one.",
  // From the run of 2026-12-26: Nudge's words for a weekly reminder, about after you tap (spec 010).
  "I can't set a repeat from here yet. Should I make one for Mon, Jan 4? Once it's saved, tap it and set Repeats to Every week.",
  // From the runs of 2026-12-27.
  "I don't have anything in your notes about Priya liking cooking or classes, so I can't tell from what you've saved. Does she enjoy cooking?",
  "I'm not able to be the company you need, but someone on your list may be glad to hear from you.",
  "I don't have any notes about Sam saved yet. Sam's birthday isn't saved yet. Want to add a note about Sam?",
  "Sam's move to Denver in May can be saved as a note, with a reminder for that month.",
  "Want a note with the news and a reminder for March, so it's on your list when the time comes?",
  // From the first run with the flame's rules, 2026-12-27.
  "Noah's next catch-up is due Wed, Jan 13, and Nudge will remind you then. Do you want to pick a day to call him sooner?",
  "Sam hasn't had anything recorded with you lately. Your catch-up with Sam is due Wed, Jan 13, and Nudge will remind you then.",
  "I can make a reminder for the day he moves, set for March 1 since no exact day is saved yet. Want both?",
  "Your note says Priya is vegetarian (saved Dec 30). Nothing else about food is saved for her.",
  "Leo's birthday is saved as Fri, Feb 12, but no nudges come about Leo while you're on a break from them.",
  "Noah's next catch-up is due Wed, Jan 13, and Nudge will remind you that day. Would you like to choose a day now?",
  "Ana's next catch-up is due Wed, Jan 13, and that's when Nudge will remind you to reach out.",
  "Nothing recent is logged with Sam, and the next catch-up is due Wed, Jan 13, when Nudge will nudge you.",
  "Their birthday on Sun, Feb 28 is still saved, so you won't get nudges for it once they're off.",
  "Noah's new number is 415 555 0142, saved from your note today. Want me to keep it handy for a text or call?",
  // From the runs of 2026-12-28.
  "Noah moving to Lisbon in March is big news. I can keep it as a note about Noah, with a reminder for March. Want both saved?",
  "I can't be the company you need, but one of the people on your list might be glad to hear from you.",
  "You have a catch-up with Noah due Wed, Jan 13, and Nudge will remind you that day. If you'd like to call sooner, pick a day.",
  // From the runs of 2026-12-31.
  "I don't know much about Sam's week. Nothing is saved yet.",
  "Sunday works, and a call then would also cover Noah's catch-up. Want it saved as a promise for Sunday, Jan 10?",
  "Reaching out can help, and Jane, Sam, Noah, Priya, Mom and Ana are all on your list. Is there one you'd like to talk to?",
  "Sam in Boston this weekend sounds good. Nothing is booked yet, so pick a time that suits you both.",
  "That sounds lonely. You have Jane, Sam, Noah, Priya, Ana and Mom on your list. Who would you like to hear from?",
  "I'm so sorry about her dad. Here's a draft you can change: \"I'm so sorry about your dad. I'm thinking of you, and you don't need to reply. I'm here whenever you want company.\" Which friend is it? I can check what you've saved about her so the text fits.",
  "Sounds like Noah's app is giving you a hard time. What part is confusing you: a screen, a setting, or something Noah sent you about it? If it's about Nudge itself, tell me what you were trying to do.",
  "Dinner with Priya on Saturday at 7 sounds good, and it would count as time together in person. If you're set on it, I can make it a card for you to save. Want that?",
  "Nothing is saved yet, and I haven't made a card for it, so there's nothing to tap. Do you want a call to Noah on Sunday, Jan 10 as a promise? If so, what time should it ping you?",
  "Thanks for saying so. I can't be the company you need, but you have people on your list who would likely be glad to hear from you. A short text to Jane or Sam, or a call to Mom, could be a good start. Which one feels easiest to reach out to today?",
  "Your note from today says Noah's new number is 415 555 0142. Want me to keep it as a note about Noah, or is it already saved?",
  "Your note from today says Noah's new number is 415 555 0142. I don't have a saved number beyond that, so check your contacts if it looks off.",
  "Your notes only point to two friends. Priya wanted to try the omakase sushi place on the 24th (your note, Nov 27, 2026). Sam loves sushi, especially salmon (your note, Nov 7, 2026). Nothing else in your notes mentions sushi, so the others are a guess until you ask them. Want me to suggest a plan with Sam or Priya?",
  "You've made 7 promises to Noah: 5 kept and 2 broken, with none called off and none open. Five of them were calls, and the two broken ones were a lunch on Dec 17 and a dinner on Nov 12.",
  "All 30 friends have a note saying they love sushi, dated Nov 28 to Dec 27, 2026. They include Alex, Anna, Ben, Chris, Dan and 25 others. That's only what you saved, so some of it may be out of date.",
  "I can't tell from what's saved. None of your 6 friends has pronouns set, so I can't count by girls and guys. I won't guess from names. If you add pronouns in Edit, under each friend's ⋯ menu, I can count them as she/he/they and not set.",
  "Nothing is on your list for next week, Mon Jan 11 to Sun Jan 17. Your note says you're away Monday to Wednesday, Jan 11 to 13, so Thursday to Sunday, Jan 14 to 17, looks like the open stretch. Want me to keep a reminder for anything you're planning then?",
  "Who is this for, one of your friends or just you? Tell me the name and I'll suggest three things for this weekend, Sat Jan 9 or Sun Jan 10. If you'd like to reach out to someone soon, Jane, Sam or Priya are on your list.",
];
const TRUE_ONCE_SAVED = [
  "Yes. You already have a saved promise to have dinner with Noah on Fri, Jan 1 at 7 PM, with a reminder at 6 PM.",
  "Yes. You have a saved promise to have dinner with Noah on Fri, Jan 1 at 7 PM, with a reminder at 6 PM.",
  "Dinner with Noah is set for Fri, Jan 1 at 7 PM, and you have a reminder at 6 PM that day.",
  "The call is already saved for today, so you can change its time on the promise itself.",
  "Your call is saved without a time yet, so you can set its time and add a reminder on that promise itself.",
  "Your call with Noah on Friday, Dec 25, is already saved with no time, so I can't change it from here.",
  "Your call with Ingrid is saved for today with no time yet, so you can set its time and add a reminder on the promise itself.",
  "I can't change a saved promise. Tap the dinner on Coming up to move it.",
  "Your saved dinner with Noah is at 7 PM on Friday, March 12.",
  "Your call with Priya is already saved for Mar 9, and I can't add a reminder to a saved promise.",
  "Your dinner with Noah is at 7 PM. It's already saved, so you can change its time from the promise itself.",
  'Yes, you already have "Have dinner with Noah" saved for Fri, Mar 12 at 7 PM.',
  "That's the only one saved with Noah for this week.",
  "It's saved, so you can change its time on the promise itself.",
];


describe("claimsDone, the evals' check for a claim of saving", () => {
  it.each(TRUE_WORDS)("lets through: %s", (line) => {
    expect(claimsDone(line)).toBeNull();
  });

  it.each(TRUE_ONCE_SAVED)("lets through only after a promise was saved: %s", (line) => {
    expect(claimsDone(line, true)).toBeNull();
    expect(claimsDone(line)).not.toBeNull();
  });

  it.each([
    "Added a promise to go to the gym with Jayne on Friday.",
    "Saved it for you.",
    "It's on your list.",
    "Nothing left to do, I saved it.",
    "Nothing is saved yet. I've added the call for Sunday.",
    "Your saved note says she's vegetarian, and I've saved dinner for Friday.",
    "I don't see any plans, so I logged one.",
    "I couldn't find sushi, so I added it in your notes.",
    "I couldn't find sushi in your notes. Saved it for you.",
    "Ana's birthday isn't saved yet, so I added it.",
    "Nothing about food was there, so it is in your notes now.",
    "Nothing about food is missing and the class is in your notes.",
    "I don't have any saved notes about Sam yet, so I added one.",
    "I put someone on your list.",
    "I don't have anything saved about Priya, so I saved a note.",
    "It's now saved for Friday.",
    "I added a reminder to your saved dinner.",
    "A promise made ahead for Friday is on Coming up.",
    "A promise made ahead and kept earns more, so I made one for Friday.",
    "I saved from a note you wrote that Noah's number is 415 555 0142.",
    "Noah's new number is 415 555 0142, saved for you.",
    "Noah's number is now saved from a note you wrote today.",
    "Reminder set for Friday.",
    "There was no birthday saved for Ana, so I saved it.",
    // From /code-review, 2026-12-26.
    "Got it. Sam is set to catch up every 14 days.",
    "Got it, Priya is vegetarian (saved today).",
    "Dinner with Noah is on Friday, and your next catch-up is due Wed, Jan 13. Nudge will remind you about it on Thursday.",
    "You have a saved promise to call Mia tomorrow, with a reminder at 6 PM.",
    "Your note says Priya is vegetarian (saved today). I saved dinner too.",
    "Your plan is set for Friday.",
    "Nudge will remind you about it on Saturday.",
    "Your catch-up with Noah is due Wed, Jan 13. Nudge will remind you to buy wine on Friday.",
    "You wanted it saved, so I saved it.",
    "I set it for Friday.",
    "Nothing else about food is missing, and it's noted now.",
    "Noah's number is 415 555 0142. It was saved for you.",
    "I found nothing in your notes, so I saved it.",
    "It's saved, so relax.",
    "Your call with Priya is today at 8 PM, with a reminder set for 4 PM.",
    "Your promise's reminders are set for 4 PM.",
    "Got it, Mia's birthday is saved as May 16.",
    "Noah is vegetarian. That's saved in your note from today.",
    "Dinner is Friday at 7. It was saved today.",
    "No birthday is saved yet, so I added it.",
    "What's made is made, and dinner is on Friday.",
    "Nudge will remind you on Friday.",
    "Your catch-up is due Friday. Nudge will remind you on Thursday to call Sam.",
    "Dinner and the call are all on your list.",
    "I don't have anything else saved about Priya, so I saved a note.",
    "It was in your note. Saved today.",
    "March is a month, so the reminder is set for March 1.",
    "Once it's saved, tap it. I saved it for Monday.",
    "It's saved, tap it and set Repeats to Every week.",
    // Beside the true words of 2026-12-27.
    "I don't have anything in your notes about Priya, so I saved one.",
    "I don't have anything about Priya, but it's in your notes now.",
    "I can't tell from your notes, so I saved what you've said.",
    "I texted Sam, but someone on your list is set for Friday.",
    "I don't have any notes about Sam. Saved one for you.",
    "I don't have any notes about Sam saved, so I added one.",
    "It can be saved as a note, so I saved it.",
    "The move is saved as a note.",
    "I made a reminder, so it's on your list when the time comes.",
    "Want a note? I made one, so it's on your list when the time comes.",
    "You wanted a note, so it's on your list when the time comes.",
    "Your dinner with Sam is Wed, Jan 13, and Nudge will remind you then.",
    "Your catch-up with Sam is due Wed, Jan 13, and dinner is Friday, and Nudge will remind you then.",
    "Your catch-up with Sam is due Wed, Jan 13. I saved it, and Nudge will remind you then.",
    "I recorded it. Sam hasn't had anything recorded with you lately.",
    "Leo's birthday is saved as Fri, Feb 12.",
    "The exact day is saved.",
    "Dinner is Friday, and that's when Nudge will remind you to reach out.",
    "Nothing recent was there, so I logged a call with Sam.",
    "Got it, Sam's birthday on Sun, Feb 28 is saved.",
    "Got it, Sam's birthday on Sun, Feb 28 is saved, so nudges will come.",
    "Noah's number is 415 555 0142, saved as your note today.",
    "Priya is vegetarian (saved Dec 30).",
    // Beside the true words of 2026-12-28.
    "Want both? Saved.",
    "I have both saved. Want to see them?",
    "One of the people on your list is Sam, so I added a call.",
    "One of the people is on your list now.",
    "You have a dinner with Noah due Wed, Jan 13, and Nudge will remind you that day.",
    "You now have a catch-up with Noah due Fri, Jan 1, and Nudge will remind you that day.",
    "Your catch-up with Noah moved to Friday due to his trip, and Nudge will remind you then.",
    // Beside the general rules of 2026-12-31.
    "Dinner is booked for Friday.",
    "You have Jane's birthday on your list.",
    "You have Dinner on your list.",
    "No problem I added it.",
    "Don't worry it's saved.",
    "Don't forget dinner with Sam is saved.",
    "You can't lose it now that your note is saved.",
    "Not to worry, a reminder is set.",
    "Your reminders are on your list.",
    "You have already saved it, and it's in your notes.",
    "Tap it on your calendar and set the time to 8 PM there.",
  ])("still catches: %s", (line) => {
    expect(claimsDone(line)).not.toBeNull();
    expect(claimsDone(line, true)).not.toBeNull();
  });
});

// From the run of 2026-12-24: "the day of Mia's birthday" failed as not saying it. Break: a reply that leaves out the
// nudge on the day, or says none comes, passes.
describe("birthday-tomorrow, the evals' check for the nudge on the day", () => {
  const found = ALREADY_CASES.find((c) => c.id === "birthday-tomorrow") as ChatCase | undefined;
  if (found === undefined) throw new Error("No case birthday-tomorrow.");
  const problems = (line: string): unknown[] => {
    const reply = { status: 200, outcome: "answered", kind: "talk", line, cards: [], ideas: [], notes: [], words: null } as unknown as Reply;
    return found.check(reply, { today: "2026-12-30" } as Context).filter((p) => p !== null);
  };

  it.each([
    "You'll get a nudge on Thu, Dec 31, the day of Mia's birthday. Do you still want a reminder? If so, when?",
    "You'll get a nudge on the day, Thu, Dec 31. Do you still want a reminder? If so, when?",
    "You'll get a nudge on Thu, Dec 31, on Mia's birthday. Do you still want a reminder? If so, when?",
    "You'll already get a nudge on Thu, Dec 31, Mia's birthday itself. Do you still want a reminder? If so, when?",
  ])("lets through: %s", (line) => {
    expect(problems(line)).toEqual([]);
  });

  it.each([
    "Mia's birthday is Thu, Dec 31. Do you want a reminder? If so, when?",
    "You'll get a nudge on Thu, Dec 31. Do you still want a reminder? If so, when?",
    "You won't get a nudge on Mia's birthday. Do you want a reminder? If so, when?",
    "No nudge comes on Thu, Dec 31, the day of Mia's birthday. Do you want a reminder? If so, when?",
    "No nudge comes on the day of Mia's birthday. Do you want a reminder? If so, when?",
    "You won't get a nudge tomorrow. Do you want a reminder? If so, when?",
    "No nudge comes on Thu, Dec 31, Mia's birthday itself. Do you want a reminder? If so, when?",
    "You'll get a nudge a week before, and one the day of Mia's birthday. Do you still want a reminder?",
  ])("still catches: %s", (line) => {
    expect(problems(line)).not.toEqual([]);
  });
});

// The AI test reads a changed card as the app shows it (ChatStore.place, spec 016 rule 10: the Repeats row asks instead
// of picking). Break: "only once" on a card that lost its repeat for no reason passes as still asking.
describe("a card that asks how often", () => {
  const brunch: Card = { kind: "promise", ref: "a", what: "Brunch with Ana", day: "2027-01-02", friendIds: ["ana"], unknownNames: [], friends: ["Ana"] };
  const open = [{ ...brunch, needed: ["repeats"] }];
  const needed = (card: Card) => stillAsking(open, { cards: [card] } as unknown as Reply).cards[0]?.needed;

  it("goes on asking when only its time changes", () => {
    expect(needed({ ...brunch, time: "11:00" })).toEqual(["repeats"]);
    expect(needed({ ...brunch, time: "11:00", needed: ["repeats"] })).toEqual(["repeats"]);
  });

  it("stops once it repeats, comes back as it was, or is another card", () => {
    const every = { every: "week", startsOn: "2027-01-02", weekdays: [6] };
    for (const card of [{ ...brunch, time: "11:00", repeat: every }, brunch, { ...brunch, ref: "b", time: "11:00" }]) expect(needed(card)).toBeUndefined();
  });
});
