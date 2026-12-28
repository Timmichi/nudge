import fc from "fast-check";
import { describe, expect, it } from "vitest";
import { addDays, boardOrder, isOnBoard, daysLateOf, nextMonth, type BoardBubble, type NudgeType } from "./today.js";

// Spec F3: "Given the same data, the order is identical on every load (rule test with 20 fixtures)." Each fixture is
// a board written out by hand, with the order the spec's rule gives (Q22 d: promises, then birthdays, then rhythm
// nudges due or overdue, then Nudge's other nudges; within a rank a time before none, earliest time, longest
// waiting, then id). Break: any change to a rank, a tie-break, or which bubbles are on a day's board.

const today = "2026-12-08"; // a Tuesday

type Spec =
  | { promise: string; day?: string; time?: string; at?: number; nudgeType?: NudgeType }
  | { nudge: string; type: NudgeType; day?: string; dueOn?: string; time?: string; at?: number };

// `at` is minutes after a fixed moment: when the bubble arrived.
function bubble(spec: Spec): BoardBubble {
  const createdAt = new Date(Date.UTC(2026, 11, 1) + (spec.at ?? 0) * 60_000);
  if ("promise" in spec) {
    return {
      id: spec.promise,
      kind: "promise",
      nudgeType: spec.nudgeType ?? null,
      day: spec.day ?? today,
      time: spec.time ?? null,
      createdAt,
    };
  }
  const { nudge: id, type: nudgeType, day = null, dueOn = null, time = null } = spec;
  return { id, kind: "nudge", nudgeType, day, ...(dueOn === null ? {} : { dueOn }), time, createdAt };
}

const fixtures: { name: string; date?: string; bubbles: Spec[]; order: string[] }[] = [
  {
    name: "the spec's example: each rank in turn",
    bubbles: [
      { nudge: "offer", type: "just_in_time", at: 1 },
      { nudge: "leo", type: "rhythm", day: today, at: 2 },
      { nudge: "mom", type: "birthday", day: today, at: 3 },
      { promise: "soup", at: 4 },
      { promise: "basketball", time: "18:00", at: 5 },
    ],
    order: ["basketball", "soup", "mom", "leo", "offer"],
  },
  {
    name: "promises: the earlier time first, whatever arrived first",
    bubbles: [
      { promise: "dinner", time: "18:00", at: 1 },
      { promise: "coffee", time: "09:00", at: 2 },
    ],
    order: ["coffee", "dinner"],
  },
  {
    name: "a promise with a time before one without, even one waiting longer",
    bubbles: [
      { promise: "soup", at: 1 },
      { promise: "call", time: "21:30", at: 2 },
    ],
    order: ["call", "soup"],
  },
  {
    name: "two promises with no time: the one waiting longest",
    bubbles: [
      { promise: "newer", at: 9 },
      { promise: "older", at: 3 },
    ],
    order: ["older", "newer"],
  },
  {
    name: "the same time: the one waiting longest",
    bubbles: [
      { promise: "b", time: "12:00", at: 5 },
      { promise: "a", time: "12:00", at: 6 },
    ],
    order: ["b", "a"],
  },
  {
    name: "the same time and arrival: by id",
    bubbles: [
      { promise: "zed", time: "12:00", at: 5 },
      { promise: "amy", time: "12:00", at: 5 },
    ],
    order: ["amy", "zed"],
  },
  {
    name: "rhythm nudges due today and overdue share a rank: the one waiting longest",
    bubbles: [
      { nudge: "due-today", type: "rhythm", day: today, at: 2 },
      // Overdue: the check-in moved it to today, its due day unchanged (F7).
      { nudge: "overdue", type: "rhythm", day: today, dueOn: "2026-12-05", at: 1 },
    ],
    order: ["overdue", "due-today"],
  },
  {
    name: "a rhythm nudge not yet due is one of Nudge's other nudges",
    bubbles: [
      { nudge: "due-fri", type: "rhythm", day: today, dueOn: "2026-12-11", at: 2 },
      { nudge: "offer", type: "just_in_time", at: 1 },
    ],
    order: ["offer", "due-fri"],
  },
  {
    name: "a birthday before a rhythm nudge that's due, even a newer birthday",
    bubbles: [
      { nudge: "leo", type: "rhythm", day: today, at: 1 },
      { nudge: "mom", type: "birthday", day: today, at: 9 },
    ],
    order: ["mom", "leo"],
  },
  {
    name: "a rhythm nudge that's due before an older just-in-time nudge",
    bubbles: [
      { nudge: "offer", type: "just_in_time", at: 1 },
      { nudge: "leo", type: "rhythm", day: today, dueOn: "2026-12-07", at: 8 },
    ],
    order: ["leo", "offer"],
  },
  {
    name: "a promise for tomorrow isn't on today's board",
    bubbles: [
      { promise: "tomorrow", day: "2026-12-09", time: "08:00" },
      { promise: "today", at: 3 },
    ],
    order: ["today"],
  },
  {
    name: "a later day's board holds only that day's promises",
    date: "2026-12-10",
    bubbles: [
      { promise: "thu", day: "2026-12-10" },
      { promise: "tue", day: today },
      { nudge: "offer", type: "just_in_time" },
      { nudge: "leo", type: "rhythm", day: today, dueOn: "2026-12-10" },
    ],
    order: ["thu"],
  },
  {
    name: "a later day's promises in the same order as today's",
    date: "2026-12-10",
    bubbles: [
      { promise: "untimed", day: "2026-12-10", at: 1 },
      { promise: "evening", day: "2026-12-10", time: "19:00", at: 2 },
      { promise: "morning", day: "2026-12-10", time: "07:45", at: 3 },
    ],
    order: ["morning", "evening", "untimed"],
  },
  {
    name: "a nudge from Nudge shows only from its day (specs/006-nudges)",
    bubbles: [
      { nudge: "offer-thu", type: "just_in_time", day: "2026-12-10" },
      { nudge: "leo-from-thu", type: "rhythm", day: "2026-12-10", dueOn: "2026-12-12" },
      { nudge: "offer-tue", type: "just_in_time", day: today },
    ],
    order: ["offer-tue"],
  },
  {
    name: "a nudge answered with Promise ranks as a promise",
    bubbles: [
      { nudge: "mom", type: "birthday", day: today, at: 1 },
      { promise: "card-for-sue", nudgeType: "birthday", at: 2 },
    ],
    order: ["card-for-sue", "mom"],
  },
  {
    name: "a rhythm nudge with no day is one of Nudge's other nudges",
    bubbles: [
      { nudge: "no-day", type: "rhythm", at: 1 },
      { nudge: "due", type: "rhythm", day: today, at: 2 },
    ],
    order: ["due", "no-day"],
  },
  {
    name: "a birthday later this week still ranks as a birthday",
    bubbles: [
      { nudge: "offer", type: "just_in_time", at: 1 },
      { nudge: "sue-sat", type: "birthday", day: today, at: 2 },
    ],
    order: ["sue-sat", "offer"],
  },
  { name: "an empty board", bubbles: [], order: [] },
  {
    name: "yesterday's promise and rhythm nudge stay on today's board; yesterday's birthday nudge is gone",
    bubbles: [
      { promise: "yesterday", day: "2026-12-07" },
      { nudge: "yesterday's nudge", type: "rhythm", day: "2026-12-07" },
      { nudge: "yesterday's birthday", type: "birthday", day: "2026-12-07" },
      { nudge: "offer", type: "just_in_time" },
    ],
    order: ["yesterday", "yesterday's nudge", "offer"],
  },
  {
    name: "ten bubbles of every kind",
    bubbles: [
      { nudge: "j2", type: "just_in_time", at: 10 },
      { promise: "p-none", at: 1 },
      { nudge: "r-overdue", type: "rhythm", day: today, dueOn: "2026-12-01", at: 4 },
      { nudge: "b1", type: "birthday", day: today, at: 6 },
      { promise: "p-1800", time: "18:00", at: 2 },
      { nudge: "j1", type: "just_in_time", at: 3 },
      { nudge: "r-later", type: "rhythm", day: today, dueOn: "2026-12-14", at: 2 },
      { promise: "p-0700", time: "07:00", at: 9 },
      { nudge: "r-today", type: "rhythm", day: today, at: 5 },
      { promise: "p-other-day", day: "2026-12-09" },
    ],
    order: ["p-0700", "p-1800", "p-none", "b1", "r-overdue", "r-today", "r-later", "j1", "j2"],
  },
];

// Fisher-Yates with a fixed seed, so a failure can be run again exactly.
function shuffled<T>(items: T[], seed: number): T[] {
  const copy = [...items];
  let state = seed;
  for (let i = copy.length - 1; i > 0; i--) {
    state = (state * 1_103_515_245 + 12_345) % 2_147_483_648;
    const j = state % (i + 1);
    [copy[i], copy[j]] = [copy[j] as T, copy[i] as T];
  }
  return copy;
}

const board = (bubbles: BoardBubble[], date: string): string[] =>
  boardOrder(
    bubbles.filter((b) => isOnBoard(b, date, today, false)),
    date,
  ).map((b) => b.id);

describe("the order on a day's board", () => {
  it("has 20 fixtures", () => {
    expect(fixtures).toHaveLength(20);
  });

  it.each(fixtures)("$name", ({ bubbles, order, date }) => {
    const all = bubbles.map(bubble);
    const day = date ?? today;
    expect(board(all, day)).toEqual(order);
    // The same board loaded again, the rows in any order, comes out the same.
    for (const seed of [1, 2, 3]) expect(board(shuffled(all, seed), day)).toEqual(order);
  });

  // specs/006-nudges: the day ends at 3 AM, so a promise at 12:30 AM is the last of its day, after 11 PM, and one
  // at 3 AM is the first. Break: comparing times as they're written, which puts 12:30 AM before breakfast.
  it("puts 12 AM to 2:59 AM at the end of the day", () => {
    const all = [
      { promise: "late-drive", time: "00:30", at: 1 },
      { promise: "night-call", time: "23:00", at: 2 },
      { promise: "early-run", time: "03:00", at: 3 },
      { promise: "last-train", time: "02:59", at: 4 },
    ].map(bubble);
    expect(board(all, today)).toEqual(["early-run", "night-call", "late-drive", "last-train"]);
  });

  // specs/012-reminders, "Smaller rules": a part of the day goes where its reminder comes, 9 AM, 1 PM and 5 PM. Break:
  // an evening promise listed with the ones that have no time, under a call at 6 PM.
  it("puts a part of the day among the times", () => {
    const all = [
      bubble({ promise: "any-time", at: 1 }),
      { ...bubble({ promise: "evening", at: 2 }), partOfDay: "evening" as const },
      bubble({ promise: "at-6", time: "18:00", at: 3 }),
      { ...bubble({ promise: "morning", at: 4 }), partOfDay: "morning" as const },
      bubble({ promise: "at-noon", time: "12:00", at: 5 }),
    ];
    expect(board(all, today)).toEqual(["morning", "at-noon", "evening", "at-6", "any-time"]);
  });
});

// specs/003-friends, "Taking a break": no nudges for that friend; promises you made stay. Break: the break ignored.
describe("a friend you're taking a break from", () => {
  it("has no nudges on Today, but keeps their promises", () => {
    expect(isOnBoard(bubble({ nudge: "n", type: "rhythm", day: today }), today, today, true)).toBe(false);
    expect(isOnBoard(bubble({ promise: "p" }), today, today, true)).toBe(true);
  });
});

// specs/008-stars-streak, "Due days and being late": "Nothing about the due day shows on Today before it." Break: a
// nudge made early on its day's board, or on today's.
describe("a nudge for a later day", () => {
  it("is on no board until its day", () => {
    const early = { ...bubble({ nudge: "n", type: "rhythm", day: "2026-12-09" }), dueOn: "2026-12-09" };
    expect(isOnBoard(early, today, today, false)).toBe(false);
    expect(isOnBoard(early, "2026-12-09", today, false)).toBe(false);
    expect(isOnBoard(early, "2026-12-09", "2026-12-09", false)).toBe(true);
  });
});

// The route refuses past days; the rule doesn't rely on it. Break: a past day's board showing its open promises.
describe("a past day's board", () => {
  it("is empty: an earlier promise waits for its check-in", () => {
    expect(isOnBoard(bubble({ promise: "p", day: "2026-12-05" }), "2026-12-05", today, false)).toBe(false);
  });
});

describe("dates", () => {
  it("adds days across a month and a year", () => {
    expect(addDays("2026-12-30", 3)).toBe("2027-01-02");
    expect(addDays("2027-02-28", 1)).toBe("2027-03-01");
  });
});

// Spec section 9: the order is a rule stated once and checked on many generated boards. Break: a sort that leaves a
// tie to the order the rows came in (any tie-break dropped).
describe("the order, on generated boards", () => {
  const anyBubble = fc.record({
    kind: fc.constantFrom<"nudge" | "promise">("nudge", "promise"),
    nudgeType: fc.constantFrom<NudgeType>("rhythm", "just_in_time", "birthday"),
    day: fc.option(fc.constantFrom(addDays(today, -2), today, addDays(today, 3))),
    time: fc.option(fc.constantFrom("07:00", "18:00", "18:30")),
    at: fc.integer({ min: 0, max: 3 }),
  });
  const anyBoard = fc.uniqueArray(fc.tuple(fc.uuid(), anyBubble), { selector: ([id]) => id, maxLength: 12 });

  it("is the same however the bubbles arrive", () => {
    fc.assert(
      fc.property(anyBoard, fc.func(fc.integer()), (board, shuffleKey) => {
        const bubbles: BoardBubble[] = board.map(([id, b]) => ({
          id,
          kind: b.kind,
          nudgeType: b.kind === "nudge" ? b.nudgeType : null,
          day: b.kind === "promise" ? (b.day ?? today) : b.day,
          time: b.time,
          createdAt: new Date(Date.UTC(2026, 11, 1) + b.at * 60_000),
        }));
        const shuffled = bubbles
          .map((b, i) => ({ b, key: shuffleKey(b.id, i) }))
          .sort((x, y) => x.key - y.key)
          .map(({ b }) => b);
        expect(boardOrder(shuffled, today).map((b) => b.id)).toEqual(boardOrder(bubbles, today).map((b) => b.id));
      }),
    );
  });
});

// specs/008-stars-streak "The bubbles": a promise you didn't get to and "Catch up with Leo" stay on Today, late; another
// nudge left floats off. "On Today the bubble says 1 day late." Break: a late bubble leaving Today in the night, a
// birthday nudge left over, or days late counted from the wrong day.
describe("a bubble from an earlier day", () => {
  const promise = bubble({ promise: "p", day: "2026-12-07" });
  const rhythm = { ...bubble({ nudge: "n", type: "rhythm", day: "2026-12-06" }), dueOn: "2026-12-06" };
  const birthday = bubble({ nudge: "b", type: "birthday", day: "2026-12-07" });

  it("stays on Today when it's a promise or a rhythm nudge, and on no other board", () => {
    expect(isOnBoard(promise, today, today, false)).toBe(true);
    expect(isOnBoard(rhythm, today, today, false)).toBe(true);
    expect(isOnBoard(birthday, today, today, false)).toBe(false);
    expect(isOnBoard(promise, "2026-12-09", today, false)).toBe(false);
    expect(isOnBoard(rhythm, "2026-12-09", today, false)).toBe(false);
  });

  it("hides the rhythm nudge of a friend you're on a break from, and keeps their promise", () => {
    expect(isOnBoard(rhythm, today, today, true)).toBe(false);
    expect(isOnBoard(promise, today, today, true)).toBe(true);
  });

  it("is late from the day after its promise's day or its due day", () => {
    expect(daysLateOf(promise, today)).toBe(1);
    expect(daysLateOf(rhythm, today)).toBe(2);
    expect(daysLateOf(promise, "2026-12-07")).toBeNull();
    expect(daysLateOf({ ...birthday, dueOn: null }, today)).toBeNull();
  });
});

// Break: a short month skipped, or December staying in its year.
it("the 1st of next month", () => {
  expect(["2027-01-31", "2027-02-01", "2026-12-31"].map(nextMonth)).toEqual(["2027-02-01", "2027-03-01", "2027-01-01"]);
});
