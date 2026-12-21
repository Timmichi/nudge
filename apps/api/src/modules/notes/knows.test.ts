import { describe, expect, it } from "vitest";
import { type Fact, factsFor, reachOf } from "./knows.js";

// Spec decision 22, "Who a fact may reach": open goes anywhere; them only to that friend, for 6 weeks from the day the
// line was written, while not replaced; private only to you; a line not read yet counts as private.
describe("factsFor", () => {
  const SAM = "sam-id";
  const PRIYA = "priya-id";
  const fact = (lineId: string, share: Fact["share"], more: Partial<Fact> = {}): Fact => ({
    lineId,
    day: "2026-12-01",
    text: lineId,
    share,
    writtenOn: "2026-12-01",
    friendIds: [SAM],
    replacedBy: null,
    ...more,
  });
  const ids = (facts: Fact[]) => facts.map((f) => f.lineId);
  const allergy = fact("allergy", "open");
  const knee = fact("knee", "them");
  const diagnosis = fact("diagnosis", "private");
  const handAdded = fact("hand-added", null);
  const facts = [allergy, knee, diagnosis, handAdded];

  // Break: a private or unread fact sent into a group plan, or a "them" one.
  it("gives a group only open facts", () => {
    expect(ids(factsFor({ to: "group" }, facts, "2026-12-02"))).toEqual(["allergy"]);
  });

  // Break: "How's the knee?" drafted to Priya about Sam's knee, or a private fact in a text to Sam.
  it("gives a friend open facts and their own them facts", () => {
    expect(ids(factsFor({ to: "friend", friendId: SAM }, facts, "2026-12-02"))).toEqual(["allergy", "knee"]);
    expect(ids(factsFor({ to: "friend", friendId: PRIYA }, facts, "2026-12-02"))).toEqual(["allergy"]);
  });

  // Break: a them fact on a line about two friends drafted to one of them.
  it("keeps a them fact from a line about two friends", () => {
    const both = fact("both", "them", { friendIds: [SAM, PRIYA] });
    expect(ids(factsFor({ to: "friend", friendId: SAM }, [both], "2026-12-02"))).toEqual([]);
  });

  // Break: an off-by-one on 6 weeks, or a stale knee asked about months later. Written Dec 1: day 42 is Jan 12.
  it("gives a them fact to its friend through day 42 after its line was written, not day 43", () => {
    expect(ids(factsFor({ to: "friend", friendId: SAM }, [knee], "2027-01-12"))).toEqual(["knee"]);
    expect(ids(factsFor({ to: "friend", friendId: SAM }, [knee], "2027-01-13"))).toEqual([]);
  });

  // Break: "How's the knee?" after "knee's all better", or an old fact used as current for you.
  it("never gives a replaced fact, to anyone", () => {
    const replaced = fact("old knee", "them", { replacedBy: "better-line" });
    expect(ids(factsFor({ to: "friend", friendId: SAM }, [replaced], "2026-12-02"))).toEqual([]);
    expect(ids(factsFor({ to: "you" }, [replaced, fact("old diet", "open", { replacedBy: "burgers-line" })], "2026-12-02"))).toEqual([]);
  });

  // Spec: Nudge's own answer to you may use every fact, private ones included.
  it("gives you every current fact", () => {
    expect(ids(factsFor({ to: "you" }, facts, "2027-06-01"))).toEqual(["allergy", "knee", "diagnosis", "hand-added"]);
  });
});

// Spec decision 22, "In the chat": each line the chat gets says who a drafted text using it may go to, by factsFor's
// rules on today: open lines anyone, a fresh them line only its friend until day 42, the rest only you.
describe("reachOf", () => {
  const SAM = "sam-id";
  const line = (share: Fact["share"], more: Partial<Fact> = {}) => ({ share, writtenOn: "2026-12-01", friendIds: [SAM], replacedBy: null, ...more });

  // Break: an allergy kept out of a group plan, or a private line let into one.
  it("lets an open line go anywhere and keeps a private or unread one for you", () => {
    expect(reachOf(line("open"), SAM, "2026-12-02")).toEqual({ to: "anyone" });
    expect(reachOf(line("private"), SAM, "2026-12-02")).toEqual({ to: "you" });
    expect(reachOf(line(null), SAM, "2026-12-02")).toEqual({ to: "you" });
  });

  // Break: "How's the knee?" months later, after it was replaced, or the day the 6 weeks end given wrong.
  it("lets a fresh them line go to its friend until day 42, and keeps a stale or replaced one for you", () => {
    expect(reachOf(line("them"), SAM, "2026-12-02")).toEqual({ to: "friend", until: "2027-01-12" });
    expect(reachOf(line("them"), SAM, "2027-01-13")).toEqual({ to: "you" });
    expect(reachOf(line("them", { replacedBy: "better-line" }), SAM, "2026-12-02")).toEqual({ to: "you" });
    expect(reachOf(line("open", { replacedBy: "burgers-line" }), SAM, "2026-12-02")).toEqual({ to: "you" });
  });
});
