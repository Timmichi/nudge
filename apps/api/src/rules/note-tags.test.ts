import { describe, expect, it } from "vitest";
import { codeTags, learnedName, type TaggableFriend } from "./note-tags.js";

// Code's tags (spec 015, "Reading a line": "Code first, with no AI"): a friend's name as a whole word, any other name
// you've tagged them by, and "Sam?" when two friends share the first name said.
const friend = (id: string, shortName: string, firstName = shortName, otherNames: string[] = []): TaggableFriend => ({ id, shortName, firstName, otherNames });
const priya = friend("priya", "Priya", "Priya", ["Pri"]);
const noah = friend("noah", "Noah ❤️", "Noah ❤️");
const samKim = friend("sam-kim", "Sam K.", "Sam");
const samOrtiz = friend("sam-ortiz", "Sam O.", "Sam");
const friends = [priya, noah, samKim, samOrtiz];

describe("code's tags on a note line", () => {
  // The spec's example. Break: "Priya" missed, or a name matched inside another word ("Noahs" is still Noah's; "Samba"
  // isn't Sam).
  it("tags each friend named, as a whole word, in your friends' order", () => {
    expect(codeTags("Noah and Priya got the Figma job", friends)).toEqual({ friendIds: ["priya", "noah"], unsure: [] });
    expect(codeTags("Learning the samba", friends)).toEqual({ friendIds: [], unsure: [] });
  });

  // Spec: "Pri" after one hand tag tags Priya. Break: other names ignored.
  it("tags a friend by another name you've used for them", () => {
    expect(codeTags("Pri is moving to Lisbon", friends).friendIds).toEqual(["priya"]);
  });

  // From /code-review: first names that are also words. Break: "I will call" tagged to Will, "in may" to May.
  it("takes a name only when it starts with a capital", () => {
    const will = friend("will", "Will");
    const may = friend("may", "May L.", "May");
    expect(codeTags("Trip is in may, I will book it", [will, may])).toEqual({ friendIds: [], unsure: [] });
    expect(codeTags("Will and May are coming", [will, may]).friendIds).toEqual(["will", "may"]);
  });

  // Spec: two Sams give "Sam?". Break: one Sam picked, both tagged as sure, or "Sam K." still unsure.
  it("asks which Sam when two friends share the first name said", () => {
    expect(codeTags("Sam said he'd bring the tent", friends)).toEqual({ friendIds: [], unsure: [{ said: "Sam", friendIds: ["sam-kim", "sam-ortiz"] }] });
    expect(codeTags("Sam K. said he'd bring the tent", friends)).toEqual({ friendIds: ["sam-kim"], unsure: [] });
  });

  // From /code-review: a Sam with no last name keeps the short name "Sam". Break: "Sam" tagged to that one for sure;
  // or a 45-letter shared first name too long for the menu's title.
  it("asks which Sam when one of them has no last name, with the name cut to 40 characters", () => {
    const sam = friend("sam", "Sam", "Sam");
    expect(codeTags("Sam is moving", [sam, samKim])).toEqual({ friendIds: [], unsure: [{ said: "Sam", friendIds: ["sam", "sam-kim"] }] });
    const long = "A".repeat(45);
    const [one, two] = [friend("one", long), friend("two", `${long} B.`, long)];
    expect(codeTags(`${long} called`, [one, two]).unsure[0]?.said).toBe("A".repeat(40));
  });
});

// Tim, 2026-12-21: a hand tag learns the name it was tagged by only when exactly one capitalised word in the line (2
// letters or more, no name code knows) starts the friend's first or last name. Break: "Paris" learned for Priya, a
// known name learned again, or "Pri" missed.
describe("the name a hand tag learns", () => {
  // Priya with no other names yet.
  const untaught = [friend("priya", "Priya"), noah, samKim, samOrtiz];
  it("learns the one word that starts the friend's name", () => {
    expect(learnedName("Pri got the Figma job", { firstName: "Priya", lastName: "Shah" }, untaught)).toBe("Pri");
    expect(learnedName("Lunch with Shah", { firstName: "Priya", lastName: "Shahani" }, untaught)).toBe("Shah");
    expect(learnedName("Lunch with Noah and Pri", { firstName: "Priya", lastName: null }, untaught)).toBe("Pri");
  });

  it("learns nothing from a word that isn't the start of the name, a known name, or two candidates", () => {
    expect(learnedName("Back from Paris", { firstName: "Priya", lastName: null }, untaught)).toBeNull();
    expect(learnedName("Priya got the job", { firstName: "Priya", lastName: null }, untaught)).toBeNull();
    expect(learnedName("pri got the job", { firstName: "Priya", lastName: null }, untaught)).toBeNull();
    expect(learnedName("Pri and Priy are both here", { firstName: "Priya", lastName: null }, untaught)).toBeNull();
    expect(learnedName("I saw Bob", { firstName: "Robert", lastName: null }, untaught)).toBeNull();
    // From /code-review: everyday words and other friends' last names are never learned.
    expect(learnedName("The party was great", { firstName: "Theo", lastName: null }, untaught)).toBeNull();
    expect(learnedName("So tired today", { firstName: "Sophie", lastName: null }, untaught)).toBeNull();
    const kims = [...untaught, { ...friend("sam-kim-2", "Sam K.", "Sam"), lastName: "Kim" }];
    expect(learnedName("Dinner with Sam Kim", { firstName: "Kimberly", lastName: null }, kims)).toBeNull();
  });
});
