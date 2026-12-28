import { describe, expect, it } from "vitest";
import { APP_GUIDE } from "../src/modules/ai/app-guide.js";
import { keptYourWord, starsOf } from "../src/rules/promises.js";
import { defaultPromisePings, defaultReminderPings } from "../src/rules/reminders.js";
import { partsOfDay } from "../src/rules/part-of-day.js";
import { standsIn } from "../src/rules/rhythm.js";
import { tagWords } from "../src/rules/tag.js";
import { fittedTalk, claimsSave } from "../src/rules/talk-reply.js";

// Spec 010, "Answers about Nudge itself": what the chat may say about the app, with the numbers the specs give. A rule's
// number that changes changes the guide, and fails here until this says the same as the spec.
const guide = APP_GUIDE.replaceAll(/\s+/g, " ");

describe("the guide to Nudge", () => {
  // Break: a guide that grows a line with every feature, sent (and paid for) with every message.
  it("is at most 40 lines", () => {
    expect(APP_GUIDE.split("\n").length).toBeLessThanOrEqual(40);
  });

  // Break: the chat telling you a number the app no longer uses.
  it.each([
    ["birthday nudges (006 \"Birthday\")", "7 days before a friend's birthday and on the day"],
    ["nudges a day (006, 3a)", "1, 2 or 3 nudges a day"],
    ["stars (008 \"Stars\")", "Text or Think of them 10, Call or Play 20, Give, Help or Meet up 40"],
    ["a kept promise's stars (008 \"Stars\")", "adds 10, once a day for each friend: 20, 30 or 50 in all"],
    ["the week's stars (008 \"Stars\")", "400 stars a week"],
    ["the first friend's stars (008 \"Stars\")", "Your first friend gives you 100 once, outside that limit"],
    ["the flame (008 \"The streak\")", "The flame pauses while anyone is 1 or 2 days late and goes out on the third day"],
    ["saving it (008 \"The streak\")", "Once a month, catching up on that third day saves its number"],
    ["the flame again (008 \"The streak\")", "starts again at 1"],
    ["the check-in (008 \"The check-in\")", "after 6 days a question goes away"],
    ["the word under a name (008 \"The tag\")", "Caught up, Due, Drifting when they're 1 or 2 days late, Far away from the third day"],
    ["on time (008 \"The tag\")", "the promises and catch-ups of the last 90 days that weren't late"],
    ["I did it earlier (008 \"Logging an earlier day\")", "on a late bubble, picks a day up to 6 days back"],
    ["a nudge you left (008 \"Bubbles and what leaving one does\")", "Any other nudge floats off at 3 AM, at no cost"],
    ["a reminder's stars (agreed 2026-12-26)", "It earns no stars on its own: tick off one about a friend and Nudge asks if it counts as catching up"],
    ["the day's end (006 \"The rules\")", "Days end at 3 AM"],
    ["Recently deleted (005)", "30 days"],
    ["a promise far ahead (012, 7)", "over 7 days away"],
  ])("says %s as the spec has it", (_, words) => {
    expect(guide).toContain(words);
  });

  // Break: a rule with no constant of its own (an hour before, which promise stands in, which promises earn more)
  // changing under the guide.
  it("says what the rules do where they have no number to share", () => {
    const now = new Date("2026-12-23T20:00:00Z");
    const la = "America/Los_Angeles";
    expect(guide).toContain("the morning at 9 AM, the afternoon at 1 PM, the evening at 5 PM, a set time an hour before");
    const parts = partsOfDay.map((partOfDay) => defaultPromisePings(la, now, { day: "2026-12-26", time: null, partOfDay })[0]?.time);
    expect(parts).toEqual(["09:00", "13:00", "17:00"]);
    expect(defaultPromisePings(la, now, { day: "2026-12-26", time: "19:00", partOfDay: null })).toEqual([{ day: "2026-12-26", time: "18:00" }]);
    expect(guide).toContain("7 days before too");
    expect(defaultPromisePings(la, now, { day: "2027-01-16", time: "19:00", partOfDay: null }).map((p) => p.day)).toEqual(["2027-01-09", "2027-01-16"]);
    expect(guide).toContain("with none it waits");
    expect(defaultReminderPings(la, now, { happensOn: "2026-12-27" })).toEqual([]);
    // specs/008-stars-streak, "Due days and being late".
    expect(guide).toContain("on the day it's due, unless that friend has something else on Today");
    expect(guide).toContain("That catch-up nudge can't be promised.");
    expect(guide).toContain("A promise on or before the due day covers it, so no nudge comes; one after that doesn't move the due day");
    expect(["2026-12-26", "2026-12-27", "2026-12-28"].map((day) => standsIn("2026-12-27", day, "2026-12-24"))).toEqual([true, true, false]);
    // Moved, it loses that (specs/005-promises, "Kept your word").
    const row = { promisedOn: "2026-12-20", doneOn: "2026-12-26" } as Parameters<typeof keptYourWord>[1];
    const call = { keepBy: "2026-12-26", countsAs: "call", promisedCountsAs: "call" } as const;
    expect(guide).toContain("A promise made ahead and kept by the day you first picked, not the day you made it, adds");
    expect(starsOf({ ...call, moved: false }, row)).toEqual({ kind: 20, keptYourWord: 10 });
    expect([false, true].map((moved) => keptYourWord({ ...call, moved }, row))).toEqual([true, false]);
    const early = ["2026-12-20", "2026-12-21"].map((doneOn) => keptYourWord({ ...call, moved: false }, { ...row, doneOn }));
    expect(early).toEqual([false, true]);
    expect(guide).toContain("one moved past the day you first picked earns no extra stars");
    // Another kind on its day loses it too (specs/008-stars-streak, "Stars").
    expect(guide).toContain("one made another kind then (a call to a text) earns no extra stars unless changed back");
    expect(keptYourWord({ ...call, moved: false, countsAs: "text" }, row)).toBe(false);
    expect(guide).not.toContain("Not today");
  });

  // Agreed 2026-12-26: the bars are gone from a friend's page. Break: the chat explaining bars or pips nobody can see, or
  // one of the app's words under a name missing.
  it("says the words under a friend's name, and never bars or pips", () => {
    expect(guide).not.toMatch(/\b(?:bars?|pips?)\b/i);
    for (const tag of ["caught_up", "due", "drifting", "far_away"] as const) expect(guide).toContain(tagWords[tag]);
  });

  // Spec: what the guide doesn't cover is offered as feedback. Break: people sent to Help and feedback in the menu, which
  // only says "Soon" (apps/ios Drawer.swift).
  it("offers to send what it doesn't cover as feedback, and never points at a row that says Soon", () => {
    expect(guide).toContain("say you don't know that one and ask if they want to send it as feedback.");
    expect(guide).not.toMatch(/help and feedback|invite a friend/i);
  });

  // Break: the guide's own example answers dropped by the checks every answer passes.
  it("gives examples an answer may use", () => {
    const examples = [...guide.matchAll(/: "([^"]+\.)"/g)].map(([, said = ""]) => said);
    expect(examples.length).toBeGreaterThan(1);
    expect(examples.filter((said) => claimsSave(said) || fittedTalk(said) !== said)).toEqual([]);
  });
});
