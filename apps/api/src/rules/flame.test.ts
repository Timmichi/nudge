import fc from "fast-check";
import { describe, expect, it } from "vitest";
import { flameDays, type FlameDay, type FlameFriend } from "./flame.js";
import { lateDays, lateFrom, lateFromAtStart, daysLateFrom, type FriendHistory, type PromiseDay } from "./late.js";
import { addDays } from "./today.js";

// specs/008-stars-streak "The streak". Leo is weekly and due Wed, Dec 30; the flame stood at 21 on Tue, Dec 29.
const TUE = "2026-12-29";
const WED = "2026-12-30";
const THU = "2026-12-31";
const FRI = "2027-01-01";
const SAT = "2027-01-02";
const SUN = "2027-01-03";

const friend = (friendId: string, changes: Partial<FriendHistory> = {}): FriendHistory => ({
  friendId,
  addedOn: "2026-12-17",
  rhythmDays: 7,
  rhythmChanges: [],
  breaks: [],
  removedOn: null,
  catchUps: ["2026-12-23"],
  cancelledOn: [],
  promises: [],
  ...changes,
});
const grown = (day: string, count: number): FlameDay => ({ day, change: "grew", count, cause: null });
const flameOf = (friends: FriendHistory[], today: string, from: string, before: FlameDay | null): FlameDay[] => {
  const known: FlameFriend[] = friends.map((f) => ({ friendId: f.friendId, catchUps: f.catchUps, ...lateDays(f, today) }));
  return flameDays(known, from, today, before);
};
// The week from Wednesday, as "22 grew", "22 paused" or "0 out".
const week = (friends: FriendHistory[], today: string): string[] =>
  flameOf(friends, today, WED, grown(TUE, 21)).map((d) => `${String(d.count)} ${d.change}`);
const promise = (day: string, answer: object = { state: "open" }): PromiseDay => ({ bubbleId: `on-${day}`, day, ...answer }) as PromiseDay;

describe("the worked example: the flame is at 22 and Leo is due Wednesday", () => {
  // Break: a pause that loses the number, or a flame that goes out a day early or late.
  it("waits Thursday and Friday, and is out on Saturday", () => {
    expect(week([friend("leo")], SAT)).toEqual(["22 grew", "22 paused", "22 paused", "0 out"]);
    expect(flameOf([friend("leo")], SAT, WED, grown(TUE, 21)).at(-1)?.cause).toEqual({ friendId: "leo", why: "far_away" });
  });

  // Break: the day you catch up not counting.
  it("call Leo on Friday and it's 23 that day, 24 on Saturday", () => {
    expect(week([friend("leo", { catchUps: ["2026-12-23", FRI] })], SAT)).toEqual(["22 grew", "22 paused", "23 grew", "24 grew"]);
  });

  // Break: starting again only the day after, or from the old number.
  it("out stays out until nobody is late, then starts again at 1 that day", () => {
    expect(week([friend("leo", { catchUps: ["2026-12-23", SUN] })], SUN).slice(-2)).toEqual(["0 out", "1 grew"]);
  });
});

// Break: a call logged later counting from the day you logged it.
it("logging Wednesday's call on Saturday takes a flame of 20 on Monday to 25", () => {
  const onTime = friend("leo", { catchUps: ["2026-12-23", WED] });
  expect(flameOf([onTime], SAT, TUE, grown("2026-12-28", 20)).at(-1)).toEqual(grown(SAT, 25));
  expect(lateDays(onTime, SAT).misses).toEqual([]);
});

describe("several friends", () => {
  // Mia was due Tuesday.
  const mia = friend("mia", { catchUps: ["2026-12-22"] });

  // Break: each late friend pausing it again, or the newest one deciding when it goes out.
  it("pause it once, and the one waiting longest puts it out", () => {
    const days = flameOf([friend("leo"), mia], FRI, WED, grown(TUE, 21));
    expect(days.map((d) => `${String(d.count)} ${d.change}`)).toEqual(["21 paused", "21 paused", "0 out"]);
    expect(days.at(-1)?.cause?.friendId).toBe("mia");
  });

  // Break: growing as soon as one of them is caught up with.
  it("grow it again only when the last late friend is caught up with", () => {
    expect(week([friend("leo"), { ...mia, catchUps: ["2026-12-22", THU] }], THU)).toEqual(["21 paused", "21 paused"]);
  });
});

describe("what puts it out at once", () => {
  const letGo = friend("leo", { catchUps: ["2026-12-28"], promises: [promise(WED, { state: "let_go", on: THU, loggedSince: [] })] });

  // Break: letting go as a free way out, or a flame that never comes back while the friend is drifting.
  it("letting go puts it out that day, and it starts again the next", () => {
    expect(week([letGo], FRI)).toEqual(["22 grew", "0 out", "1 grew"]);
  });

  // Break: a break from a late friend as a way to keep the number.
  it("a break from a due friend does too, and one from a friend who isn't due costs nothing", () => {
    const away = (startedOn: string): FriendHistory => friend("leo", { breaks: [{ startedOn, until: null }] });
    expect(week([away(WED), friend("noah", { catchUps: ["2026-12-29"] })], THU)).toEqual(["0 out", "1 grew"]);
    expect(week([away(TUE), friend("noah", { catchUps: ["2026-12-29"] })], THU)).toEqual(["22 grew", "23 grew"]);
  });
});

describe("when it starts and grows", () => {
  // Break: a flame before the first catch-up, or a new friend's due day putting out a flame that never started.
  it("starts at 1 with your first catch-up", () => {
    const added = friend("leo", { addedOn: TUE, catchUps: [] });
    expect(flameOf([added], SAT, "2026-12-27", null)).toEqual([]);
    expect(flameOf([{ ...added, catchUps: [THU] }], FRI, "2026-12-27", null)).toEqual([grown(THU, 1), grown(FRI, 2)]);
  });

  // Break: counting days up with nobody to keep up with.
  it("keeps its number while no friend has a rhythm", () => {
    expect(week([friend("leo", { rhythmDays: null })], THU)).toEqual(["21 paused", "21 paused"]);
  });
});

// Any few weeks with up to three friends: catch-ups, promises, breaks, letting go, in any mix.
const START = "2026-12-01";
const day = fc.integer({ min: 0, max: 30 }).map((n) => addDays(START, n));
const anyPromise = fc
  .record({ made: day, wait: fc.integer({ min: 0, max: 5 }), answer: fc.constantFrom("open", "kept", "let_go") })
  .map(({ made, wait, answer }): PromiseDay => {
    const on = addDays(made, wait);
    if (answer === "open") return promise(made);
    return answer === "kept" ? promise(made, { state: "kept", on }) : promise(made, { state: "let_go", on: addDays(on, 1), loggedSince: [] });
  });
const anyFriend = fc.record({
  addedOn: fc.constant(START),
  rhythmDays: fc.option(fc.integer({ min: 1, max: 14 })),
  catchUps: fc.array(day, { maxLength: 8 }),
  cancelledOn: fc.array(day, { maxLength: 2 }),
  promises: fc.array(anyPromise, { maxLength: 3 }),
  breaks: fc.option(day).map((d) => (d === null ? [] : [{ startedOn: d, until: addDays(d, 5) }])),
});
const anyFriends = fc
  .array(anyFriend, { minLength: 1, maxLength: 3 })
  .map((all) => all.map((f, i) => friend(String(i), { ...f, catchUps: [...f.catchUps, ...f.promises.flatMap((p) => (p.state === "kept" ? [p.on] : []))] })));
const END = addDays(START, 40);

describe("whatever happened", () => {
  // Break: a day that grows while someone waits, or a flame still alive on a third day late.
  it("never grows on a day someone is late, and never survives a third day late", () => {
    fc.assert(
      fc.property(anyFriends, (friends) => {
        const known = friends.map((f) => lateDays(f, END).misses);
        let before = 0;
        for (const { day: on, change, count } of flameOf(friends, END, START, null)) {
          const late = known.some((misses) => lateFrom(misses, on) !== null);
          const third = known.some((misses) => daysLateFrom(lateFromAtStart(misses, on), on) >= 3);
          if (change === "grew" && late) return false;
          if (third && count > 1) return false;
          if (count > before + 1) return false;
          before = count;
        }
        return true;
      }),
    );
  });

  // Break: the order you told Nudge in changing the answer (specs/008-stars-streak "Logging an earlier day").
  it("told in any order, the days come out the same", () => {
    fc.assert(
      fc.property(anyFriends, (friends) => {
        const backwards = friends.map((f) => ({ ...f, catchUps: [...f.catchUps].reverse(), promises: [...f.promises].reverse() }));
        expect(flameOf(backwards, END, START, null)).toEqual(flameOf(friends, END, START, null));
      }),
    );
  });

  // Break: counting only the last days giving another number than counting from the start.
  it("counting on from any day gives the same as counting from the start", () => {
    fc.assert(
      fc.property(anyFriends, day, (friends, from) => {
        const whole = flameOf(friends, END, START, null);
        const before = whole.filter((d) => d.day < from).at(-1) ?? null;
        expect(flameOf(friends, END, from, before)).toEqual(whole.filter((d) => d.day >= from));
      }),
    );
  });

  // Break: a due day worked out from anything but the last catch-up and the rhythm. Checked against the rule told day
  // by day: past the due day and nothing done, you're late.
  it("agrees with walking one friend's days one at a time", () => {
    fc.assert(
      fc.property(fc.integer({ min: 1, max: 14 }), fc.uniqueArray(day, { maxLength: 8 }), (rhythmDays, catchUps) => {
        const { misses } = lateDays(friend("leo", { addedOn: START, rhythmDays, catchUps }), END);
        let due = addDays(START, rhythmDays);
        for (let on = START; on < END; on = addDays(on, 1)) {
          if (catchUps.includes(on)) due = addDays(on, rhythmDays);
          expect(lateFrom(misses, on)).toBe(due < on ? due : null);
        }
      }),
    );
  });
});
