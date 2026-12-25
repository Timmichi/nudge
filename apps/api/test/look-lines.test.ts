import { describe, expect, it } from "vitest";
import { keptLookLines, lookLines } from "../src/modules/agent/look-lines.js";
import type { Look } from "../src/modules/ai/look-loop.js";
import type { Lookup } from "../src/modules/ai/lookups.js";
import type { StoredFriend } from "../src/modules/friends/friends.js";

// The looked lines of look-ups (specs/010-nudge-agent, "What you see"; task L7). Tue Dec 22 2026.
const TODAY = "2026-12-22";
const friends = [{ id: "mom", shortName: "Mom ❤️" }, { id: "noah", shortName: "Noah" }] as StoredFriend[];
const ran = (lookup: Lookup, result: object): Look => ({ name: lookup.name, input: {}, lookup, sent: "", end: "ran", found: 0, result, ms: 1 });
const notes = (words: string[], friendIds: string[] = [], byFriend: object[] = []) =>
  ran({ name: "find_notes", words, friendIds, when: null }, { byFriend });
const promises = (friendIds: string[], when: { from: string; to: string } | null = null) =>
  ran({ name: "find_promises", friendIds, when, states: [], kinds: [], words: "", countBy: "none" }, { of: 0, by: [], promises: [] });
type Sort = Extract<Lookup, { name: "friend_numbers" }>["sort"];
const numbers = (sort: Sort, result: object = { since: "2026-09-24", of: 0, friends: [] }) =>
  ran({ name: "friend_numbers", friendIds: [], pronouns: [], days: 90, sort, most: 10, countBy: "none" }, result);
const days = (from: string, to: string) => ran({ name: "days", when: { from, to } }, { of: 0, days: [] });
const textOf = (...looks: Look[]) => lookLines(looks, friends, TODAY).map((l) => l.text);

describe("lookLines", () => {
  // Every example in the spec. Break: a line for another look-up than the one that ran.
  it.each([
    [notes(["sushi"]), "Looked at your notes for sushi"],
    [notes(["surgery"], ["mom"]), "Looked at your notes about Mom for surgery"],
    [promises(["noah"]), "Counted your promises with Noah"],
    [promises([], { from: "2026-11-01", to: "2026-11-30" }), "Counted your promises in November"],
    [numbers("most_done"), "Counted what you did with each friend"],
    [numbers("rhythm_kept"), "Checked your rhythm with each friend"],
    [numbers("longest_since"), "Checked when you last did something with each friend"],
    [days("2026-12-26", "2026-12-27"), "Checked Sat, Dec 26 to Sun, Dec 27"],
    [days("2026-12-26", "2026-12-26"), "Checked your Saturday"],
  ])("case %#", (look, text) => {
    expect(textOf(look)).toEqual([text]);
  });

  // With no days named, birthdays reach past the 14 days of the rest. Break: "Checked Dec 22 to Jan 4" over a birthday in
  // February.
  it("names no days when none were asked for", () => {
    const found = { of: 1, days: [{ day: "2027-02-05", items: [{ type: "birthday", line: "Leo's birthday", friends: ["f1"] }] }] };
    expect(lookLines([ran({ name: "days", when: null }, found)], friends, TODAY)).toEqual([
      { text: "Checked what's coming up", details: ["Fri, Feb 5: Leo's birthday"], friendId: null },
    ]);
  });

  // Break: two lines for two searches of the same notes, or one for searches of different friends' notes.
  it("shares a line between two searches of the same notes", () => {
    expect(textOf(notes(["sushi"]), notes(["ramen"]))).toEqual(["Looked at your notes for sushi and ramen"]);
    expect(textOf(notes(["sushi"], ["mom"]), notes(["sushi"], ["noah"]))).toHaveLength(2);
    expect(textOf(notes(["operation", "surgery", "hospital", "clinic"]))).toEqual(["Looked at your notes for operation, surgery and 2 more"]);
  });

  // Break: "last November" or a search of last year reading as this year's.
  it("says the days asked about, with the year when it isn't this one", () => {
    const on = (from: string, to: string) => textOf(promises([], { from, to }))[0];
    expect(on("2025-11-01", "2025-11-30")).toBe("Counted your promises in November 2025");
    expect(on("2026-09-24", TODAY)).toBe("Counted your promises since Sep 24");
    expect(on("2020-01-01", "2026-10-31")).toBe("Counted your promises before Nov 1");
    expect(on("2026-12-05", "2026-12-12")).toBe("Counted your promises from Dec 5 to Dec 12");
  });

  // Break: more than 5 details, a wrong count of the rest, or a number hidden from the AI shown as its marker.
  it("shows up to 5 of what it found, then how many more", () => {
    const priya = { name: "Priya", found: 26, lines: [{ written: "2026-11-02", text: "wants to try the omakase place on 24th" }, { written: "2026-11-01", fact: "Sushi, call [phone 1]" }] };
    const others = ["Sam", "Ana", "Jo", "Lee"].map((name) => ({ name, found: 1, lines: [{ written: "2025-12-05", text: "sushi" }] }));
    expect(lookLines([notes(["sushi"], [], [priya, ...others])], friends, TODAY)[0]?.details).toEqual([
      "Priya, Nov 2: wants to try the omakase place on 24th", "Priya, Nov 1: Sushi, call …",
      "Sam, Dec 5, 2025: sushi", "Ana, Dec 5, 2025: sushi", "Jo, Dec 5, 2025: sushi", "and 25 more",
    ]);
    const quoted = { name: "Mom", found: 23, lines: [1, 2, 3].map((n) => ({ written: "2026-11-02", text: `sushi ${String(n)}` })) };
    expect(lookLines([notes(["sushi"], [], [quoted])], friends, TODAY)[0]?.details.at(-1)).toBe("and 20 more");
    expect(lookLines([notes(["pottery"])], friends, TODAY)[0]?.details).toEqual(["Nothing found"]);
    expect(lookLines([days("2026-12-26", "2026-12-26")], friends, TODAY)[0]?.details).toEqual(["Nothing planned"]);
  });

  // Break: the raw field shown in place of what the look-up sorted by.
  it("shows each friend's number for what was asked", () => {
    const row = { name: "Priya", done: 9, metUp: 1, rhythmKept: { days: 80, of: 90 }, lastDid: "2026-12-05" };
    const never = { name: "Ana", done: 0, metUp: 0, rhythmKept: null, lastDid: null };
    const details = (sort: Sort) => lookLines([numbers(sort, { since: "2026-09-24", of: 2, friends: [row, never] })], friends, TODAY)[0]?.details;
    expect(details("most_done")).toEqual(["Priya: 9 times since Sep 24", "Ana: 0 times since Sep 24"]);
    expect(details("most_met_up")).toEqual(["Priya: met up once since Sep 24", "Ana: met up 0 times since Sep 24"]);
    expect(details("rhythm_kept")).toEqual(["Priya: kept 80 of 90 days", "Ana: no rhythm"]);
    expect(details("longest_since")).toEqual(["Priya: Dec 5", "Ana: nothing yet"]);
  });

  // Break: a look-up that failed shown as one that found nothing, or a line for one that never ran.
  it("says when it couldn't look, and nothing for a look-up that never ran", () => {
    const look = notes(["sushi"]);
    expect(lookLines([{ ...look, end: "failed", result: null }], friends, TODAY)).toEqual([{ text: "Couldn't look at your notes", details: [], friendId: null }]);
    expect(textOf({ ...look, end: "wrong", lookup: null, result: null }, { ...look, end: "over", lookup: null, result: null })).toEqual([]);
  });
});

describe("keptLookLines", () => {
  // Break: a resend claiming a search that failed, or "for" with no word after it.
  it("says which look-ups ran, and for whom, without what they searched for", () => {
    const log = { words: 2, found: 3, chars: 100, ms: 5, ok: true };
    const lines = keptLookLines(
      [
        { ...log, tool: "find_notes", friend: ["mom"] },
        { ...log, tool: "find_promises", friend: "all" },
        { ...log, tool: "friend_numbers", friend: "all" },
        { ...log, tool: "days", friend: "all" },
        { ...log, tool: "find_notes", friend: "all", ok: false },
        { ...log, tool: "unknown", friend: "all" },
      ],
      friends, TODAY,
    );
    expect(lines.map((l) => l.text)).toEqual(["Looked at your notes about Mom", "Counted your promises", "Counted what you did with each friend", "Checked your plans"]);
  });
});
