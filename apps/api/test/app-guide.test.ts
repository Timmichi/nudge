import { describe, expect, it } from "vitest";
import { APP_GUIDE } from "../src/modules/ai/app-guide.js";
import { bonusStars, keptYourWord } from "../src/rules/promises.js";
import { defaultPromisePings, defaultReminderPings } from "../src/rules/reminders.js";
import { daysEarly } from "../src/rules/rhythm.js";
import { starsFor } from "../src/rules/stars.js";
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
    ["a weekly rhythm's nudge (006 \"The rules\")", "2 days before for every week, 7 at most"],
    ["stars (008 \"The rules\")", "Text 10, Think of them 20, Call, Play or Give 40, Help or Meet up 80"],
    ["the week's stars (008, 1)", "800 stars a week"],
    ["pips (008, 4)", "the 5 small bars"],
    ["a pip up (008, 4)", "every 3 separate days"],
    ["the day's end (006 \"The rules\")", "Days end at 3 AM"],
    ["Recently deleted (005)", "30 days"],
    ["a promise far ahead (012, 7)", "over 7 days ahead"],
  ])("says %s as the spec has it", (_, words) => {
    expect(guide).toContain(words);
  });

  // Break: a rule with no constant of its own (an hour before, a quarter early, half again) changing under the guide.
  it("says what the rules do where they have no number to share", () => {
    const now = new Date("2026-12-23T20:00:00Z");
    const la = "America/Los_Angeles";
    expect(guide).toContain("pings an hour before");
    expect(defaultPromisePings(la, now, { day: "2026-12-26", time: "19:00" })).toEqual([{ day: "2026-12-26", time: "18:00" }]);
    expect(guide).toContain("7 days before and that morning");
    expect(defaultPromisePings(la, now, { day: "2027-01-16", time: "19:00" }).map((p) => p.day)).toEqual(["2027-01-09", "2027-01-16"]);
    expect(guide).toContain("with none it waits");
    expect(defaultReminderPings(la, now, { happensOn: "2026-12-27" })).toEqual([]);
    expect(guide).toContain("a quarter of the rhythm early");
    expect([7, 14, 28, 90].map(daysEarly)).toEqual([2, 4, 7, 7]);
    expect(guide).toContain("first picked earns half again: 15, 30, 60 or 120 in all");
    const kept = (countsAs: "text" | "think_of_them" | "call" | "meet_up") => starsFor(countsAs) + bonusStars({ firstDay: "2026-12-26", moved: false, promisedCountsAs: countsAs, countsAs });
    expect([kept("text"), kept("think_of_them"), kept("call"), kept("meet_up")]).toEqual([15, 30, 60, 120]);
    // Moved, it loses that (specs/005-promises, "Kept your word"); Not today is for any day but the due day (specs/006-nudges).
    const row = { promisedOn: "2026-12-20", doneOn: "2026-12-26" } as Parameters<typeof keptYourWord>[1];
    const call = { firstDay: "2026-12-26", promisedCountsAs: "call", countsAs: "call" } as const;
    expect([false, true].map((moved) => keptYourWord({ ...call, moved }, row))).toEqual([true, false]);
    expect(guide).toContain("one you move earns no extra stars");
    expect(guide).toContain("Not today, which brings it back tomorrow (not on the day it's due)");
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
