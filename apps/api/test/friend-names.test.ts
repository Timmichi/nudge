import { describe, expect, it } from "vitest";
import { friendFor, spelledAs } from "../src/rules/friend-names.js";

// Which friend a name means (specs/010-nudge-agent, "The AI calls"). Friends as in the evals (Noah, Jeun, Priya, Mom,
// Ana), plus Ken to show short names.
const friends = ["Noah", "Jeun", "Priya", "Mom", "Ana", "Ken"].map((shortName, i) => ({ id: String(i), shortName }));
const named = (name: string, list = friends) => friendFor(name, list)?.shortName ?? null;

describe("friendFor", () => {
  // Tim, 2026-12-16: "June" for his friend Jeun gave a card for a stranger; the evals add "Noa" and "Priyah". Break:
  // any of them left unmatched, or a match that changes with letter case.
  it("finds a friend from a small slip in their name", () => {
    expect(["June", "noa", "Priyah", "NOAH", "Pri", "jeun"].map((n) => named(n))).toEqual(["Jeun", "Noah", "Priya", "Noah", "Priya", "Jeun"]);
  });

  // Spec: a name that isn't one of your friends asks "Who is Lily?". Break: a stranger, a 2-letter name or a 3-letter
  // name with one letter changed ("Ben" for Ken) taken as a friend.
  it("finds no one for a name too far from every friend", () => {
    expect(["Lily", "Max", "Al", "Ben", ""].map((n) => named(n))).toEqual([null, null, null, null, null]);
    expect(named("Jon", [{ id: "j", shortName: "John" }])).toBe("John");
  });

  // Two Sams can't be told apart, and a name equally close to two friends asks too. Break: the first one picked.
  it("finds no one when two friends fit equally", () => {
    const sams = [{ id: "a", shortName: "Sam" }, { id: "b", shortName: "Sam" }];
    expect(named("Sam", sams)).toBeNull();
    expect(named("Jean", [{ id: "a", shortName: "Jeun" }, { id: "b", shortName: "Joan" }])).toBeNull();
    // The closest wins: "Sam" is exactly Sam, and the first word of "Ana K." is Ana.
    expect(named("Sam", [{ id: "a", shortName: "Sam" }, { id: "b", shortName: "Pam" }])).toBe("Sam");
    expect(named("ana", [{ id: "a", shortName: "Ana K." }, { id: "b", shortName: "Anna" }])).toBe("Ana K.");
  });
});

describe("spelledAs", () => {
  // The card's words spell the friend's name as saved. Break: "June" left in the title, or "Junebug" changed.
  it("swaps the name you wrote for your friend's, whole words only", () => {
    const jeun = { id: "1", shortName: "Jeun" };
    expect(spelledAs("Go to the gym with June", "June", jeun)).toBe("Go to the gym with Jeun");
    expect(spelledAs("June's Junebug party", "june", jeun)).toBe("Jeun's Junebug party");
  });
});
