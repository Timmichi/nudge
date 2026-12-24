import { describe, expect, it } from "vitest";
import { birthdaySaid, type KnownBirthday } from "../src/rules/birthday-words.js";

// Wed Dec 23 2026. Mia's birthday is Sun May 16 2027, Leo's is Fri Feb 5 2027.
const TODAY = "2026-12-23";
const mia: KnownBirthday = { friendId: "mia", names: ["Mia Reyes", "Mia"], next: "2027-05-16" };
const leo: KnownBirthday = { friendId: "leo", names: ["Leo"], next: "2027-02-05" };
const said = (words: string, own: string | null = null, modelDay: string | null = null, known = [mia, leo]) =>
  birthdaySaid(words, { own, modelDay, known, today: TODAY });

describe("birthdaySaid", () => {
  // Spec 010, "Say what Nudge already does, then ask": a birthday in the words is that friend's saved date, read by code.
  // Break: "Mia's birthday" left as words no one can read (the card asks when), or the wrong friend's birthday.
  it("reads a friend's birthday as its saved date", () => {
    for (const words of ["Mia's birthday", "mia’s bday", "mias birthday", "on Mia's birthday", "Mia Reyes's birthday", "Mia's 30th birthday"]) {
      expect(said(words), words).toEqual({ next: "2027-05-16", before: null, day: "2027-05-16", gone: false });
    }
    expect(said("Leo's birthday")?.day).toBe("2027-02-05");
  });

  // Break: "her birthday" read as anyone's but the friend the card is for, or guessed when the card is for no one.
  it("reads her, his, their or the birthday as the card's own friend's", () => {
    for (const words of ["her birthday", "their birthday", "the birthday", "birthday"]) expect(said(words, "leo")?.day, words).toBe("2027-02-05");
    expect(said("her birthday")).toBeNull();
    expect(said("my birthday", "leo")).toBeNull();
  });

  // From /code-review: "remind me to ask Leo for ideas two weeks before her birthday", after talk about Mia. Break: Leo's
  // birthday on it, or one picked when Nudge's date is nobody's.
  it("reads her birthday as the friend's whose day Nudge's date is", () => {
    expect(said("two weeks before her birthday", "leo", "2027-05-02")).toMatchObject({ next: "2027-05-16", day: "2027-05-02" });
    expect(said("her birthday", "leo", "2027-05-16")?.day).toBe("2027-05-16");
    expect(said("two weeks before his birthday", "leo", "2027-01-22")?.next).toBe("2027-02-05");
    expect(said("two weeks before his birthday", "leo", "2027-02-05")?.next).toBe("2027-02-05");
    expect(said("her birthday", "leo", "2027-06-01")).toBeNull();
    const twins = [leo, mia, { ...mia, friendId: "ana", names: ["Ana"] }];
    expect(said("her birthday", "leo", "2027-05-16", twins)).toBeNull();
    expect(said("her birthday", "ana", "2027-05-16", twins)?.day).toBe("2027-05-16");
  });

  // Break: counted from today, or "two weeks before" lost and the reminder set for the day itself.
  it("counts back from the birthday", () => {
    expect(said("two weeks before Mia's birthday")).toEqual({ next: "2027-05-16", before: "two weeks before", day: "2027-05-02", gone: false });
    expect(said("the week before her birthday", "mia")?.day).toBe("2027-05-09");
    expect(said("a month before Mia's birthday")?.day).toBe("2027-04-16");
    expect(said("the morning of Mia's birthday")).toEqual({ next: "2027-05-16", before: "the morning of", day: "2027-05-16", gone: false });
  });

  // A name code doesn't know ("Rach" for Rachel) is the card's own friend only when Nudge's date is that friend's
  // birthday too. Break: Jake's birthday read as Leo's because the card is for Leo.
  it("leaves a name it doesn't know, unless Nudge's date says it's the card's friend", () => {
    expect(said("Jake's birthday", "leo")).toBeNull();
    expect(said("Jake's birthday", "leo", "2027-03-01")).toBeNull();
    expect(said("Leonard's birthday", "leo", "2027-02-05")?.day).toBe("2027-02-05");
    expect(said("a week before Leonard's birthday", "leo", "2027-01-29")?.day).toBe("2027-01-29");
  });

  // Break: one of two Sams picked in silence.
  it("takes one of two friends with a name only when the card is for them", () => {
    const sams = [{ friendId: "s1", names: ["Sam"], next: "2027-03-01" }, { friendId: "s2", names: ["Sam"], next: "2027-06-01" }];
    expect(said("Sam's birthday", null, null, sams)).toBeNull();
    expect(said("Sam's birthday", "s2", null, sams)?.day).toBe("2027-06-01");
  });

  // From /code-review. Break: the other Sam's birthday on a card for the Sam who has none saved.
  it("never gives a friend with none saved another friend's birthday", () => {
    const sams = [{ friendId: "s1", names: ["Sam"], next: "2027-03-01" }, { friendId: "s2", names: ["Sam"], next: null }];
    expect(said("Sam's birthday", "s2", null, sams)).toBeNull();
    expect(said("Sam's birthday", null, null, sams)).toBeNull();
    expect(said("Sam's birthday", "s1", null, sams)?.day).toBe("2027-03-01");
  });

  // From /code-review. Break: "on the day of Mia's birthday" not read, so the card asks when although the user said it.
  it("reads the day of a birthday, and on the day before it", () => {
    for (const words of ["on the day of Mia's birthday", "the day of Mia's birthday"]) {
      expect(said(words), words).toMatchObject({ before: null, day: "2027-05-16" });
    }
    expect(said("on the day before Mia's birthday")?.day).toBe("2027-05-15");
  });

  // From /code-review. Break: a day already gone by given as today, so dinner "a week before" is offered for tonight.
  it("says when the day counted back has gone by", () => {
    const soon = [{ ...mia, next: "2026-12-26" }];
    expect(said("a week before Mia's birthday", null, null, soon)).toMatchObject({ day: TODAY, gone: true });
    expect(said("3 days before Mia's birthday", null, null, soon)).toMatchObject({ day: TODAY, gone: false });
  });

  it("leaves words that aren't a birthday", () => {
    for (const words of ["Sunday", "two weeks before", "Mia's birthday weekend", "the week of Mia's birthday"]) expect(said(words, "mia"), words).toBeNull();
  });
});
