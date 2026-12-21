import { describe, expect, it } from "vitest";
import { codeTags, type TaggableFriend } from "./note-tags.js";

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
});
