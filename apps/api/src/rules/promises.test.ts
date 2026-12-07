import fc from "fast-check";
import { describe, expect, it } from "vitest";
import { todayIn } from "../modules/friends/standing.js";
import {
  bonusOnOffer,
  bubbleState,
  callOffState,
  canUndo,
  deleteRefusal,
  lockedOnItsDay,
  promisedKindAfter,
  restoredState,
  sameWords,
  starsOf,
  starTotal,
  type PromiseFacts,
} from "./promises.js";
import { starsFor } from "./stars.js";
import { addDays } from "./today.js";

// Every expected answer below is the spec's (specs/005-promises "The rules", nudge-rebuild-spec F4 and F7), written
// out by hand. Its day as first set is Sat Dec 12, 2026.
const firstDay = "2026-12-12";
const basketball: PromiseFacts = { firstDay, moved: false, promisedCountsAs: "meet_up", countsAs: "meet_up", forYourself: false };

describe("stars", () => {
  // Break: a value left at the old (halved) amount.
  it("are doubled: Text 10, think of them 20, call, play and give 40, help and meet up 80, yourself 10", () => {
    expect(["text", "think_of_them", "call", "play", "give", "help", "meet_up"].map((k) => starsFor(k as never))).toEqual([
      10, 20, 40, 40, 40, 80, 80,
    ]);
    expect(starsFor("meet_up", true)).toBe(10);
  });
});

describe("Kept your word", () => {
  // Break: any of the four conditions (made ahead, never moved, done by its first day, the smaller kind) dropped.
  it.each([
    ["made ahead, kept on its day", basketball, "2026-12-10", firstDay, { kind: 80, keptYourWord: 40 }],
    ["made ahead, kept early", basketball, "2026-12-10", "2026-12-11", { kind: 80, keptYourWord: 40 }],
    ["made on its day, or a friend added on its day (their part)", basketball, firstDay, firstDay, { kind: 80, keptYourWord: 0 }],
    ["moved (or moved back, or Pick a new day)", { ...basketball, moved: true }, "2026-12-10", firstDay, { kind: 80, keptYourWord: 0 }],
    ["done after its first day", basketball, "2026-12-10", "2026-12-13", { kind: 80, keptYourWord: 0 }],
    // Promised Meet up, did a Text: 10 + 5.
    ["counts as changed on its day", { ...basketball, countsAs: "text" }, "2026-12-10", firstDay, { kind: 10, keptYourWord: 5 }],
    // Promised a Text, made it Meet up on its day: 80, plus half of the Text's 10.
    ["counts as raised on its day", { ...basketball, promisedCountsAs: "text" }, "2026-12-10", firstDay, { kind: 80, keptYourWord: 5 }],
    // "That one was for you. +15 stars" with Kept your word.
    ["a promise to yourself", { ...basketball, forYourself: true }, "2026-12-10", firstDay, { kind: 10, keptYourWord: 5 }],
  ] as const)("%s", (_case, facts, promisedOn, doneOn, stars) => {
    expect(starsOf(facts, { promisedOn, doneOn })).toEqual(stars);
  });

  // Break: the card offering a bonus that keeping it can no longer earn.
  it("is on offer only while it could still be earned", () => {
    const made = { promisedOn: "2026-12-10", doneOn: null };
    expect(bonusOnOffer(basketball, made, "2026-12-11")).toBe(true);
    expect(bonusOnOffer(basketball, made, "2026-12-13")).toBe(false);
    expect(bonusOnOffer({ ...basketball, moved: true }, made, "2026-12-11")).toBe(false);
    expect(bonusOnOffer(basketball, { promisedOn: firstDay, doneOn: null }, firstDay)).toBe(false);
  });
});

describe("the star total", () => {
  // Break: promises to yourself with the same words paying twice, or friends' rows being grouped.
  it("pays promises to yourself with the same words on the same day once, and every friend's row", () => {
    const run = (words: string, day: string, keptYourWord: number) => ({ once: `${sameWords(words)}|${day}`, kind: 10, keptYourWord });
    expect(
      starTotal([
        run("Go for a run", "2026-12-12", 0),
        run(" go  for a RUN ", "2026-12-12", 5),
        run("Go for a run", "2026-12-13", 0),
        { once: null, kind: 80, keptYourWord: 40 },
        { once: null, kind: 80, keptYourWord: 0 },
      ]),
    ).toEqual({ kind: 10 + 10 + 80 + 80, keptYourWord: 5 + 40 });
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
  // your local midnight is free, and one a minute later, on its day, breaks it. Break: a UTC date used for "today".
  it("follows your local midnight in time zones ahead of and behind UTC", () => {
    const zones = ["Pacific/Kiritimati", "Asia/Kolkata", "Europe/London", "America/Los_Angeles", "Pacific/Pago_Pago"];
    fc.assert(
      fc.property(fc.constantFrom(...zones), fc.integer({ min: 0, max: 3000 }), (zone, offsetDays) => {
        const day = addDays("2026-01-01", offsetDays);
        const midnight = localMidnight(zone, day);
        expect(callOffState(day, todayIn(zone, new Date(midnight - 60_000)).date)).toBe("cancelled");
        expect(callOffState(day, todayIn(zone, new Date(midnight)).date)).toBe("missed");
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

// The moment a local date starts in a time zone (none of these zones changes its clocks at midnight).
function localMidnight(zone: string, date: string): number {
  const guess = Date.parse(`${date}T00:00:00Z`);
  const parts = new Intl.DateTimeFormat("en-CA", {
    timeZone: zone,
    hourCycle: "h23",
    year: "numeric",
    month: "2-digit",
    day: "2-digit",
    hour: "2-digit",
    minute: "2-digit",
  }).formatToParts(new Date(guess));
  const part = (type: string): string => parts.find((p) => p.type === type)?.value ?? "00";
  const wall = Date.parse(`${part("year")}-${part("month")}-${part("day")}T${part("hour")}:${part("minute")}:00Z`);
  return guess - (wall - guess);
}
