import { describe, expect, it } from "vitest";
import { checkLookup, LOOKUPS } from "../src/modules/ai/lookups.js";

// What Claude fills in for a look-up, checked before any query (specs/010-nudge-agent/tools.md, "The Now tools in
// detail"). 2026-12-22 is a Tuesday.
const TODAY = "2026-12-22";
const listed = [
  { ref: "f1", id: "id-noah" },
  { ref: "f2", id: "id-priya" },
];
const check = (name: string, input: unknown) => checkLookup(name, input, listed, TODAY);
const notes = (over: object) => check("find_notes", { words: ["sushi"], friends: [], when: "", ...over });
const numbers = (over: object) =>
  check("friend_numbers", { friends: [], pronouns: [], days: 90, sort: "most_done", most: 10, count_by: "none", ...over });

describe("a look-up's input", () => {
  // Break: a label passed on as typed, or matched to the nearest friend.
  it("turns labels into your friends, and an unknown one into an error", () => {
    expect(notes({ friends: ["f2", "f2"] })).toEqual({ lookup: { name: "find_notes", words: ["sushi"], friendIds: ["id-priya"], when: null } });
    const unknown = { error: 'There\'s no friend "f9" on the list. Use a "ref" from the friends list.' };
    expect(notes({ friends: ["f1", "f9"] })).toEqual(unknown);
    expect(numbers({ friends: ["f9"] })).toEqual(unknown);
    expect(notes({ friends: ["id-priya"] })).toHaveProperty("error");
  });

  // Break: a limit dropped, or an error Claude can't act on.
  it("holds the words to 5 of 40 characters, and needs one or a friend", () => {
    expect(notes({ words: ["a".repeat(40)] })).toHaveProperty("lookup");
    expect(notes({ words: ["a".repeat(41)] })).toEqual({ error: '"words": each at most 40 characters. Use the main word only.' });
    expect(notes({ words: ["a", "b", "c", "d", "e", "f"] })).toEqual({ error: '"words": at most 5. Pick the ones that matter most.' });
    expect(notes({ words: [] })).toEqual({ error: 'Give "words" to search for, or name "friends" to read their newest lines.' });
    expect(notes({ words: [], friends: ["f1"] })).toHaveProperty("lookup");
  });

  // Break: days worked out from anything but the user's words and their own today, or unreadable words read as all time.
  it("reads the days in code, and says when it can't", () => {
    expect(notes({ when: "last week" })).toHaveProperty("lookup.when", { from: "2026-12-14", to: "2026-12-20" });
    expect(check("days", { when: "this weekend" })).toEqual({ lookup: { name: "days", when: { from: "2026-12-26", to: "2026-12-27" } } });
    expect(check("days", { when: "Tonight" })).toHaveProperty("lookup.when", { from: TODAY, to: TODAY });
    expect(notes({ when: "around the holidays" })).toEqual({ error: 'Couldn\'t read "around the holidays" as days. Ask which days, or look with when "".' });
  });

  // Break: a year of days in one answer. Jan 1 to Apr 2 is 92 days, both counted.
  it("looks at 92 days at most", () => {
    expect(check("days", { when: "Jan 1 to Apr 2" })).toHaveProperty("lookup.when", { from: "2027-01-01", to: "2027-04-02" });
    expect(check("days", { when: "Jan 1 to Apr 3" })).toEqual({ error: "That's more than 92 days. Ask about fewer." });
  });

  // Break: "me" looked up as a friend's label, or "me" alone read as everyone's promises.
  it("takes me for promises to yourself", () => {
    const input = { friends: ["me", "f1"], when: "", states: ["kept"], kinds: [], words: "", count_by: "none" };
    expect(check("find_promises", input)).toEqual({
      lookup: { name: "find_promises", who: { friendIds: ["id-noah"], me: true }, when: null, states: ["kept"], kinds: [], words: "", countBy: "none" },
    });
    expect(check("find_promises", { ...input, friends: ["me"] })).toHaveProperty("lookup.who", { friendIds: [], me: true });
    expect(check("find_promises", { ...input, friends: [] })).toHaveProperty("lookup.who", null);
  });

  // Break: numbers out of range, a filter that isn't one, or a missing input reaching a query.
  it("turns anything else wrong into an error", () => {
    expect(numbers({ days: 90.5 })).toEqual({ error: '"days": a whole number from 7 to 365.' });
    expect(numbers({ days: 366 })).toEqual({ error: '"days": a whole number from 7 to 365.' });
    expect(numbers({ most: 0 })).toEqual({ error: '"most": a whole number from 1 to 20.' });
    expect(numbers({ pronouns: ["girls"] })).toHaveProperty("error", expect.stringContaining("pronouns"));
    expect(check("find_notes", { words: ["sushi"] })).toHaveProperty("error", expect.stringContaining("friends"));
    expect(check("run_sql", {})).toEqual({ error: 'There\'s no look-up called "run_sql".' });
  });
});

// Break: a tool sent as strict (each adds to a grammar that's already full), the order changed (the cache is lost), or an
// input Claude may leave out, which checkLookup would turn away.
it("offers the four look-ups in a fixed order, not strict, with every input required", () => {
  expect(LOOKUPS.map((tool) => tool.name)).toEqual(["find_notes", "find_promises", "friend_numbers", "days"]);
  for (const tool of LOOKUPS) {
    expect(tool.strict).toBeUndefined();
    expect(tool.input_schema.required).toEqual(Object.keys(tool.input_schema.properties ?? {}));
  }
});
