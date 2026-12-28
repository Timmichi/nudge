import { describe, expect, it } from "vitest";
import { APP_GUIDE } from "../src/modules/ai/app-guide.js";
import { numbersNotGiven } from "../src/rules/found-numbers.js";
import { fromGuide } from "../src/rules/guide-numbers.js";

// Spec 010, "Answers about Nudge itself": the guide's numbers explain how Nudge works and never back up a count of yours.
// A number that fails drops the answer for the can't-help line. Numbers left over, for an answer with nothing saved in it.
const left = (words: string, asked = "How does it work?", lookedUp = false) =>
  numbersNotGiven(words, [], "2026-12-23", ["Noah", "Priya", "Sam"], fromGuide(APP_GUIDE, asked, lookedUp));

describe("the guide's numbers", () => {
  // Break: a right answer about Nudge dropped because it's told in other words than the guide's (fresh review, 2026-12-23).
  it.each([
    "You get stars for showing up for a friend: 10 for a text, 20 for a call, 40 for meeting up. You can earn up to 400 a week.",
    "You pick 1, 2 or 3 nudges a day on Noah's page.",
    "Meeting up is 40 stars, or 50 if you promised it ahead and kept it.",
    "Promises you delete stay for 30 days, then they're gone.",
    "Deleted reminders last 30 days.",
    "After 30 days promises you deleted are gone for good.",
    "You get 10 stars for texts, 20 for calls and 40 for plans.",
    "Kept your word adds 10 more stars, once a day for each friend.",
    "Keeping a promise on the day you first picked adds 10 bonus stars.",
    "Keep a promise on the day you first picked and it adds 10 extra.",
    "You get 10 extra for keeping a promise on the day you first picked.",
    "Your first friend gives you 100 stars, once.",
    "You get 100 stars to start, when you add your first friend.",
    "You have 30 days to bring them back from Recently deleted.",
    "A call is 20 stars, or 30 if you kept your promise on the day you first picked.",
    "Recently deleted in Settings keeps what you've deleted for 30 days.",
    "It pings an hour before. For one more than 7 days out, it pings 7 days before and that morning.",
    "If you've made a promise ahead and kept it on the day you first picked, meeting up gives you 50 stars instead of 40.",
    "Once you've deleted something, you have 30 days to get it back from Recently deleted in Settings.",
    "One missed day keeps your streak. If you've missed 2 in a row, it starts over.",
    "A promise with a time pings an hour before. If it's over 7 days away, it also pings 7 days before and that morning.",
    "Stars don't buy anything yet. You earn them when you've done something for a friend, from 10 for a text up to 40 for meeting up.",
    "If you kept a promise you made ahead, a text is worth 20 stars instead of 10.",
    "A promise you've moved earns no extra stars, so a call is 20 and not 30.",
    "Because you kept the promise on the day you first picked, it's worth 10 more, so a call goes from 20 to 30.",
    "Texting Noah is 10 stars. Calling him is 20.",
    "Calling Priya is worth 20 stars, or 30 if you promise it ahead and keep it on that day.",
    "You've got 30 days to bring it back. Open Settings, then Recently deleted.",
    "If a promise is more than 7 days away, you get three pings: 7 days before, that morning and an hour before.",
    "Your streak is safe if you miss one day, but 2 missed days in a row start it over.",
    "Once you've earned 400 stars in a week, the rest don't count until the next one.",
    "Stars depend on what you did: 10, 20 or 40. Keeping a promise you made ahead adds 10.",
    "The most a promise with Noah can earn is 50 stars: meeting up is 40, plus 10 when you've kept it on the first day you picked.",
    "Dinner with Noah is worth 40 stars. If you keep it on Friday, the day you first picked, that's 50.",
    "Sushi with Priya would be 40 stars, since you'd be meeting up.",
    "Your call with Noah is 20 stars, or 30 if you keep it on the day you first picked.",
    "Your dinner with Noah is worth 40 stars.",
    "Noah's limit is on his page: pick 1, 2 or 3 nudges a day.",
    "When you delete a promise it isn't gone: you have 30 days to change your mind.",
    "You can still get it back within 30 days of deleting it.",
    "You kept it a day late, so it's the plain 40 stars instead of 50.",
    "Noah's call is worth 20 stars.",
    "Deleted reminders go to Recently deleted. They're kept for 30 days there.",
    "The most stars in a week is 400.",
    "The most stars a call gets is 30.",
    "The total is 50 stars when you keep it on that day.",
    "Your streak grows by 1 every day nobody is late.",
    "Your streak pauses while a friend is 1 or 2 days late, and goes out on the third day.",
    "After it goes out, your streak starts again at 1 once nobody is late.",
    "The check-in stops asking after 6 days.",
    "Your streak pauses while anyone is 1 or 2 days late.",
    "Your streak pauses while Noah is 1 or 2 days late.",
    "The flame goes out when a friend is 3 days late, and starts again at 1.",
    "Drifting means a friend is 1 or 2 days late. From the third day it says Far away.",
    "Drifting means they're 1 or 2 days late.",
    "Drifting means Noah is 1 or 2 days late. From the third day it says Far away.",
    "Drifting means he's 1 or 2 days late, and Far away starts on the third day.",
    "On time means the promises and catch-ups from the last 90 days that weren't late.",
    "Noah says Drifting when he's 1 or 2 days late.",
    "On time counts the promises and catch-ups of the last 90 days that weren't late.",
    "You can say you did it earlier, up to 6 days back.",
    "I did it earlier lets you pick a day up to 6 days back.",
  ])("explain Nudge: %s", (words) => {
    expect(left(words)).toEqual([]);
  });

  // Break: a made-up count of yours or a friend's let through because the guide has the same number.
  it.each<[string, number[]]>([
    ["You've met 3 times, so that's 20 stars.", [3, 20]],
    ["You've earned 40 stars this week.", [40]],
    ["You have 10 stars.", [10]],
    ["Your streak is 5 days.", [5]],
    ["You're at 20 stars.", [20]],
    ["Noah has 3 pips.", [3]],
    ["Noah's pips: 2 of 5.", [2, 5]],
    ["A text is 10 stars. He's down to 2 pips.", [2]],
    ["You kept 3 of 5 promises, and stars are for that.", [3, 5]],
    ["Noah got 3 nudges last week.", [3]],
    ["Priya's 3 kids would love it.", [3]],
    ["Stars come at 27 a day.", [27]],
    ["There are 3 promises with Noah coming up. The next nudge is on Friday.", [3]],
    ["Noah and Priya both have 3 pips.", [3]],
    ["You have 30 days of streak.", [30]],
    ["That's 20 stars in the last 30 days.", [20, 30]],
    ["That was 40 stars last Friday.", [40]],
    ["Noah just turned 30, so expect a nudge.", [30]],
    ["Noah is Drifting, 2 days late.", [2]],
    ["Noah was on time 6 days.", [6]],
    ["You did it earlier, 6 days ago.", [6]],
    ["Noah was on time so far for the last 90 days.", [90]],
    ["Drifting means they're 2 or 3 days late.", [2, 3]],
    ["Drifting means Noah is 1 or 3 days late. From the third day it says Far away.", [1, 3]],
    ["Drifting means Noah is 2 days late.", [2]],
    ["Drifting means they're 1 or 2 days late, and Noah is 2 days late.", [1, 2, 2]],
    ["On time means the promises and catch-ups from the last 30 days that weren't late.", [30]],
    ["On time counts the promises and catch-ups of the last 30 days that weren't late.", [30]],
  ])("never back up a count of yours: %s", (words, wrong) => {
    expect(left(words)).toEqual(wrong);
  });
  it.each([
    "That's a 7 day streak.",
    "You're on a 5-day streak.",
    "Your streak: 7 days.",
    "7 days straight. Your streak is growing.",
    "The streak stands at 20 days.",
    "The flame is at 20.",
    "Your flame is 5 days.",
    "That's a 7 day flame.",
    "Your flame is paused while Noah is 2 days late.",
    "Your best streak was 30 days.",
    "You now have 30 stars.",
    "You have 20 stars.",
    "You have 100 stars.",
    "You have 10 more stars than last week.",
    "You have 10 bonus stars.",
    "You were at 30 stars after the call.",
    "You just hit 400 stars.",
    "You picked up 20 stars yesterday.",
    "You're 20 stars short of 400.",
    "Your stars add up to 50.",
    "What you've earned is 50 stars.",
    "That puts you at 50 stars.",
    "I count 40 stars from Friday.",
    "Dinner with Priya earned 40 stars.",
    "Your promise on Friday earned you 30 stars.",
    "After you kept your promise on Friday, you had 30 stars.",
    "If you've kept count, that's 20 stars for you this week.",
    "There are 3 nudges waiting on Today.",
    "You already got 2 nudges about Priya today.",
    "Your nudges today: 3.",
    "You have 10 reminders set, and each one pings.",
    "Your promises with Noah: 5.",
    "Noah: 3 pips. Priya: 5 pips.",
    "Noah has dropped to 3 pips.",
    "Noah's pips have gone down to 2.",
    "You're down 2 pips with Noah.",
    "He has 2 pips left, so call him.",
    "The drive is 7 miles, so leave early for your promise.",
    "You're doing great because you have 50 stars.",
    "Because you're at 20 stars, you can relax.",
    "Call Noah, because he has 2 pips.",
    "Noah's total is 40 stars.",
    "Yes, her pips are down to 2.",
    "The total is 50 stars.",
    "Noah got the most stars in a week: 50.",
    "His daughter is 5. Want a reminder for her birthday?",
    "It took 3 days. Pips come back slowly.",
  ])("never back up a count of yours: %s", (words) => {
    expect(left(words)).not.toEqual([]);
  });

  // Agreed 2026-12-26: the 5 bars, or pips, are gone from the app. Break: the chat still explaining them.
  it.each([
    "Pips are the 5 small bars under a friend's name.",
    "Each friend has 5 pips. One comes back once you've done something for them on 3 separate days.",
    "The 5 bars under Noah's name show how you've been keeping up with him.",
  ])("never back up bars or pips: %s", (words) => {
    expect(left(words)).toContain(5);
  });

  // Break: "How many stars is a call?" answered with can't help for not saying "stars" again, or a bare number let through
  // when you asked for a count of your own.
  it("back up a short answer to a question about Nudge, but not to one about you", () => {
    expect(left("20, or 30 if you promise it ahead and keep it on that day.", "How many stars is a call?")).toEqual([]);
    expect(left("You have control over how many: 1, 2 or 3 a day for each friend.", "Can I get more nudges?")).toEqual([]);
    expect(left("20.", "How many stars do I have?")).toEqual([20]);
    expect(left("20, or 30 if more people come.", "How many plates should we get?")).toEqual([20, 30]);
  });

  // Break: "20 stars." let through as your count, or the rule told beside it dropped (review, 2026-12-23).
  it.each([
    ["How many stars do I have?", "20 stars."],
    ["How many stars do I have?", "Looks like 20 stars, so give Noah a call."],
    ["What's my streak?", "5 days."],
    ["How many pips does Noah have?", "3."],
    ["How many pips is Noah at?", "3 pips."],
    ["Noah's pips?", "3."],
    ["What's my star count?", "20."],
    ["How many days is my streak?", "5."],
    ["How long has my streak been?", "7 days."],
    ["How many days is my flame?", "5 days."],
  ])("back up no count you asked for: %s %s", (asked, words) => {
    expect(left(words, asked)).not.toEqual([]);
  });
  it.each([
    ["How many stars do I have?", "I can't see your stars from here. A call is 20 and meeting up is 40."],
    ["How long are my deleted reminders kept?", "30 days."],
    ["How long do I have to bring back a deleted promise?", "30 days."],
    ["How does my streak work?", "One missed day keeps it, but 2 in a row start it over."],
    ["How many stars do I have?", "I can't see your stars from here. Meeting up is 40 and calling is 20."],
    ["Did I lose the promise I deleted?", "It's in Recently deleted, which keeps it for 30 days."],
    ["What's the most I can earn in a week?", "It's 400 a week. That's the limit on stars."],
    ["Is dinner worth more than a call?", "Yes, dinner is 40 and a call is 20."],
    ["Why did I get 30 stars for a call?", "You promised it ahead and kept it on the day you first picked, so the usual 20 became 30."],
    // Dec 28's real-AI run: the right answer dropped for the can't-help line, 4 of 4 times.
    ["Can a promise repeat every week?", "Yes, promises can repeat every week, every 2 weeks, or monthly."],
    ["Can a promise repeat every week?", "Yes. It can repeat daily, on chosen days of the week, every 2 weeks or monthly."],
    ["Can a promise repeat every week?", "Yes! Daily, on chosen days of the week, every 2 weeks or monthly."],
    ["How do repeats work?", "Say how often: daily, on chosen days of the week, every 2 weeks or monthly."],
    ["Can my gym promise repeat?", "Your gym promise can repeat every week, every 2 weeks or monthly."],
    ["How often can a reminder repeat?", "Daily, weekly, every 2 weeks or monthly."],
    ["How do repeats work?", "You pick how often it repeats: daily, every 2 weeks or monthly."],
    ["How do repeats work?", "You can set a promise to repeat daily, every 2 weeks or monthly."],
    ["What if I call and text Noah the same day?", "Only the bigger one counts, so you'd get 20 for the call. Stars are once a day for each friend."],
  ])("back up the rule you asked about: %s %s", (asked, words) => {
    expect(left(words, asked)).toEqual([]);
  });

  // Break: "every 2 weeks" let through as how often you see someone, or a repeat Nudge doesn't have.
  it.each([
    ["Can a promise repeat every week?", "Yes, promises can repeat every 3 weeks."],
    ["Can a promise repeat every week?", "Yes, promises can repeat every 2 months."],
    ["Does my gym promise repeat?", "Your gym promise repeats every 2 weeks."],
    ["Does my gym promise repeat?", "Yes, every 2 weeks."],
    ["Does my gym promise repeat?", "I can see it repeats every 2 weeks."],
    ["Can you check how often my gym promise repeats?", "Every 2 weeks."],
    ["Can you check how often my gym and piano promises repeat?", "Every 2 weeks."],
    ["Does my gym promise repeat?", "You can open your gym promise, which is set to repeat every 2 weeks."],
    ["Does my gym promise repeat?", "Promises can repeat, and yours is every 2 weeks."],
    ["Can my gym promise repeat?", "It repeats every 2 weeks."],
    ["Which of my promises repeat?", "Gym with Noah repeats every 2 weeks."],
    ["How often do I see Noah?", "You see Noah every 2 weeks."],
    ["What's my rhythm with Noah?", "Your rhythm with Noah is every 2 weeks."],
    ["Can a promise repeat every week?", "Yes, and your rhythm with Noah is every 2 weeks."],
  ])("back up no repeat of yours: %s %s", (asked, words) => {
    expect(left(words, asked)).not.toEqual([]);
  });

  // After a look-up the words count what's saved. Break: "How many stars is my dinner with Noah?" losing its 40, or a count
  // of promises that no look-up gave let through.
  it("back up only what a thing is worth in stars after a look-up", () => {
    const asked = "How many stars is my dinner with Noah?";
    for (const words of [
      "Dinner with Noah is worth 40 stars, or 50 if you keep it on Friday.",
      "Your dinner with Noah on Friday is meeting up, so it's 40 stars, or 50 if you keep it on that day.",
      "That's 40 stars. If you keep it on Friday, it's 50.",
      "40 stars, or 50 if you keep it on Friday.",
      "Dinner counts as meeting up: 40 stars.",
    ]) expect(left(words, asked, true)).toEqual([]);
    expect(left("Sushi with Priya earned 20 stars.", asked, true)).toEqual([20]);
    expect(left("Most promises: Noah, 10, then Priya, 3.", asked, true)).toEqual([10, 3]);
    expect(left("Most stars: Noah, 50, then Priya, 40.", "Who has the most stars?", true)).toEqual([50, 40]);
    expect(left("Priya 40 stars, Noah 20 stars.", "Who has the most stars?", true)).toEqual([40, 20]);
    expect(left("Noah. 50 stars.", "Who has the most stars?", true)).toEqual([50]);
    expect(left("20.", "How many stars this week?", true)).toEqual([20]);
    expect(left("It's 20 stars.", "And stars with Priya?", true)).toEqual([20]);
    expect(left("It's 5.", "How many promises with Noah?", true)).toEqual([5]);
    expect(left("It's 3 promises. Each one earns stars.", asked, true)).toEqual([3]);
  });
});
