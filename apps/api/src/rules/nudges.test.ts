import { describe, expect, it } from "vitest";
import { fallbackFor, fallbacks } from "./fallbacks.js";
import { birthdayNudgesToCome, checkWritten, firstPassing, nightNudges, noteKey, nudgesFor, quoteIn, type NightFriend, type NoteWanted, type OnBoard } from "./nudges.js";
import { countsAsKinds } from "./stars.js";
import { titleFits } from "./title.js";

// specs/006-nudges "Example rows": Noah weekly, last caught up Mon Dec 7, so due Mon Dec 14, shows from Sat Dec 12;
// Priya's birthday Sat Dec 19. Every expected value below is worked out from the spec's rules by hand.
const friend = (changes: Partial<NightFriend>): NightFriend => ({
  id: "noah",
  firstName: "Noah",
  rhythmDays: null,
  rhythmDueOn: null,
  nextRhythmDays: null,
  addedOn: "2026-10-01",
  lastCaughtUpOn: null,
  cancelledOn: [],
  breakStartedOn: null,
  breakUntil: null,
  birthday: null,
  birthdayNudges: true,
  nudgesADay: 1,
  ...changes,
});
const noah = friend({ rhythmDays: 7, lastCaughtUpOn: "2026-12-07" });
const priya = friend({ id: "priya", birthday: { month: 12, day: 19, year: null } });
// What's been made already, from nudge keys: an open rhythm nudge, and the birthday nudges ever made.
const made = (...keys: string[]) => ({
  rhythmOpen: keys.some((k) => k.startsWith("rhythm:")),
  birthdayKeys: new Set(keys.filter((k) => k.startsWith("birthday:"))),
});
const none = made();
const keysOf = (made: { key: string }[]) => made.map((m) => m.key);

describe("a rhythm nudge", () => {
  // Break: making it before its shows-from day, or a second while one is open (the key is unique among open rows).
  it("comes on its shows-from night, due on the due day, and never twice while one is open", () => {
    expect(nudgesFor(noah, "2026-12-11", none, [])).toEqual([]);
    expect(nudgesFor(noah, "2026-12-12", none, [])).toEqual([
      { nudgeType: "rhythm", key: "rhythm:noah", day: "2026-12-12", dueOn: "2026-12-14" },
    ]);
    expect(nudgesFor(noah, "2026-12-13", made("rhythm:noah"), [])).toEqual([]);
  });

  // Break: making nudges for a friend you're taking a break from.
  it("doesn't come during a break, nor do birthdays", () => {
    const resting = friend({ ...noah, birthday: { month: 12, day: 19, year: null }, breakStartedOn: "2026-12-01" });
    expect(nudgesFor(resting, "2026-12-12", none, [])).toEqual([]);
  });
});

describe("birthday nudges", () => {
  // Break: the week-before nudge a day off, a missing key year, or the wrong words or kind (F5b, the pick order).
  it("make 'Plan something special' 7 days before and 'Text happy birthday' on the day", () => {
    expect(nudgesFor(priya, "2026-12-11", none, [])).toEqual([]);
    expect(nudgesFor(priya, "2026-12-12", none, [])).toEqual([
      {
        nudgeType: "birthday",
        key: "birthday:priya:2026:before",
        day: "2026-12-12",
        text: "Plan something special",
        countsAs: "think_of_them",
        onTheDay: false,
      },
    ]);
    expect(nudgesFor(priya, "2026-12-19", made("birthday:priya:2026:before"), [])).toEqual([
      {
        nudgeType: "birthday",
        key: "birthday:priya:2026:day",
        day: "2026-12-19",
        text: "Text happy birthday",
        countsAs: "text",
        onTheDay: true,
      },
    ]);
  });

  // Break: making an answered one again (keys hold every birthday nudge ever made), or none with the switch off.
  it("never come twice in a year, and not at all with birthday nudges off", () => {
    expect(nudgesFor(priya, "2026-12-13", made("birthday:priya:2026:before"), [])).toEqual([]);
    expect(nudgesFor({ ...priya, birthdayNudges: false }, "2026-12-12", none, [])).toEqual([]);
  });

  // Break: Feb 29 skipped in other years, or kept as Feb 29 in a leap year.
  it("fall on Feb 28 for a Feb 29 birthday outside leap years", () => {
    const leap = { ...priya, birthday: { month: 2, day: 29, year: 2000 } };
    expect(keysOf(nudgesFor(leap, "2027-02-21", none, []))).toEqual(["birthday:priya:2027:before"]);
    expect(keysOf(nudgesFor(leap, "2027-02-28", none, []))).toEqual(["birthday:priya:2027:day"]);
    expect(keysOf(nudgesFor(leap, "2028-02-29", none, []))).toEqual(["birthday:priya:2028:day"]);
  });

  // Break: keying an early-January birthday's week-before nudge to the year it's made in, not the birthday's.
  it("key the week before by the birthday's year", () => {
    const january = { ...priya, birthday: { month: 1, day: 3, year: null } };
    expect(keysOf(nudgesFor(january, "2026-12-27", none, []))).toEqual(["birthday:priya:2027:before"]);
  });

  // Break: dropping 5c (no week-before nudge once the night 7 days before has passed), or making it a day away.
  it("still make the week-before one for a birthday added late, while it's 2 or more days away", () => {
    expect(keysOf(nudgesFor(priya, "2026-12-15", none, []))).toEqual(["birthday:priya:2026:before"]);
    expect(keysOf(nudgesFor(priya, "2026-12-17", none, []))).toEqual(["birthday:priya:2026:before"]);
    expect(nudgesFor(priya, "2026-12-18", none, [])).toEqual([]);
  });
});

// specs/010-nudge-agent "Say what Nudge already does, then ask". Today is Wed Dec 23, 2026, and tonight's boards are made
// up to it. Mia's birthday is Sun May 16, so a week before is Sun May 9; Leo's is Fri Feb 5.
describe("the birthday nudges still to come", () => {
  const mia = friend({ id: "mia", birthday: { month: 5, day: 16, year: null } });
  const leo = friend({ id: "leo", birthday: { month: 2, day: 5, year: null } });
  const toCome = (who: NightFriend, today = "2026-12-23", madeKeys: { key: string; openOn: string | null }[] = []) =>
    birthdayNudgesToCome(who, today, today, madeKeys).map((n) => `${n.onToday ? "on Today, " : ""}${n.onTheDay ? "the day" : "before"} ${n.day}`);
  const before = (openOn: string | null, year = 2027) => ({ key: `birthday:mia:${String(year)}:before`, openOn });

  // Break: counting the week from the wrong year, or leaving one of the two out.
  it("are the week-before one and the day's own", () => {
    expect(toCome(mia)).toEqual(["before 2027-05-09", "the day 2027-05-16"]);
    expect(toCome(friend({ id: "kai", birthday: { month: 2, day: 29, year: 1996 } }))).toEqual(["before 2027-02-21", "the day 2027-02-28"]);
  });

  // A birthday nudge is for its own day: unanswered, it leaves Today when the day ends and waits in the check-in
  // (nudge-rebuild-spec F5, F5b). Break: naming one already answered or gone by, or taking last year's for this year's.
  it("leave out one already answered or whose day has gone by, and say one open today is on Today", () => {
    expect(toCome(mia, "2027-05-10", [before(null)])).toEqual(["the day 2027-05-16"]);
    expect(toCome(mia, "2027-05-09", [before("2027-05-09")])).toEqual(["on Today, before 2027-05-09", "the day 2027-05-16"]);
    expect(toCome(mia, "2027-05-10", [before("2027-05-09")])).toEqual(["the day 2027-05-16"]);
    expect(toCome(mia, "2026-12-23", [before(null, 2026)])).toEqual(["before 2027-05-09", "the day 2027-05-16"]);
    expect(toCome(mia, "2027-05-16", [before(null), { key: "birthday:mia:2027:day", openOn: "2027-05-16" }])).toEqual(["on Today, the day 2027-05-16"]);
    expect(toCome(mia, "2027-05-16", [before(null), { key: "birthday:mia:2027:day", openOn: null }])).toEqual([]);
  });

  // Break: promising the week-before nudge a day the night never makes it (specs/006-nudges 5c: a later night, while
  // the birthday is still 2 or more days away). A birthday saved Thu May 13 gets it on Fri May 14; saved on the 14th, no.
  it("come the next night for a birthday saved late, and only while it's 2 or more days away", () => {
    expect(toCome(mia, "2027-05-13")).toEqual(["before 2027-05-14", "the day 2027-05-16"]);
    expect(toCome(mia, "2027-05-14")).toEqual(["the day 2027-05-16"]);
  });

  // Break: starting the night after today when no night has run yet, so today's own nudge is never named.
  it("count today's board while it isn't made yet", () => {
    expect(birthdayNudgesToCome(mia, "2027-05-14", null, [])).toEqual([
      { day: "2027-05-14", onTheDay: false, onToday: false },
      { day: "2027-05-16", onTheDay: true, onToday: false },
    ]);
  });

  // Break: promising a nudge with the switch off or during a break.
  it("are none with birthday nudges off, no birthday, or on a break past the birthday", () => {
    expect(toCome({ ...mia, birthdayNudges: false })).toEqual([]);
    expect(toCome({ ...mia, birthday: null })).toEqual([]);
    expect(toCome({ ...leo, breakStartedOn: "2026-12-20", breakUntil: "2027-03-01" })).toEqual([]);
    expect(toCome({ ...leo, breakStartedOn: "2026-12-20", breakUntil: null })).toEqual([]);
  });

  // Break: keeping the date the break covers. Back on Wed May 12, the week-before one is made for that day; back on
  // Sat May 15, a day before, it isn't. One already made for a day in the break never comes back to Today.
  it("wait for a break to end, when that's soon enough", () => {
    const away = (breakUntil: string) => ({ ...mia, breakStartedOn: "2026-12-20", breakUntil });
    expect(toCome(away("2027-05-12"))).toEqual(["before 2027-05-12", "the day 2027-05-16"]);
    expect(toCome(away("2027-05-15"))).toEqual(["the day 2027-05-16"]);
    expect(toCome(away("2027-05-12"), "2027-05-09", [before("2027-05-09")])).toEqual(["the day 2027-05-16"]);
    expect(toCome(away("2027-05-18"), "2027-05-09", [before("2027-05-09")])).toEqual([]);
  });

  // Break: saying one is on Today when a changed birthday moved it to a day ahead (specs/006-nudges "One set of rules").
  it("keep the day of one re-dated by a changed birthday", () => {
    expect(toCome(mia, "2027-05-01", [before("2027-05-09")])).toEqual(["before 2027-05-09", "the day 2027-05-16"]);
  });
});

describe("nudges a day", () => {
  const both = { ...noah, birthday: { month: 12, day: 19, year: null } };
  const plan: OnBoard = { nudgeType: "birthday", dueOn: null };

  // Break: ignoring the setting, or the wrong order over it (birthday before rhythm).
  it("at 1, the birthday comes before the rhythm nudge, which waits for a later night", () => {
    expect(keysOf(nudgesFor(both, "2026-12-12", none, []))).toEqual(["birthday:noah:2026:before"]);
    expect(keysOf(nudgesFor({ ...both, nudgesADay: 2 }, "2026-12-12", none, []))).toEqual([
      "birthday:noah:2026:before",
      "rhythm:noah",
    ]);
    // The next night the birthday nudge is on the board, so the rhythm nudge still waits.
    expect(nudgesFor(both, "2026-12-13", made("birthday:noah:2026:before"), [plan])).toEqual([]);
  });

  // Break: counting a due rhythm nudge against the setting, so "when Noah is due, that nudge always gets through"
  // fails.
  it("never holds back a rhythm nudge that's due, and doesn't count one on the board", () => {
    // It waited since Dec 12, so it starts on tonight's board, never one it wasn't on.
    expect(nudgesFor(both, "2026-12-14", made("birthday:noah:2026:before"), [plan])).toEqual([
      { nudgeType: "rhythm", key: "rhythm:noah", day: "2026-12-14", dueOn: "2026-12-14" },
    ]);
    const due: OnBoard = { nudgeType: "rhythm", dueOn: "2026-12-14" };
    expect(keysOf(nudgesFor(both, "2026-12-14", made("rhythm:noah"), [due]))).toEqual(["birthday:noah:2026:before"]);
  });

  // Break: a birthday's own nudge waiting behind last week's unanswered one, so it never comes (it means nothing later).
  it("always lets the birthday's own nudge through", () => {
    expect(keysOf(nudgesFor(both, "2026-12-19", made("birthday:noah:2026:before", "rhythm:noah"), [plan]))).toEqual([
      "birthday:noah:2026:day",
    ]);
  });
});

describe("nudges from notes", () => {
  // specs/015-notes "Caps": "Over it: dated today first, then birthday, then note nudges, then rhythm", and "At most 3
  // nudges from notes a morning across all friends".
  const note = (friendId: string, line: string, dated: boolean, day = "2026-12-12", written = "2026-12-12"): NoteWanted => ({
    nudgeType: "just_in_time",
    key: noteKey(friendId, line, dated ? day : null),
    day,
    lineId: line,
    dated,
    written,
  });

  // Break: a note's key that a second night wouldn't match, so a skipped one comes back.
  it("keys a line's nudge by friend, line and date, or undated", () => {
    expect(noteKey("noah", "l1", "2026-12-22")).toBe("note:noah:l1:2026-12-22");
    expect(noteKey("noah", "l1", null)).toBe("note:noah:l1:undated");
  });

  // Break: the wrong order over the setting.
  it("at 1 a day, a dated note beats the birthday's week-before nudge, which beats an undated note, which beats rhythm", () => {
    const both = { ...noah, birthday: { month: 12, day: 19, year: null } };
    const dated = note("noah", "interview", true);
    const undated = note("noah", "sick", false);
    expect(keysOf(nudgesFor(both, "2026-12-12", none, [], [undated, dated]))).toEqual([dated.key]);
    expect(keysOf(nudgesFor(both, "2026-12-12", none, [], [undated]))).toEqual(["birthday:noah:2026:before"]);
    expect(keysOf(nudgesFor(noah, "2026-12-12", none, [], [undated]))).toEqual([undated.key]);
    expect(keysOf(nudgesFor({ ...noah, nudgesADay: 2 }, "2026-12-12", none, [], [undated]))).toEqual([undated.key, "rhythm:noah"]);
  });

  // Break: a note nudge pushing out a birthday's own nudge or a due rhythm nudge, which always come.
  it("never holds back a birthday's own nudge or a due rhythm nudge", () => {
    const birthday = { ...priya, rhythmDays: 7, lastCaughtUpOn: "2026-12-12" };
    expect(keysOf(nudgesFor(birthday, "2026-12-19", made("birthday:priya:2026:before"), [], [note("priya", "party", true, "2026-12-19")]))).toEqual([
      "note:priya:party:2026-12-19",
      "birthday:priya:2026:day",
      "rhythm:priya",
    ]);
  });

  // Break: no cap across friends, or one that keeps undated notes over dated ones.
  it("makes at most 3 a morning in all, dated ones first, and gives the room back to the friend who lost one", () => {
    const friends = ["a", "b", "c", "d"].map((id) => ({ ...noah, id }));
    const input = friends.map((f, i) => ({
      friend: f,
      made: none,
      onBoard: [],
      // d's note is dated, the others' aren't.
      notes: [note(f.id, `line-${f.id}`, i === 3)],
    }));
    const tonight = nightNudges(input, "2026-12-12");
    expect(tonight.map(keysOf)).toEqual([
      ["note:a:line-a:undated"],
      ["note:b:line-b:undated"],
      // c's note lost out: their rhythm nudge takes the room.
      ["rhythm:c"],
      ["note:d:line-d:2026-12-12"],
    ]);
  });
});

describe("which 3 note nudges win a tie", () => {
  const note = (id: string, written: string, dated = false): NoteWanted => ({
    nudgeType: "just_in_time",
    key: noteKey(id, `line-${id}`, dated ? "2026-12-12" : null),
    day: "2026-12-12",
    lineId: `line-${id}`,
    dated,
    written,
  });
  const input = (id: string, firstName: string, written: string, dated = false) => ({
    friend: friend({ id, firstName }),
    made: none,
    onBoard: [],
    notes: [note(id, written, dated)],
  });
  const winners = (all: ReturnType<typeof input>[]): string[] =>
    nightNudges(all, "2026-12-12")
      .flatMap(keysOf)
      .filter((k) => k.startsWith("note:"))
      .sort();

  // Break: a cap that keeps whichever 3 come first in the input, so the winners change with the order.
  it("keeps the same 3 whatever order the friends come in: dated first, then written earliest, then first name, then id", () => {
    const all = [
      input("f1", "Zed", "2026-12-11"),
      input("f2", "Amy", "2026-12-11"),
      input("f3", "Bo", "2026-12-12"),
      input("f4", "Cy", "2026-12-12", true),
      input("f5", "Amy", "2026-12-11"),
      input("f9", "Amy", "2026-12-11"),
    ];
    // Cy is dated. Then three Amys and Zed were written earliest: Amys beat Zed on name, and f9 loses to f2 and f5 on id.
    // Bo, written later, loses.
    const want = ["note:f2:line-f2:undated", "note:f4:line-f4:2026-12-12", "note:f5:line-f5:undated"];
    for (let i = 0; i < 50; i++) {
      const shuffled = all.toSorted(() => Math.random() - 0.5);
      expect(winners(shuffled)).toEqual(want);
    }
  });
});

describe("the quote check on a nudge from a note", () => {
  // specs/015-notes: "the quote is in the line". Break: trusting the AI's quote, so a nudge can claim words you never
  // wrote.
  it("passes only words that are in the line", () => {
    expect(quoteIn("Noah is sick, staying home all week", "Noah is sick")).toBe(true);
    expect(quoteIn("Noah’s  interview is Tuesday", "noah's interview")).toBe(true);
    expect(quoteIn("Noah is sick", "Noah has the flu")).toBe(false);
    expect(quoteIn("Noah is sick", "is")).toBe(false);
    expect(quoteIn("Noah is sick", "")).toBe(false);
    // Letters are what count, not spaces or punctuation.
    expect(quoteIn("Really?!? No way", "?!?")).toBe(false);
    expect(quoteIn("Lunch a b c", "a b")).toBe(false);
    expect(quoteIn("Dinner Thu night", "Thu")).toBe(true);
  });
});

describe("the checks on a nudge Nudge wrote", () => {
  // Break: letting a title over 40 characters, an empty one or a made-up kind reach a bubble.
  it("drop one that breaks a rule, and take the first that passes", () => {
    const good = { text: "Ask how the climb went", details: "He was nervous.", countsAs: "text" };
    expect(checkWritten({ ...good, text: "Ask how the climbing competition went on Saturday" })).toBeNull();
    expect(checkWritten({ ...good, text: "   " })).toBeNull();
    expect(checkWritten({ ...good, countsAs: "hug" })).toBeNull();
    // What the database can't store, or a title that would show on two lines.
    expect(checkWritten({ ...good, details: "He was\u0000 nervous." })).toBeNull();
    expect(checkWritten({ ...good, text: "Ask how\u2028the climb went" })).toBeNull();
    expect(firstPassing([{ ...good, countsAs: "hug" }, { ...good, text: " Send that playlist " }, good])).toEqual({
      text: "Send that playlist",
      details: "He was nervous.",
      countsAs: "text",
    });
  });
});

describe("the hand-written list", () => {
  // Break: a hand-written nudge that a bubble would refuse, or a kind with too few or too many (3 to 5 each).
  it("has 3 to 5 for every kind, each a title that fits", () => {
    for (const kind of countsAsKinds) {
      expect(fallbacks[kind].length).toBeGreaterThanOrEqual(3);
      expect(fallbacks[kind].length).toBeLessThanOrEqual(5);
      for (const text of fallbacks[kind]) expect(titleFits(text)).toBe(true);
    }
  });

  // Break: repeating one among the last 10 bubbles with that friend instead of taking the next in turn.
  it("takes them in turn, passing over any among the last 10 bubbles", () => {
    const first = fallbackFor([]);
    const second = fallbackFor([first.text]);
    expect(second.text).not.toBe(first.text);
    expect(second.countsAs).not.toBe(first.countsAs);
    const old = [first.text, ...Array.from({ length: 10 }, (_, i) => `Something else ${String(i)}`)];
    expect(fallbackFor(old.reverse())).toEqual(first);
  });

  // Break: going back to the top of the list once its first one leaves the last 10, so most of it never comes.
  it("comes round the whole list for one friend before repeating", () => {
    const recent: string[] = [];
    const seen = new Set<string>();
    for (let night = 0; night < 15; night += 1) {
      const next = fallbackFor(recent);
      seen.add(next.text);
      recent.unshift(next.text);
    }
    expect(seen.size).toBe(15);
  });

  // Break: tonight's nudges for other friends pushing this friend's own bubbles out of their last 10, so one of those
  // comes again; or none left on a night with more friends than the list.
  it("passes over tonight's nudges for other friends too, while another is free", () => {
    const photo = "Send them a photo from your day";
    const call = "Call just to hear how they are";
    const recent = [...Array.from({ length: 9 }, (_, i) => `Something else ${String(i)}`), call];
    // After the photo comes the call, which is among the 10, so the next in turn.
    expect(fallbackFor(recent, [photo]).text).toBe("Think of one thing you love about them");
    const everyOne = Object.values(fallbacks).flat();
    expect(fallbackFor(recent, everyOne).text).toBe("Think of one thing you love about them");
  });

  // Break: starting a friend's turn from another friend's nudge tonight, so their own turn keeps starting over.
  it("keeps each friend's own turn on a night shared with others", () => {
    // Coffee (Meet up) is the 7th in turn; next comes the second Text one, whatever the first friend got tonight.
    const next = fallbackFor(["Grab a coffee together"], ["Call just to hear how they are"]);
    expect(next.text).toBe("Text them a song you've had on repeat");
  });
});
