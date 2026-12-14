import fc from "fast-check";
import { describe, expect, it } from "vitest";
import { dayAt } from "./day.js";
import { award, earlierFor, repay, weekOf, type Earlier, type Part, type Stars } from "./stars.js";
import { addDays } from "./today.js";
import { localThreeAM } from "../../test/support/local-time.js";

// Every expected answer below is the spec's (nudge-rebuild-spec F7, specs/008-stars-streak "The rules" and "The
// tables"), written out by hand. Mon Dec 14 2026 starts a week.
const monday = "2026-12-14";
const nothing: Earlier = { friendToday: 0, yourselfToday: 0, sameWordsToday: false, weekSoFar: 0 };
const stars = (kind: number, keptYourWord = 0): Stars => ({ kind, keptYourWord });
const part = (friendId: string | null, worth: Stars, paid: Stars = worth, day = monday, words: string | null = null): Part => ({
  friendId,
  day,
  worth,
  paid,
  words,
});

describe("once per friend a day", () => {
  // Break: the whole meet-up paid again, or the difference taken from the bonus first (the bubble said ★70).
  it("pays a second, bigger thing the difference: text Sam, then meet up, +70", () => {
    expect(award(stars(80), false, { ...nothing, friendToday: 10 })).toEqual({ paid: stars(70), noneBecause: null, weekFull: false });
    // With its bonus too: the difference comes off the meet-up's 80 first, so Kept your word still pays its 40.
    expect(award(stars(80, 40), false, { ...nothing, friendToday: 15 }).paid).toEqual(stars(65, 40));
    expect(award(stars(80, 40), false, { ...nothing, friendToday: 40 })).toEqual({ paid: stars(40, 40), noneBecause: null, weekFull: false });
  });

  // Break: a smaller thing after a bigger one paying anything, or the pill saying nothing about why.
  it("pays nothing for a smaller thing, and says Noah's stars were already earned today", () => {
    expect(award(stars(40), false, { ...nothing, friendToday: 80 })).toEqual({ paid: stars(0), noneBecause: "friend_today", weekFull: false });
  });

  // "A friend's day is the biggest worth of any one bubble done for them that day (its kind and Kept your word rows
  // together), so a meet-up cut to 30 by the week's limit still counts as 80 for Sam, and a text with its bonus counts
  // as 15 whether its rows were migrated or new." Break: the friend's day read from what was paid, or per row.
  it("counts a friend's day by worth, each bubble's kind and bonus together", () => {
    expect(earlierFor("sam", monday, null, [part("sam", stars(80), stars(30))]).friendToday).toBe(80);
    expect(earlierFor("sam", monday, null, [part("sam", stars(15))]).friendToday).toBe(15);
    expect(earlierFor("sam", monday, null, [part("sam", stars(10, 5))]).friendToday).toBe(15);
    // Priya's things, another day's, and your own don't count for Sam.
    const others = [part("priya", stars(80)), part("sam", stars(80), stars(80), addDays(monday, 1)), part(null, stars(10))];
    expect(earlierFor("sam", monday, null, others).friendToday).toBe(0);
  });
});

describe("30 a day from promises to yourself", () => {
  // "After 10 and 15, one with Kept your word pays 5 of its 15", and more can still be ticked off, for 0.
  // Break: the limit missing, or what's left given to the bonus first.
  it("pays only what's left of the 30, then nothing", () => {
    // Only promises to yourself count toward it: Sam's meet-up doesn't.
    expect(earlierFor(null, monday, "read", [part("sam", stars(80)), part(null, stars(10, 5))]).yourselfToday).toBe(15);
    expect(award(stars(10, 5), true, { ...nothing, yourselfToday: 25 })).toEqual({ paid: stars(5), noneBecause: null, weekFull: false });
    expect(award(stars(10), true, { ...nothing, yourselfToday: 30 })).toEqual({ paid: stars(0), noneBecause: "yourself_today", weekFull: false });
  });

  // "The same words twice in a day pay once." Break: the same words paid again.
  it("pays the same words once a day", () => {
    const run = [part(null, stars(10), stars(10), monday, "go for a run")];
    expect(earlierFor(null, monday, "go for a run", run).sameWordsToday).toBe(true);
    expect(earlierFor(null, addDays(monday, 1), "go for a run", run).sameWordsToday).toBe(false);
    expect(earlierFor(null, monday, "read", run).sameWordsToday).toBe(false);
    // Words unknown (its bubble was wiped) never match.
    expect(earlierFor(null, monday, null, [part(null, stars(10))]).sameWordsToday).toBe(false);
    expect(award(stars(10), true, { ...nothing, sameWordsToday: true })).toEqual({ paid: stars(0), noneBecause: "yourself_today", weekFull: false });
  });
});

describe("800 a week", () => {
  // "Met up with Sam ★ +30 · week's stars full", then "Full week of stars". Break: the limit missing, the pill that
  // reaches it not marked, or a later one marked again.
  it("pays what's left of the week on the one that reaches it, then nothing", () => {
    expect(award(stars(80), false, { ...nothing, weekSoFar: 770 })).toEqual({ paid: stars(30), noneBecause: null, weekFull: true });
    expect(award(stars(80, 40), false, { ...nothing, weekSoFar: 760 }).paid).toEqual(stars(40));
    expect(award(stars(10), false, { ...nothing, weekSoFar: 800 })).toEqual({ paid: stars(0), noneBecause: "week_full", weekFull: false });
    // Sam's day would still have paid 40 + 40: it's the week that stopped it.
    expect(award(stars(80, 40), false, { ...nothing, friendToday: 40, weekSoFar: 800 }).noneBecause).toBe("week_full");
    // A week already past 800 before the limits started pays nothing more.
    expect(award(stars(10), false, { ...nothing, weekSoFar: 900 }).paid).toEqual(stars(0));
  });

  // Weeks run Monday to Sunday in your days. Break: a Sunday start, or a UTC week.
  it("runs Monday to Sunday", () => {
    expect([monday, "2026-12-20", "2026-12-21", "2026-12-13"].map(weekOf)).toEqual([monday, monday, "2026-12-21", "2026-12-07"]);
    const lastWeek = part("priya", stars(80), stars(80), "2026-12-13");
    expect(earlierFor("sam", monday, null, [lastWeek, part("priya", stars(40))]).weekSoFar).toBe(40);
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
  // "Undo the text and the meet-up's row goes back to 80; at 790 for the week, undo Sam's text and Priya's call that
  // paid 0 pays its 10." Break: later rows left as they were paid.
  it("works out the rows done after it again", () => {
    const text = part("sam", stars(10));
    const meetUp = part("sam", stars(80), stars(70));
    expect(repay([text, meetUp], 0)).toEqual([{ ...meetUp, paid: stars(80) }]);

    const before = part("noah", stars(790));
    const call = part("priya", stars(40), stars(0));
    expect(repay([before, text, call], 1)).toEqual([before, { ...call, paid: stars(10) }]);
  });

  // Break: a later promise to yourself worked out as a friend's, past the 30.
  it("works a later promise to yourself out within the 30", () => {
    const you = (words: string, worth: Stars, paid: Stars = worth) => part(null, worth, paid, monday, words);
    const runs = [you("run", stars(10)), you("read", stars(10)), you("swim", stars(10)), you("walk", stars(10, 5), stars(0))];
    expect(repay(runs, 0)[2]).toEqual({ ...runs[3], paid: stars(10) });
  });

  // A wiped bubble's part can't be written again, so what it paid still counts, once. Break: the wiped call worked out
  // again and taking the week's 10 that Undo frees, or counted twice, so Leo's call, which could be paid, stays at 0.
  it("keeps a part that stays as it was paid, and works the rest out after it", () => {
    const text = part("sam", stars(10));
    const wiped = part("priya", stars(40), stars(10));
    const leo = part("leo", stars(40), stars(0));
    expect(repay([part("noah", stars(780)), text, wiped, leo], 1, (p) => p === wiped)).toEqual([
      part("noah", stars(780)),
      wiped,
      { ...leo, paid: stars(10) },
    ]);
  });

  // Break: a later part that stays counted as an earlier thing for its friend, so Sam's text (worked out again after
  // an Undo for someone else) pays 0 under his meet-up deleted for good after it, and his day falls from 120 to 110.
  it("doesn't count a later part that stays as an earlier thing for its friend", () => {
    const text = part("sam", stars(10));
    const meetUp = part("sam", stars(80, 40), stars(70, 40));
    expect(repay([part("noah", stars(10)), text, meetUp], 0, (p) => p === meetUp)).toEqual([text, meetUp]);
  });

  // Break: what later promises to yourself that stay hold not set aside from the day's 30, so the run that repeated
  // the undone one's words pays all 15 and the day passes 30.
  it("sets what a later promise to yourself that stays holds aside from the 30", () => {
    const you = (words: string, worth: Stars, paid: Stars) => part(null, worth, paid, monday, words);
    const again = you("run", stars(10, 5), stars(0));
    const [swim, walk] = [you("swim", stars(10), stars(10)), you("walk", stars(10), stars(10))];
    expect(repay([you("run", stars(10), stars(10)), again, swim, walk], 0, (p) => p === swim || p === walk)).toEqual([
      { ...again, paid: stars(10) },
      swim,
      walk,
    ]);
  });

  // Break: a later part still to be worked out again counted as it was paid before Undo, so Sam's second text holds
  // his day and the meet-up stays at 70.
  it("counts later parts only once they're worked out again", () => {
    const meetUp = part("sam", stars(80), stars(70));
    const again = part("sam", stars(10), stars(0));
    expect(repay([part("sam", stars(10)), meetUp, again], 0)).toEqual([{ ...meetUp, paid: stars(80) }, again]);
  });

  // Break: a part that stays counted only for the parts after it, so one before it takes the stars it holds and the
  // week passes 800 (770, a run paid 10 then undone, "run" again worth 15 that paid 0, a call that paid the last 20).
  it("counts what a later part that stays holds, for the parts before it", () => {
    const noah = part("noah", stars(770));
    const run = part(null, stars(10), stars(10), monday, "run");
    const again = part(null, stars(10, 5), stars(0), monday, "run");
    const call = part("leo", stars(40), stars(20));
    expect(repay([noah, run, again, call], 1, (p) => p === call)).toEqual([noah, { ...again, paid: stars(10) }, call]);
  });

  // Break: rows done before it worked out again, so stars earned before the limits started lose what they kept.
  it("leaves the rows done before it as they stand", () => {
    const sam = [part("sam", stars(10)), part("sam", stars(80)), part("priya", stars(10))];
    expect(repay(sam, 2)).toEqual(sam.slice(0, 2));
  });
});

// Properties (spec section 9): hundreds of generated days of dones and Undos.
const friends = ["sam", "priya", "noah", null] as const;
const aDone = fc.record({
  friendId: fc.constantFrom(...friends),
  // Two weeks: Mon Dec 14 to Sun Dec 27.
  day: fc.integer({ min: 0, max: 13 }).map((n) => addDays(monday, n)),
  kind: fc.constantFrom(10, 20, 40, 80),
  bonus: fc.boolean(),
  words: fc.constantFrom("go for a run", "read"),
});
type Done = typeof aDone extends fc.Arbitrary<infer T> ? T : never;

// Doing them in order: each paid from what was done before it.
function doAll(dones: Done[]): Part[] {
  const parts: Part[] = [];
  for (const d of dones) {
    const forYourself = d.friendId === null;
    const worth = stars(forYourself ? 10 : d.kind, d.bonus ? (forYourself ? 5 : d.kind / 2) : 0);
    const words = forYourself ? d.words : null;
    const { paid } = award(worth, forYourself, earlierFor(d.friendId, d.day, words, parts));
    parts.push({ friendId: d.friendId, day: d.day, worth, paid, words });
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
  // Break: a friend's day counted per row, or a smaller thing after a bigger one paid.
  it("never pays a friend more in a day than their biggest thing", () => {
    fc.assert(
      fc.property(fc.array(aDone, { maxLength: 60 }), (dones) => {
        const parts = doAll(dones).filter((p) => p.friendId !== null);
        const key = (p: Part) => `${p.friendId ?? "you"} ${p.day}`;
        const paid = sumBy(parts, key, (p) => total(p.paid));
        for (const [day, sum] of paid) expect(sum).toBeLessThanOrEqual(Math.max(...parts.filter((p) => key(p) === day).map((p) => total(p.worth))));
      }),
    );
  });

  // Break: the week's limit missing or counted over the wrong days.
  it("never pays more than 800 in a week, nor 30 a day for yourself", () => {
    fc.assert(
      fc.property(fc.array(aDone, { maxLength: 120 }), (dones) => {
        const parts = doAll(dones);
        for (const sum of sumBy(parts, (p) => weekOf(p.day), (p) => total(p.paid)).values()) expect(sum).toBeLessThanOrEqual(800);
        const yours = parts.filter((p) => p.friendId === null);
        for (const sum of sumBy(yours, (p) => p.day, (p) => total(p.paid)).values()) expect(sum).toBeLessThanOrEqual(30);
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
