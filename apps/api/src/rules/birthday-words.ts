// A friend's birthday in the words for a day ("Mia's birthday", "two weeks before her birthday"), read as the date saved
// on their page (specs/010-nudge-agent, "Say what Nudge already does, then ask"). Words it can't read are null, and stay
// as they were.
import { pingDayFor } from "./day-words.js";
import { addDays } from "./today.js";

// `names`: every name the friend goes by, as saved and as sent. `next`: their next birthday, today included; null with
// none saved, so another friend of that name never lends them theirs.
export interface KnownBirthday {
  friendId: string;
  names: string[];
  next: string | null;
}

// The birthday meant, what the words count from it ("two weeks before"; null for the day itself), and the day that is:
// today once it has gone by, as a ping's is (pingDayFor), with `gone` true.
export interface BirthdaySaid {
  next: string;
  before: string | null;
  day: string;
  gone: boolean;
}

// `own` is the friend the card is for, who "her birthday" means unless `modelDay`, the date Nudge read the words as, is
// one other friend's ("ask Noah for ideas before her birthday"); a date that's nobody's reads as nothing. A name no
// friend here goes by ("Rach" for Rachel) is `own` only when that date is their birthday too; two friends of one name
// are never chosen between.
export function birthdaySaid(
  said: string,
  { own, modelDay, known, today }: { own: string | null; modelDay: string | null; known: KnownBirthday[]; today: string },
): BirthdaySaid | null {
  const words = said.trim().toLowerCase().replaceAll("’", "'").replace(/\s+/g, " ");
  const found = /^(?:(?:on|for) )?(?:(?:the )?day of )?(?:(.+ (?:before|of)) )?(?:(.+) )?(?:birthday|bday|b-day)$/.exec(words);
  if (found === null) return null;
  const before = found[1] ?? null;
  const whose = (found[2] ?? "the").replace(/ (?:next|\d+(?:st|nd|rd|th))$/, "");
  const read = (birthday: KnownBirthday | undefined): BirthdaySaid | null => {
    const next = birthday?.next ?? null;
    const day = next === null || before === null ? next : pingDayFor(before, today, next);
    if (next === null || day === null) return null;
    // Counted from yesterday too: only a day before today moves with it.
    const gone = before !== null && day === today && pingDayFor(before, addDays(today, -1), next) !== today;
    return { next, before, day, gone };
  };
  const theirs = read(known.find((b) => b.friendId === own));
  if (/^(?:the|her|his|their)$/.test(whose)) {
    if (modelDay === null) return theirs;
    const meant = known.filter((b) => b.next === modelDay || read(b)?.day === modelDay);
    return meant.some((b) => b.friendId === own) ? theirs : meant.length === 1 ? read(meant[0]) : null;
  }
  const named = known.filter((b) => b.names.some((name) => [name, `${name}'`, `${name}'s`, `${name}s`].some((n) => n.toLowerCase() === whose)));
  if (named.length === 1) return read(named[0]);
  return named.some((b) => b.friendId === own) || (named.length === 0 && theirs !== null && theirs.day === modelDay) ? theirs : null;
}
