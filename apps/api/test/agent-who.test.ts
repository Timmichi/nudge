import { describe, expect, it } from "vitest";
import { chatFriends, ideasFriend, mostDueFirst } from "../src/modules/agent/agent.js";
import type { StoredFriend } from "../src/modules/friends/friends.js";

// "Who's it for?" (spec 010, item 7; Tim, 2026-12-20): your friends, the one whose rhythm is due soonest first, then
// those with no rhythm or on a break; and ideas asked about again ("Only texts") stay for the friend they were for.
const TODAY = "2031-07-16";
const friend = (id: string, shortName: string, rhythm: Partial<StoredFriend> = {}): StoredFriend =>
  ({
    id,
    shortName,
    rhythmDays: 14,
    addedOn: "2031-06-01",
    lastCaughtUpOn: null,
    rhythmDueOn: null,
    nextRhythmDays: null,
    cancelledOn: [],
    breakStartedOn: null,
    breakUntil: null,
    ...rhythm,
  }) as unknown as StoredFriend;

describe("mostDueFirst", () => {
  // Break: the list in the Friends tab's order, a friend with no rhythm first, or one on a break counted as due.
  it("puts the friend most due first, and no rhythm or a break last", () => {
    const friends = [
      friend("none", "Ana", { rhythmDays: null }),
      friend("later", "Leo", { rhythmDueOn: "2031-07-30" }),
      friend("break", "Mom", { rhythmDueOn: "2031-07-01", breakStartedOn: "2031-07-10", breakUntil: "2031-08-01" }),
      friend("due", "Noah", { rhythmDueOn: "2031-06-25" }),
      friend("soon", "Priya", { rhythmDueOn: "2031-07-18" }),
    ];
    expect(mostDueFirst(friends, TODAY).map((f) => f.id)).toEqual(["due", "soon", "later", "none", "break"]);
  });
});

// "Sam Lee" in an earlier message of the chat is that Sam, as "Sam L." is (spec 010, "Picking a friend with @").
describe("chatFriends", () => {
  const saved = (firstName: string, lastName: string | null, shortName: string, id = `${firstName} ${lastName ?? ""}`) =>
    friend(id, shortName, { firstName, lastName });
  const who = (friends: StoredFriend[], ...turns: string[]) =>
    chatFriends(friends, "What should I ask him?", turns.map((text) => ({ text })), []).map((f) => f.id);

  // Break: "Sam Lee" matching nobody, or the other Sam; the newest turn no longer first.
  it("reads a first and last name in an earlier message", () => {
    const friends = [saved("Sam", "Lee", "Sam L."), saved("Sam", "Ortiz", "Sam O."), saved("Noah", "Park", "Noah")];
    expect(who(friends, "How is Sam Lee doing?")).toEqual(["Sam Lee"]);
    expect(who(friends, "How is sam lee's job?", "and Noah Park?", "Sam O. called")).toEqual(["Sam Ortiz", "Noah Park", "Sam Lee"]);
    expect(who(friends, "How is Sam doing?")).toEqual([]);
  });

  // Break: "Sam Lee" counted as the Sam saved with no last name too, or both Sams dropped as their short names are the same.
  it("tells friends with the same short name apart by their last names", () => {
    expect(who([saved("Sam", null, "Sam"), saved("Sam", "Lee", "Sam L.")], "How is Sam Lee doing?")).toEqual(["Sam Lee"]);
    expect(who([saved("Sam", "Lee", "Sam L."), saved("Sam", "Lowe", "Sam L.")], "Is Sam Lowe back?")).toEqual(["Sam Lowe"]);
    expect(who([saved("Sam", "Lee", "Sam L.", "1"), saved("Sam", "Lee", "Sam L.", "2")], "How is Sam Lee doing?")).toEqual([]);
  });

  // Break: "Sam Lee", which two friends share, read as the Sam saved with no last name.
  it("takes a full name two friends share for neither, and for no third", () => {
    expect(who([saved("Sam", "Lee", "Sam", "1"), saved("Sam", "Lee", "Sam L.", "2"), saved("Sam", null, "Sam B.")], "How is Sam Lee doing?")).toEqual([]);
    expect(who([saved("Sam", "Lee", "Sam L.", "1"), saved("Sam", "Lee", "Sam L.", "2"), saved("Sam", null, "Sam")], "How is Sam Lee doing?")).toEqual([]);
  });

  // Break: "Sam L." read as the Sam whose last name is saved as "L", when Sam Lee is "Sam L." too.
  it("reads a last name saved as one letter as the same name with its dot", () => {
    const friends = [saved("Sam", "Lee", "Sam L."), saved("Sam", "L", "Sam L.")];
    expect(who(friends, "Sam L. called")).toEqual([]);
    expect(who(friends, "Sam L called")).toEqual([]);
    expect(who(friends, "How is Sam Lee doing?")).toEqual(["Sam Lee"]);
  });
});

describe("ideasFriend", () => {
  const friends = [friend("n", "Noah"), friend("k", "Sam K."), friend("l", "Sam L.")];
  // Break: "Only texts" after ideas for Noah read as for nobody (and asked "Who's it for?" again).
  it("is the friend the ideas just before were for", () => {
    const turns = (line: string) => [{ from: "you" as const, text: "ideas for noah" }, { from: "nudge" as const, text: `${line}\nidea: "Get tacos"` }];
    expect(ideasFriend(friends, turns("3 ideas for Noah"))?.id).toBe("n");
    expect(ideasFriend(friends, turns("3 texts for Sam K."))?.id).toBe("k");
    expect(ideasFriend(friends, turns("3 ideas for you"))).toBeNull();
    expect(ideasFriend(friends, turns("Here's a plan for Noah."))).toBeNull();
    // Past the app's line after an idea was tapped: the quick replies under those ideas are still for Noah.
    const tapped = [...turns("3 ideas for Noah"), { from: "you" as const, text: "Get tacos" }, { from: "nudge" as const, text: "picked: \"Get tacos\"\npromise: \"Get tacos\"" }];
    expect(ideasFriend(friends, tapped)?.id).toBe("n");
    // The server's own "Here's a plan." is a new answer: the ideas are no longer the last thing (from /code-review).
    const planned = [...turns("3 ideas for Noah"), { from: "you" as const, text: "gym Friday" }, { from: "nudge" as const, text: "Here's a plan.\npromise: \"Gym\"" }];
    expect(ideasFriend(friends, planned)).toBeNull();
    expect(ideasFriend(friends, [])).toBeNull();
  });
});
