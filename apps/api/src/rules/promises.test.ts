import fc from "fast-check";
import { describe, expect, it } from "vitest";
import { dayAt } from "./day.js";
import {
  bonusOnOffer,
  bubbleState,
  callOffState,
  canUndo,
  deleteRefusal,
  lockedOnItsDay,
  promisedKindAfter,
  restoredState,
  starsOf,
  type PromiseFacts,
} from "./promises.js";
import { addDays } from "./today.js";
import { localThreeAM } from "../../test/support/local-time.js";

// Every expected answer below is the spec's (specs/005-promises "The rules", specs/008-stars-streak "Stars"), written
// out by hand. Its day as first set is Sat Dec 12, 2026.
const firstDay = "2026-12-12";
const basketball: PromiseFacts = { keepBy: firstDay, moved: false, countsAs: "meet_up", promisedCountsAs: "meet_up" };

describe("Kept your word", () => {
  // Break: any of the four conditions (done after the day it was made, by its first day, not moved past it, still the kind
  // promised) dropped, or the bonus following the kind (half of it, as it was before).
  it.each([
    ["made ahead, kept on its day", basketball, "2026-12-10", firstDay, { kind: 40, keptYourWord: 10 }],
    // Tim, 2026-12-27: doing it early keeps the bonus, but not on the day it was made.
    ["made ahead, kept early", basketball, "2026-12-10", "2026-12-11", { kind: 40, keptYourWord: 10 }],
    ["made ahead, kept the day it was made", basketball, "2026-12-10", "2026-12-10", { kind: 40, keptYourWord: 0 }],
    ["made on its day, or a friend added on its day (their part)", basketball, firstDay, firstDay, { kind: 40, keptYourWord: 0 }],
    ["moved past its first day (or a make-up, from Pick a new day)", { ...basketball, moved: true }, "2026-12-10", firstDay, { kind: 40, keptYourWord: 0 }],
    ["done after its first day", basketball, "2026-12-10", "2026-12-13", { kind: 40, keptYourWord: 0 }],
    ["a text", { ...basketball, countsAs: "text", promisedCountsAs: "text" }, "2026-12-10", firstDay, { kind: 10, keptYourWord: 10 }],
    ["a call", { ...basketball, countsAs: "call", promisedCountsAs: "call" }, "2026-12-10", firstDay, { kind: 20, keptYourWord: 10 }],
    // Tim, 2026-12-26: another kind than the one promised.
    ["promised a meet-up, made a call on its day", { ...basketball, countsAs: "call" }, "2026-12-10", firstDay, { kind: 20, keptYourWord: 0 }],
  ] as const)("%s", (_case, facts, promisedOn, doneOn, stars) => {
    expect(starsOf(facts, { promisedOn, doneOn })).toEqual(stars);
  });

  // Break: the card offering a bonus that keeping it can no longer earn, or hiding one it still can.
  it("is on offer only while keeping it on its day would earn it", () => {
    const made = { promisedOn: "2026-12-10", doneOn: null };
    expect(bonusOnOffer(basketball, made, firstDay, "2026-12-11")).toBe(true);
    expect(bonusOnOffer(basketball, made, firstDay, "2026-12-13")).toBe(false);
    expect(bonusOnOffer({ ...basketball, moved: true }, made, "2026-12-13", "2026-12-11")).toBe(false);
    expect(bonusOnOffer({ ...basketball, countsAs: "call" }, made, firstDay, firstDay)).toBe(false);
    expect(bonusOnOffer(basketball, { promisedOn: firstDay, doneOn: null }, firstDay, firstDay)).toBe(false);
    // Moved to Friday it's still on offer; moved to Thursday, the day it was made, it isn't.
    expect(bonusOnOffer(basketball, made, "2026-12-11", "2026-12-11")).toBe(true);
    expect(bonusOnOffer(basketball, made, "2026-12-10", "2026-12-10")).toBe(false);
  });
});

describe("on its day", () => {
  // Break: the day left movable on its day, or a lock that also stops adding a person or editing the words.
  it("locks the day and taking someone off, and nothing else", () => {
    expect(lockedOnItsDay(firstDay, "2026-12-11", { day: "2026-12-14", removesFriend: true })).toBe(false);
    expect(lockedOnItsDay(firstDay, firstDay, { day: "2026-12-14" })).toBe(true);
    expect(lockedOnItsDay(firstDay, firstDay, { removesFriend: true })).toBe(true);
    expect(lockedOnItsDay(firstDay, firstDay, { day: firstDay })).toBe(false);
    expect(lockedOnItsDay(firstDay, firstDay, {})).toBe(false);
  });

  it("keeps the promised kind put; before it, the promised kind follows", () => {
    const promise = { day: firstDay, promisedCountsAs: "meet_up" as const };
    expect(promisedKindAfter(promise, "text", "2026-12-11")).toBe("text");
    expect(promisedKindAfter(promise, "text", firstDay)).toBe("meet_up");
  });
});

describe("calling off, deleting, restoring", () => {
  it("is free before its day and breaks it from its day on", () => {
    expect(callOffState(firstDay, "2026-12-11")).toBe("cancelled");
    expect(callOffState(firstDay, firstDay)).toBe("missed");
  });

  it("deletes only an open promise before its day", () => {
    expect(deleteRefusal(firstDay, "2026-12-11", true)).toBeNull();
    expect(deleteRefusal(firstDay, firstDay, true)).toBe("on_its_day");
    expect(deleteRefusal(firstDay, "2026-12-11", false)).toBe("not_open");
  });

  // Break: restoring after its day bringing back an open promise that then breaks in the check-in, or touching an
  // answer already given.
  it("restores an open one whose day passed as called off, and leaves other answers", () => {
    expect(restoredState("open", firstDay, "2026-12-13")).toBe("cancelled");
    expect(restoredState("open", firstDay, firstDay)).toBe("open");
    expect(restoredState("done", firstDay, "2026-12-13")).toBe("done");
  });

  // Ahead of and behind UTC (Kiritimati +14, Kolkata +5:30, Los Angeles, Pago Pago -11): a call-off one minute before
  // its day starts at 3 AM local time is free, and one at 3 AM, on its day, breaks it. Break: a UTC date used for
  // "today", or the day starting at midnight.
  it("follows your day's 3 AM start in time zones ahead of and behind UTC", () => {
    const zones = ["Pacific/Kiritimati", "Asia/Kolkata", "Europe/London", "America/Los_Angeles", "Pacific/Pago_Pago"];
    fc.assert(
      fc.property(fc.constantFrom(...zones), fc.integer({ min: 0, max: 3000 }), (zone, offsetDays) => {
        const day = addDays("2026-01-01", offsetDays);
        const start = localThreeAM(zone, day);
        expect(callOffState(day, dayAt(zone, new Date(start - 60_000)).date)).toBe("cancelled");
        expect(callOffState(day, dayAt(zone, new Date(start)).date)).toBe("missed");
      }),
    );
  });
});

describe("Undo", () => {
  // Break: a window longer than about 10 s, or undoing a change that a later one replaced.
  it("works for 10 s, on the latest change only", () => {
    const at = new Date("2026-12-12T10:00:00Z");
    expect(canUndo(at, new Date("2026-12-12T10:00:10Z"), true)).toBe(true);
    expect(canUndo(at, new Date("2026-12-12T10:00:10.001Z"), true)).toBe(false);
    expect(canUndo(at, new Date("2026-12-12T10:00:01Z"), false)).toBe(false);
  });
});

describe("a bubble's state", () => {
  // Break: a promise kept with Priya after Sam cancelled reading as cancelled.
  // Break: an answer taken from whichever row comes first, so Sam cancelling hides Priya's broken promise.
  it("is open while anyone's is, then done, then broken, whatever the order", () => {
    expect(bubbleState(["friend_cancelled", "open"])).toBe("open");
    expect(bubbleState(["friend_cancelled", "done"])).toBe("done");
    expect(bubbleState(["friend_cancelled", "missed"])).toBe("missed");
    expect(bubbleState(["missed", "friend_cancelled"])).toBe("missed");
  });
});
