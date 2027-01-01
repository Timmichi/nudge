import fc from "fast-check";
import { describe, expect, it } from "vitest";
import { dayAt } from "./day.js";
import { award, earlierFor, repay, starsFor, weekOf, type Earlier, type Part, type Stars } from "./stars.js";
import { addDays } from "./today.js";
import { localThreeAM } from "../../test/support/local-time.js";

// Every expected answer below is the spec's (specs/008-stars-streak "Stars"), written out by hand. Mon Dec 14 2026 starts a week.
const monday = "2026-12-14";
const nothing: Earlier = { friendToday: 0, keptToday: false, weekSoFar: 0 };
const stars = (kind: number, keptYourWord = 0): Stars => ({ kind, keptYourWord });
const part = (friendId: string | null, worth: Stars, paid: Stars = worth, day = monday): Part => ({
  friendId,
  day,
  worth,
  paid,
});

describe("what each kind earns", () => {
  // Break: a value left at the old, doubled amount.
  it("is Text, Think of them and Pray for them 10, Call and Play 20, Give, Help and Meet up 40", () => {
    const kinds = ["text", "think_of_them", "pray_for_them", "call", "play", "give", "help", "meet_up"] as const;
    expect(kinds.map(starsFor)).toEqual([10, 10, 10, 20, 20, 40, 40, 40]);
  });
});

describe("once per friend a day", () => {
  // "Text Leo, then see Leo: 40 in all." Break: the whole meet-up paid again.
  it("pays a second, bigger thing the difference: text Sam, then meet up, +30", () => {
    expect(award(stars(40), { ...nothing, friendToday: 10 })).toEqual({ paid: stars(30), noneBecause: null, weekFull: false });
  });

  // "Kept your word is always 10, once a day per friend." Break: two kept promises for Sam paying it twice, or a kept
  // promise losing it because Sam had an earlier thing that wasn't one.
  it("pays Kept your word once a day, whichever thing earned it", () => {
    expect(award(stars(40, 10), { ...nothing, friendToday: 10 }).paid).toEqual(stars(30, 10));
    expect(award(stars(40, 10), { ...nothing, friendToday: 10, keptToday: true }).paid).toEqual(stars(30));
    expect(award(stars(10, 10), { ...nothing, friendToday: 40 })).toEqual({ paid: stars(0, 10), noneBecause: null, weekFull: false });
    expect(award(stars(10, 10), { ...nothing, friendToday: 40, keptToday: true }).noneBecause).toBe("friend_today");
  });

  // Break: a smaller thing after a bigger one paying anything, or the pill saying nothing about why.
  it("pays nothing for a smaller thing, and says Noah's stars were already earned today", () => {
    expect(award(stars(20), { ...nothing, friendToday: 40 })).toEqual({ paid: stars(0), noneBecause: "friend_today", weekFull: false });
  });

  // A meet-up cut to 30 by the week's limit still counts as 40 for Sam, and a kept promise cut to 0 still used his Kept
  // your word. Break: the friend's day read from what was paid, or Kept your word added to the biggest thing.
  it("counts a friend's day by worth, the biggest kind and whether a word was kept", () => {
    expect(earlierFor("sam", monday, [part("sam", stars(10)), part("sam", stars(40), stars(30))])).toMatchObject({ friendToday: 40, keptToday: false });
    expect(earlierFor("sam", monday, [part("sam", stars(10, 10), stars(0))])).toMatchObject({ friendToday: 10, keptToday: true });
    // Priya's things, another day's, and stars from before the ledger don't count for Sam.
    const others = [part("priya", stars(40, 10)), part("sam", stars(40, 10), stars(40, 10), addDays(monday, 1)), part(null, stars(10))];
    expect(earlierFor("sam", monday, others)).toMatchObject({ friendToday: 0, keptToday: false });
  });
});

describe("400 a week", () => {
  // "Met up with Sam ★ +30 · week's stars full", then "Full week of stars". Break: the limit missing, the pill that
  // reaches it not marked, or a later one marked again.
  it("pays what's left of the week on the one that reaches it, then nothing", () => {
    expect(award(stars(40), { ...nothing, weekSoFar: 370 })).toEqual({ paid: stars(30), noneBecause: null, weekFull: true });
    // The kind's stars first, then Kept your word.
    expect(award(stars(40, 10), { ...nothing, weekSoFar: 355 }).paid).toEqual(stars(40, 5));
    expect(award(stars(10), { ...nothing, weekSoFar: 400 })).toEqual({ paid: stars(0), noneBecause: "week_full", weekFull: false });
    // Sam's day would still have paid 20 + 10: it's the week that stopped it.
    expect(award(stars(40, 10), { ...nothing, friendToday: 20, weekSoFar: 400 }).noneBecause).toBe("week_full");
    // A week already past 400, from when it was 800, pays nothing more and loses nothing.
    expect(award(stars(10), { ...nothing, weekSoFar: 650 }).paid).toEqual(stars(0));
  });

  // Weeks run Monday to Sunday in your days. Break: a Sunday start, or a UTC week.
  it("runs Monday to Sunday", () => {
    expect([monday, "2026-12-20", "2026-12-21", "2026-12-13"].map(weekOf)).toEqual([monday, monday, "2026-12-21", "2026-12-07"]);
    const lastWeek = part("priya", stars(40), stars(40), "2026-12-13");
    expect(earlierFor("sam", monday, [lastWeek, part("priya", stars(20))]).weekSoFar).toBe(20);
  });

  // "Monday 3 AM to Monday 3 AM, your time", ahead of and behind UTC and on both daylight-saving nights of 2027
  // (Mar 14 and Nov 7 in New York, Mar 28 and Oct 31 in Paris). Break: the week turning at midnight or in UTC.
  it("starts at 3 AM on Monday, your time, in any time zone", () => {
    const zones = ["Pacific/Kiritimati", "Pacific/Honolulu", "America/New_York", "Europe/Paris", "Australia/Lord_Howe"];
    fc.assert(
      fc.property(fc.constantFrom(...zones), fc.integer({ min: 0, max: 200 }), (zone, weeks) => {
        const mon = addDays("2026-01-05", weeks * 7);
        const start = localThreeAM(zone, mon);
        expect(weekOf(dayAt(zone, new Date(start - 60_000)).date)).toBe(addDays(mon, -7));
        expect(weekOf(dayAt(zone, new Date(start)).date)).toBe(mon);
      }),
    );
  });
});

describe("Undo", () => {
  // Undo the text and the meet-up's row goes back to 40; at 390 for the week, undo Sam's text and Priya's call that
  // paid 0 pays 10. Break: later rows left as they were paid.
  it("works out the rows done after it again", () => {
    const text = part("sam", stars(10));
    const meetUp = part("sam", stars(40), stars(30));
    expect(repay([text, meetUp], 0)).toEqual([{ ...meetUp, paid: stars(40) }]);

    const before = part("noah", stars(390));
    const call = part("priya", stars(20), stars(0));
    expect(repay([before, text, call], 1)).toEqual([before, { ...call, paid: stars(10) }]);
  });

  // A wiped bubble's part can't be written again, so what it paid still counts, once. Break: the wiped call worked out
  // again and taking the week's 10 that Undo frees, or counted twice, so Leo's call, which could be paid, stays at 0.
  it("keeps a part that stays as it was paid, and works the rest out after it", () => {
    const text = part("sam", stars(10));
    const wiped = part("priya", stars(20), stars(10));
    const leo = part("leo", stars(20), stars(0));
    expect(repay([part("noah", stars(380)), text, wiped, leo], 1, (p) => p === wiped)).toEqual([
      part("noah", stars(380)),
      wiped,
      { ...leo, paid: stars(10) },
    ]);
  });

  // Break: a later part that stays counted as an earlier thing for its friend, so Sam's text (worked out again after
  // an Undo for someone else) pays 0 under his meet-up deleted for good after it, and his day falls from 50 to 40.
  it("doesn't count a later part that stays as an earlier thing for its friend", () => {
    const text = part("sam", stars(10));
    const meetUp = part("sam", stars(40, 10), stars(30, 10));
    expect(repay([part("noah", stars(10)), text, meetUp], 0, (p) => p === meetUp)).toEqual([text, meetUp]);
  });

  // Break: a later part still to be worked out again counted as it was paid before Undo, so Sam's second text holds
  // his day and the meet-up stays at 30.
  it("counts later parts only once they're worked out again", () => {
    const meetUp = part("sam", stars(40), stars(30));
    const again = part("sam", stars(10), stars(0));
    expect(repay([part("sam", stars(10)), meetUp, again], 0)).toEqual([{ ...meetUp, paid: stars(40) }, again]);
  });

  // Break: Undo of the promise that paid Kept your word leaving Sam's other kept promise without it.
  it("gives Kept your word to the next promise kept for Sam that day", () => {
    const text = part("sam", stars(10, 10));
    const meetUp = part("sam", stars(40, 10), stars(30));
    expect(repay([text, meetUp], 0)).toEqual([{ ...meetUp, paid: stars(40, 10) }]);
  });

  // Break: a part that stays counted only for the parts after it, so one before it takes the stars it holds and the
  // week passes 400 (370, a text paid 10 then undone, a call to Sam that paid 0, and Leo's call that paid the last 20).
  it("counts what a later part that stays holds, for the parts before it", () => {
    const noah = part("noah", stars(370));
    const text = part("priya", stars(10));
    const sam = part("sam", stars(20), stars(0));
    const leo = part("leo", stars(20), stars(20));
    expect(repay([noah, text, sam, leo], 1, (p) => p === leo)).toEqual([noah, { ...sam, paid: stars(10) }, leo]);
  });

  // Break: rows done before it worked out again, so stars earned before the limits started lose what they kept.
  it("leaves the rows done before it as they stand", () => {
    const sam = [part("sam", stars(10)), part("sam", stars(40)), part("priya", stars(10))];
    expect(repay(sam, 2)).toEqual(sam.slice(0, 2));
  });

  // Stars earned before the change stay as they were: 460 this week when the limit was still 800, then Sam's text undone.
  // Break: the meet-ups after it worked out against 400, so taking back 10 stars takes 60.
  it("never lowers a later row paid before the limit was 400", () => {
    const [before, text] = [part("noah", stars(290)), part("sam", stars(10))];
    const meetUps = [part("priya", stars(80)), part("leo", stars(80))];
    expect(repay([before, text, ...meetUps], 1)).toEqual([before, ...meetUps]);
  });
});

// Properties (spec section 9): hundreds of generated days of dones and Undos.
const friends = ["sam", "priya", "noah"] as const;
const aDone = fc.record({
  friendId: fc.constantFrom(...friends),
  // Two weeks: Mon Dec 14 to Sun Dec 27.
  day: fc.integer({ min: 0, max: 13 }).map((n) => addDays(monday, n)),
  kind: fc.constantFrom(10, 20, 40),
  bonus: fc.boolean(),
});
type Done = typeof aDone extends fc.Arbitrary<infer T> ? T : never;

// Doing them in order: each paid from what was done before it.
function doAll(dones: Done[]): Part[] {
  const parts: Part[] = [];
  for (const d of dones) {
    const worth = stars(d.kind, d.bonus ? 10 : 0);
    const { paid } = award(worth, earlierFor(d.friendId, d.day, parts));
    parts.push({ friendId: d.friendId, day: d.day, worth, paid });
  }
  return parts;
}
const total = (s: Stars): number => s.kind + s.keptYourWord;
const sumBy = (parts: Part[], key: (p: Part) => string, value: (p: Part) => number): Map<string, number> => {
  const sums = new Map<string, number>();
  for (const p of parts) sums.set(key(p), (sums.get(key(p)) ?? 0) + value(p));
  return sums;
};

describe("the star limits, as properties", () => {
  // Break: a smaller thing after a bigger one paid, or Kept your word paid twice in a day.
  it("never pays a friend more in a day than their biggest thing plus 10", () => {
    fc.assert(
      fc.property(fc.array(aDone, { maxLength: 60 }), (dones) => {
        const parts = doAll(dones);
        const key = (p: Part) => `${String(p.friendId)} ${p.day}`;
        const paid = sumBy(parts, key, (p) => total(p.paid));
        for (const [day, sum] of paid) expect(sum).toBeLessThanOrEqual(Math.max(...parts.filter((p) => key(p) === day).map((p) => p.worth.kind)) + 10);
      }),
    );
  });

  // Break: the week's limit missing or counted over the wrong days.
  it("never pays more than 400 in a week", () => {
    fc.assert(
      fc.property(fc.array(aDone, { maxLength: 120 }), (dones) => {
        const parts = doAll(dones);
        for (const sum of sumBy(parts, (p) => weekOf(p.day), (p) => total(p.paid)).values()) expect(sum).toBeLessThanOrEqual(400);
      }),
    );
  });

  // "Any order of done and Undo ends with the same total as doing only what's left." Break: Undo working out again
  // only that friend's day (not the week's later rows), or rows before it.
  it("ends any order of dones and Undos as if only what's left was done", () => {
    fc.assert(
      fc.property(fc.array(fc.tuple(aDone, fc.option(fc.nat(), { nil: undefined })), { maxLength: 60 }), (steps) => {
        let parts: Part[] = [];
        let left: Done[] = [];
        for (const [done, undo] of steps) {
          parts = [...parts, ...doAll([...left, done]).slice(-1)];
          left = [...left, done];
          if (undo !== undefined && parts.length > 0) {
            const at = undo % parts.length;
            parts = repay(parts, at);
            left = left.filter((_, i) => i !== at);
          }
        }
        expect(parts).toEqual(doAll(left));
      }),
    );
  });
});
