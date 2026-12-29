import { describe, expect, it } from "vitest";
import { profileSent, type FriendProfile } from "../src/modules/ai/friend-profile.js";
import type { BirthdayNudgeToCome } from "../src/rules/nudges.js";

// What the chat is sent from a friend's page (specs/010-nudge-agent, "What may go to Claude" and "Say what Nudge already
// does, then ask"), on Wed Dec 23 2026. Mia's birthday is May 16, a Sunday in 2027.
const TODAY = "2026-12-23";
const before = (day: string): BirthdayNudgeToCome => ({ day, onTheDay: false, onToday: false });
const onDay = (day: string): BirthdayNudgeToCome => ({ day, onTheDay: true, onToday: false });
const mia: FriendProfile = {
  birthday: { month: 5, day: 16, year: null },
  birthdayNudges: true,
  toCome: [before("2027-05-09"), onDay("2027-05-16")],
  nudgesADay: 1,
  pronouns: null,
  onBreak: null,
  rhythmNudge: { on: "2026-12-25", made: false },
};
const nudges = (more: Partial<FriendProfile>, today = TODAY) => profileSent("Mia", { ...mia, ...more }, today).birthdayNudges;

describe("a friend's page as the chat reads it", () => {
  // Break: the next birthday left for Claude to work out, or an age sent when no year is saved.
  it("sends the next birthday, and the age only with a year saved", () => {
    expect(profileSent("Mia", mia, TODAY)).toEqual({
      birthday: "Sun, May 16 (2027-05-16)",
      birthdayNudges: "a nudge on Sun, May 9, a week before Mia's birthday, and another on the day, Sun, May 16",
      rhythmNudge: "on Fri, Dec 25",
      pronouns: 'none saved: say "Mia" or "they", unless the user or a note says he or she',
      nudgesADay: 1,
    });
    // Born in 1997: 30 in May 2027.
    expect(profileSent("Mia", { ...mia, birthday: { month: 5, day: 16, year: 1997 } }, TODAY)).toMatchObject({ born: 1997, turns: 30 });
    expect(profileSent("Mia", { ...mia, birthday: null, toCome: [] }, TODAY).birthday).toBe("none saved");
  });

  // Break: a friend with none set sent with no word on it (the chat then guessed he or she), or pronouns sent as the word
  // the database keeps.
  it("sends the pronouns set, and says so when none are", () => {
    expect(profileSent("Mia", mia, TODAY).pronouns).toMatch(/^none saved: say "Mia" or "they"/);
    expect((["she", "he", "they"] as const).map((pronouns) => profileSent("Mia", { ...mia, pronouns }, TODAY).pronouns)).toEqual(["she/her", "he/him", "they/them"]);
  });

  // Break: a nudge that has gone by still named, or one already on Today given as still to come.
  it("names only the nudges still to come", () => {
    expect(nudges({ toCome: [onDay("2027-05-16")] })).toBe("a nudge on the day, Sun, May 16");
    // Asked on Wed, May 12: the week-before nudge comes with the next night, on Thursday.
    expect(nudges({ toCome: [before("2027-05-13"), onDay("2027-05-16")] }, "2027-05-12")).toBe(
      "a nudge on Thu, May 13, 3 days before Mia's birthday, and another on the day, Sun, May 16",
    );
    const onToday = { day: "2027-05-10", onTheDay: false, onToday: true };
    expect(nudges({ toCome: [onToday, onDay("2027-05-16")] }, "2027-05-10")).toBe("a nudge already on Today, and another on the day, Sun, May 16");
    expect(nudges({ toCome: [] })).toBe("none left for this birthday");
  });

  // Break: "none" with no reason, a break named as the reason when the switch is off, or the nudges promised to someone
  // who switched them off.
  it("says why when none are coming", () => {
    expect(nudges({ birthdayNudges: false, toCome: [], onBreak: { until: null } })).toBe("none: birthday nudges are off for Mia");
    expect(nudges({ toCome: [], onBreak: { until: "2027-06-01" } })).toBe("none: you're on a break from Mia until Tue, Jun 1");
    expect(nudges({ toCome: [], onBreak: { until: null } })).toBe("none: you're on a break from Mia until you're ready");
    expect(nudges({ birthday: null, toCome: [] })).toBe("a week before and on the day, once the birthday is saved");
    expect(nudges({ birthday: null, toCome: [], birthdayNudges: false })).toBe("none: birthday nudges are off for Mia");
    // From /code-review: a break holds them back, saved or not.
    expect(nudges({ birthday: null, toCome: [], onBreak: { until: null } })).toBe("none: you're on a break from Mia until you're ready");
  });

  // "When will you nudge me about Mia?" (spec 010, "Answers about Nudge itself"). Break: a day for a nudge that isn't
  // coming, or "none" with no reason.
  it("says when the next rhythm nudge comes, or why none does", () => {
    const next = (more: Partial<FriendProfile>) => profileSent("Mia", { ...mia, ...more }, TODAY).rhythmNudge;
    expect(next({ rhythmNudge: { on: TODAY, made: true } })).toBe("already on Today");
    expect(next({ rhythmNudge: { on: TODAY, made: false } })).toBe("today");
    expect(next({ rhythmNudge: { coveredBy: "2026-12-26" } })).toBe("none for now: the promise on Sat, Dec 26 covers it");
    expect(next({ rhythmNudge: { none: "behind another" } })).toBe("none for now: Mia is due, and another bubble for Mia on Today comes first");
    expect(next({ rhythmNudge: { none: "no rhythm" } })).toBe("none: no rhythm is set for Mia");
    expect(next({ rhythmNudge: { none: "break" }, onBreak: { until: "2027-03-01" } })).toBe("none: you're on a break from Mia until Mon, Mar 1");
  });

  // Break: a break left out, so Nudge talks about nudges that won't come.
  it("sends a break only while you're on one", () => {
    expect(profileSent("Mia", mia, TODAY)).not.toHaveProperty("break");
    expect(profileSent("Mia", { ...mia, onBreak: { until: "2027-03-01" } }, TODAY).break).toBe("until Mon, Mar 1");
    expect(profileSent("Mia", { ...mia, onBreak: { until: null } }, TODAY).break).toBe("until you're ready");
  });
});
