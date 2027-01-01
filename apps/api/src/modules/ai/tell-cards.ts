// The cards in Nudge's answer (specs/010-nudge-agent, "The AI calls"), checked before the app sees them: every length
// limit, days from the user's own words (rules/day-words.ts; a promise's day is today or later, a reminder pings in
// the future and has a time, or is only its day), and each person the friend Nudge picked from the
// list it was sent. A person it picked no friend for, or a friend not on that list, comes back in unknownNames, so the
// card asks "Who is Lily?". Words over a limit are cut to whole words (fitted). Any card the
// app couldn't save throws the whole answer away.
import { birthdaySaid, type BirthdaySaid, type KnownBirthday } from "../../rules/birthday-words.js";
import { agreedDay, agreedTime, dayFor, dayGuessed, inComingYear, isDay, miscounted, monthFirstIfThisMonth, pingBefore, pingDayFor, movedBy, timeGuessed, withoutBy, type CardDay } from "../../rules/day-words.js";
import { allToCome, defaultReminderPings, MORNING, type Ping } from "../../rules/reminders.js";
import type { CountsAs } from "../../rules/stars.js";
import { addDays, dayNumber } from "../../rules/today.js";
import { titleFits } from "../../rules/title.js";
import { onYourClock, withoutTimeLine, type Place } from "../../rules/places.js";
import { saysRepeat } from "../../rules/repeat-words.js";
import type { Repeat } from "../../rules/repeats.js";
import { DAY_AFTER, DAYS_BEFORE_MAX, onOtherDays, pingsOfRepeat, repeatOnCard, type RepeatOnCard } from "./tell-repeats.js";

// A day is the user's words for it ("next Friday", "the day before"), with the date the model read them as
// (`dayAsDate`); a time is the model's HH:MM, with the user's words for it (`timeWords`). Code reads the words, and a
// reading the model disagrees with is no day or no time (rules/day-words.ts, agreedDay and agreedTime). Left out (not
// null), the words are `day` and `time` alone, read by code.
export interface PingForm {
  day: string;
  dayAsDate?: string | null;
  time: string | null;
  timeWords?: string | null;
}
// A person on a card as Nudge wrote them: the name as the user wrote it, and the friend it means by their ref on the
// list it was sent ("f2"); or null, with the refs of the 2 or 3 friends it can't choose between, or none.
export interface PersonForm {
  name: string;
  friend: string | null;
  between: string[];
}

// A card as Nudge wrote it, names and all.
export type CardForm =
  | {
      kind: "promise";
      what: string;
      details: string;
      day: string | null;
      dayAsDate?: string | null;
      // The saved note the day's words came from, counted from 1 as sent (tell.ts); 0 or left out for none.
      dayFromNote?: number | null;
      time: string | null;
      timeWords?: string | null;
      // The open card's time, when the words say how far to move it ("an hour later"), and whether you typed those words
      // in this message (tell.ts).
      movedFrom?: { time: string; typed: boolean };
      // The open card's day, which a repeat added to it starts on (tell.ts).
      openDay?: string | null;
      openRepeats?: boolean;
      friends: PersonForm[];
      countsAs: CountsAs;
      pings: PingForm[];
      needed: ("what" | "day" | "friends")[];
    }
  | {
      kind: "reminder";
      what: string;
      details: string;
      friend: PersonForm | null;
      happensOn: string | null;
      happensOnAsDate?: string | null;
      dayFromNote?: number | null;
      openDay?: string | null;
      openRepeats?: boolean;
      pings: PingForm[];
      needed: ("what" | "pings")[];
    }
  | { kind: "note"; line: string; friend: PersonForm | null };

// A card as the app gets it: friends by id. One that repeats has its `repeat`, with its first date as the card's day;
// one whose words say it repeats but not clearly how ("every weekend") needs "repeats".
export type Card =
  | (Omit<Extract<CardForm, { kind: "promise" }>, Readings | "pings" | "needed"> & {
      repeat?: Repeat;
      needed: ("what" | "day" | "friends" | "repeats")[];
      pings: Ping[];
      friendIds: string[];
      unknownNames: string[];
      // Your words for a day or time that is Nudge's guess ("this weekend", "after 7"), shown with a "?"; left out when
      // your words named both (spec 010, "A guessed day or time").
      guessed?: { day?: string; time?: string };
    })
  | (Omit<Extract<CardForm, { kind: "reminder" }>, Readings | "pings" | "needed"> & {
      repeat?: Repeat;
      needed: ("what" | "pings" | "repeats")[];
      pings: Ping[];
      friendId: string | null;
      unknownNames: string[];
    })
  | { kind: "note"; line: string; friendId: string | null; unknownNames: string[] };

export interface Idea {
  text: string;
  details: string;
  countsAs: CountsAs;
  // The friends it's for, as Nudge picked them (tell.ts).
  friendIds: string[];
}

const CARDS_MAX = 5;
const REMINDER_WHAT_MAX = 140;
const DETAILS_MAX = 500;
const TIME_LINE_MAX = 100;
const NOTE_LINE_MAX = 280;
// As the save routes take them: POST /v1/bubbles (5 friends) and POST /v1/reminders (20 pings).
const FRIENDS_MAX = 5;
const PINGS_MAX = 20;

const length = (text: string): number => Array.from(text).length;

// Small words a cut title shouldn't end on ("Send flowers to Priya's mom and her").
const TRAILING = new Set(["a", "an", "the", "and", "or", "but", "to", "with", "for", "at", "on", "in", "of", "from", "my", "your", "his", "her", "their", "our", "its", "&"]);
const graphemes = new Intl.Segmenter("en", { granularity: "grapheme" });

// Each limit counted the way its save counts it: a promise's What and an idea as a bubble title (titleFits, 40 as a
// person counts), a reminder's What and a note's line in UTF-16 units (POST /v1/reminders, and the note store's 500),
// Details in code points.
export const fitsTitle = titleFits;
const fitsReminder = (text: string): boolean => text.length <= REMINDER_WHAT_MAX;
const fitsNote = (text: string): boolean => text.length <= NOTE_LINE_MAX;
const fitsDetails = (text: string): boolean => length(text) <= DETAILS_MAX;

// Whether the text ending at `end` cuts one of `whole` in two. Your phone numbers and emails are masked in the log
// whole ("415 555 0132" is [phone 1]), so half of one would be kept unmasked.
function splits(text: string, end: number, whole: string[]): boolean {
  return whole.some((value) => {
    for (let at = text.indexOf(value); at !== -1 && at < end; at = text.indexOf(value, at + 1)) {
      if (at + value.length > end) return true;
    }
    return false;
  });
}

// Text that doesn't fit, cut at the last whole word that does, without a small word or a comma at its end, and never
// inside one of `whole` (your details); one word that doesn't fit alone is cut between characters, never inside one
// (an emoji stays whole). The cut is always the start of the text.
export function cut(text: string, fits: (text: string) => boolean, whole: string[]): string {
  if (fits(text)) return text;
  const words = text.split(" ");
  while (words.length > 1) {
    words.pop();
    while (words.length > 1 && TRAILING.has((words.at(-1) ?? "").toLowerCase().replace(/[,;:]$/, ""))) words.pop();
    const shorter = words.join(" ").replace(/[\s,;:–-]+$/, "");
    if (shorter !== "" && fits(shorter) && !splits(text, shorter.length, whole)) return shorter;
  }
  const characters = [...graphemes.segment(text)].map((g) => g.segment);
  while (characters.length > 0 && (!fits(characters.join("")) || splits(text, characters.join("").length, whole))) characters.pop();
  return characters.join("");
}

// Cut with "…" at the end, so you can see words are gone: for a note's line and Details, which keep no copy.
const shortened = (text: string, fits: (text: string) => boolean, whole: string[]): string =>
  fits(text) ? text : `${cut(text, (t) => fits(`${t}…`), whole)}…`;

// A What that doesn't fit, cut (Decision 9, from the Claude review of #563): its full words go first in Details, so
// nothing the user said is lost, and Details is then held to its own limit. `whole`: your details, never cut in two.
export function fitted(
  what: string,
  details: string,
  fits: (text: string) => boolean,
  whole: string[],
): { what: string; details: string } {
  const cutWhat = cut(what, fits, whole);
  // No cut fits outside your details ("jonathan.smithson@big-company-example.com lease renewal", from /code-review of
  // #589): they leave the title, which Details keep; a title that was only them is empty, and the card asks for it.
  const without = whole.reduce((words, value) => words.replaceAll(value, " "), what).replace(/\s+/g, " ").trim();
  const short = cutWhat === "" && without !== what ? cut(without, fits, []) : cutWhat;
  if (short === what) return { what, details: shortened(details, fitsDetails, whole) };
  const full = details === "" ? what : `${what.replace(/[.!?]+$/, "")}. ${details}`;
  return { what: short, details: shortened(full, fitsDetails, whole) };
}

// A time as HH:MM from what the model wrote ("19:00", "7pm", "7:30 pm", "noon"); null for words that aren't a time
// ("morning"), so the card keeps no time instead of the whole answer being thrown away. Never a made-up time.
export function timeOf(said: string | null): string | null {
  if (said === null) return null;
  const words = said.trim().toLowerCase();
  if (words === "noon") return "12:00";
  const found = /^(\d{1,2})(?::([0-5]\d))?\s*(am|pm)?$/.exec(words);
  if (found?.[1] === undefined) return null;
  let hours = Number(found[1]);
  const minutes = found[2] ?? "00";
  if (found[3] === undefined && found[2] === undefined) return null;
  if (found[3] !== undefined) {
    if (hours < 1 || hours > 12) return null;
    hours = (hours % 12) + (found[3] === "pm" ? 12 : 0);
  }
  return hours > 23 ? null : `${String(hours).padStart(2, "0")}:${minutes}`;
}

interface Context {
  // The friends sent with the message, each with the ref Nudge picks them by.
  friends: { id: string; ref: string }[];
  today: string;
  timeZone: string;
  // The day each saved note sent was written, in the order sent; a card's dayFromNote 1 is the first.
  noteDays: string[];
  // The places named in the chat whose time zone code knows (rules/places.ts), nearest words first, and your friends'
  // names, for "9 her time" and "9 Ingrid's time".
  places: Place[][];
  names: string[];
  // The days of the answer's cards (cardDays), which checkedCards adds.
  cardDays?: CardDay[];
  // Your messages in this chat, this one last, for a weekday typed in it (rules/day-words.ts, miscounted).
  yours: string[];
  // The birthdays saved for the friends the chat is about.
  birthdays: KnownBirthday[];
}

// The friends Nudge picked, by id, and the names of people it picked no friend on the list for. A blank name with no
// friend is no one.
export function matched(people: PersonForm[], friends: Context["friends"]) {
  const ids: string[] = [];
  const unknown: string[] = [];
  for (const person of people) {
    const friend = friends.find((f) => f.ref === person.friend);
    const name = person.name.trim();
    if (friend !== undefined) {
      if (!ids.includes(friend.id)) ids.push(friend.id);
    } else if (name !== "" && !unknown.includes(name)) unknown.push(name);
  }
  return { ids, unknown };
}

// The card as Nudge wrote it, without the names it was given (the app gets friends by id) or its readings of days and
// times (code's go out instead).
type Readings = "friends" | "friend" | "dayAsDate" | "timeWords" | "movedFrom" | "openDay" | "openRepeats" | "happensOnAsDate" | "dayFromNote";
function withoutNames<
  T extends {
    friends?: PersonForm[];
    friend?: PersonForm | null;
    dayAsDate?: string | null;
    timeWords?: string | null;
    movedFrom?: { time: string; typed: boolean };
    openDay?: string | null;
    openRepeats?: boolean;
    happensOnAsDate?: string | null;
    dayFromNote?: number | null;
  },
>(card: T): Omit<T, Readings> {
  const rest: Partial<T> = { ...card };
  delete rest.friends;
  delete rest.friend;
  delete rest.dayAsDate;
  delete rest.timeWords;
  delete rest.movedFrom;
  delete rest.openDay;
  delete rest.openRepeats;
  delete rest.happensOnAsDate;
  delete rest.dayFromNote;
  return rest as Omit<T, Readings>;
}

// A reading the model gave: "" (as the answer has it), null or left out is none.
const given = (reading: string | null | undefined): string | null => (reading == null || reading === "" ? null : reading);

// A time read by code from the user's words, against the model's reading; with no words given, the model's own
// HH:MM as before (a time it can't write as one is no time).
const timeRead = (form: { time: string | null; timeWords?: string | null }): string | null => {
  const words = given(form.timeWords);
  return words === null ? timeOf(form.time) : agreedTime(words, timeOf(form.time));
};

// A day's words apart from its time's: "Fri 7" beside "7" is Fri. Only when code can't read them whole ("Jan 7" is a day)
// and what's left is a day ("every Friday until Jan 7" stays).
function dayApart(day: string, timeWords: string | null | undefined, from: string): string {
  const time = given(timeWords);
  if (time === null || dayFor(day, from) !== null || !day.endsWith(` ${time}`)) return day;
  const left = day.slice(0, -time.length).replace(/ (?:at )?$/, "");
  return dayFor(left, from) === null ? day : left;
}

// A card's own day, apart from its time.
export function dayOf(card: Exclude<CardForm, { kind: "note" }>, from: string): string | null {
  const [day, timeWords] = card.kind === "promise" ? [card.day, card.timeWords] : [card.happensOn, card.pings[0]?.timeWords];
  return day === null ? null : dayApart(day, timeWords, from);
}

// The card with its days apart from their times, and a ping's "2 hours before" written as its time too as no time.
function daysApart(card: Exclude<CardForm, { kind: "note" }>, from: string): typeof card {
  const pings = card.pings.map((p) =>
    p.timeWords === p.day && / before$/i.test(p.day) ? { ...p, time: "", timeWords: "" } : { ...p, day: dayApart(p.day, p.timeWords, from) },
  );
  return card.kind === "reminder" ? { ...card, happensOn: dayOf(card, from), pings } : { ...card, day: dayOf(card, from), pings };
}

// The card with every date the model wrote in its right year (rules/day-words.ts, inComingYear).
function inRightYear(card: Exclude<CardForm, { kind: "note" }>, from: string): typeof card {
  const right = (date: string | null | undefined, words: string | null): string | null => (date == null ? null : inComingYear(date, words ?? "", from));
  const pings = card.pings.map((p) => ({ ...p, dayAsDate: right(p.dayAsDate, p.day) }));
  return card.kind === "promise"
    ? { ...card, dayAsDate: right(card.dayAsDate, card.day), pings }
    : { ...card, happensOnAsDate: right(card.happensOnAsDate, card.happensOn), pings };
}

// The model's date for a day, to check code's by: none when it gave none, or when it only miscounted a weekday you typed
// in this message. A note's words count from its day, so they're always checked.
function dateToCheck(words: string, asDate: string | null | undefined, from: string, context: Context): string | null {
  const date = given(asDate);
  return date !== null && from === context.today && miscounted(date, words, context.yours, from, context.cardDays) ? null : date;
}

// The day of each card in an answer that has one, as its words and the model's date. A note's words count from its day.
export function cardDays(cards: CardForm[], today: string): CardDay[] {
  return cards.flatMap((card) => {
    if (card.kind === "note" || (card.dayFromNote ?? 0) > 0) return [];
    const said = dayOf(card, today);
    const date = given(card.kind === "promise" ? card.dayAsDate : card.happensOnAsDate);
    return said === null || date === null ? [] : [{ said, modelRead: inComingYear(date, said, today) }];
  });
}

// A day from its words (dayFor), counted from `from` (today, or the day a note was written), checked against the date
// the model read them as when it gave one. A day before today is none: a note's "next week" from a month ago has
// passed, and Nudge makes nothing for a day gone by.
function dayRead(words: string | null, asDate: string | null | undefined, from: string, context: Context): string | null {
  if (words === null) return null;
  const day = agreedDay(dayFor(words, from), dateToCheck(words, asDate, from, context), monthFirstIfThisMonth(words, from));
  return day === null || day < context.today ? null : day;
}

// A card's day and time on your clock, and whether Nudge guessed them. A promise's time said on another place's clock
// ("12 AM her time") is worked out by code (spec 010, "Times in another place"): the reading the model also gave, or the
// last (the evening one) when it gave none; its day is the one it lands on for you, a guess when that isn't the day
// said. `unplaced`: the words for a time code couldn't put on your clock, or that has gone by.
function whenOf(card: Exclude<CardForm, { kind: "note" }>, said: string | null, context: Context) {
  const plain = { day: said, guessedDay: false, unplaced: null };
  if (card.kind !== "promise") return { ...plain, time: null, guessedTime: false };
  const words = given(card.timeWords);
  const theirs = words === null ? null : onYourClock(words, said, context.places, context.timeZone, context.names);
  if (theirs === null && card.movedFrom !== undefined && words !== null) {
    // The model's sum, plain when code's agrees on words you typed. With none, the time the card had, to check if you
    // asked for the move: one the model leaves alone ("remind me an hour earlier") comes back as it was.
    const { time: from, typed } = card.movedFrom;
    const time = timeOf(card.time);
    if (time === null) return { ...plain, time: from, guessedTime: typed };
    return { ...plain, time, guessedTime: time !== from && !(typed && movedBy(words, from, time)) };
  }
  if (theirs === null) {
    const time = timeRead(card);
    return { ...plain, time, guessedTime: time !== null && words !== null && timeGuessed(words) };
  }
  const modelRead = timeOf(card.time);
  const readings = theirs === "unknown" ? [] : theirs.readings.filter((r) => r.day === null || r.day >= context.today);
  const read = modelRead === null ? readings.at(-1) : readings.find((r) => r.time === modelRead);
  if (theirs === "unknown" || read === undefined) return { ...plain, time: null, guessedTime: false, unplaced: words };
  return { day: read.day, time: read.time, guessedDay: read.day !== said, guessedTime: theirs.guessed, unplaced: null };
}

// The pings from the model's words: each day read (pingDayFor, counted from the card's day when it says "the day
// before"), and a ping with no time set as a hand-made reminder's is (9 AM that day, or an hour from now once that has
// passed; Tim's answer 6 of 2026-12-17). A day it can't read is left off; a made-up time throws the card away (null).
// `from` is the day the words count from: today, or the day of the note the card's day came from.
function pingsFrom(
  pings: PingForm[],
  // `off`: how many days the model's date for the card is from the day said, when it only miscounted it.
  card: { day: string | null; time: string | null; saidDay: string | null; off: number },
  context: Context,
  now: Date,
  from: string,
): Ping[] | null {
  // A card moved to another of your days by its time in another place: pings are read from the day said, then those that
  // count from it move with the card (from /code-review).
  const { day: cardDay, saidDay } = card;
  const moved = cardDay === null || saidDay === null ? 0 : dayNumber(cardDay) - dayNumber(saidDay);
  const read: Ping[] = [];
  for (const ping of pings) {
    const time = timeRead(ping);
    // A time the model and the user's words disagree on is no ping, never the 9 AM a ping with no time gets: the
    // reminder then asks when (from /code-review).
    if (time === null && given(ping.timeWords) !== null) continue;
    // Every day a ping lands on, however it was read, is checked against the model's date for it.
    const modelDay = dateToCheck(ping.day, ping.dayAsDate, from, context);
    const agrees = (day: string | null): boolean => modelDay === null || modelDay === day || (day !== null && [moved, card.off].some((days) => modelDay === addDays(day, days)));
    // "an hour before" the plan's own time, whatever time the model wrote. The plan's own day with no time ("that
    // day", "Friday") is the default Remind me of a promise made by hand, an hour before its time
    // (rules/reminders.ts); "the morning of" keeps 9 AM.
    const plain =
      time === null &&
      card.day !== null &&
      !/morning/i.test(ping.day) &&
      pingDayFor(ping.day, from, saidDay) === saidDay &&
      agrees(saidDay);
    const before = pingBefore(plain ? "an hour before" : ping.day, card.day, card.time, context.timeZone, now);
    if (before !== null) {
      read.push(before);
      continue;
    }
    // An open card's 1 AM ping, copied as it was said to the model, is still that night's.
    const lateNight = ping.day === DAY_AFTER && saidDay !== null && time !== null && time < "03:00";
    const said = lateNight ? addDays(saidDay, 1) : pingDayFor(ping.day, from, saidDay);
    if (!agrees(said)) continue;
    const withCard = said !== null && (said === saidDay || pingDayFor(ping.day, from, null) !== said);
    const day = withCard ? addDays(said, moved) : said;
    // A day already past is left off; only today's passed 9 AM becomes an hour from now, as by hand (from /code-review).
    if (day === null || day < context.today) continue;
    const [byHand] = defaultReminderPings(context.timeZone, now, { day });
    if (time !== null) read.push({ day, time });
    else if (byHand !== undefined) read.push(byHand);
  }
  return read;
}

// A reminder pings only when it has a time (Tim, 2026-12-22), so a ping with no time that is only the reminder's day
// ("remind me Sunday to…" written as a ping, or in both places) is taken off. With no day of its own, or one gone by,
// the latest day said is its day. A ping asked for beside its day ("the day before", a second day) stays, at 9 AM, and
// so does a morning ("tomorrow morning"), also when it's only written as the day.
type ReminderForm = Extract<CardForm, { kind: "reminder" }>;
const untimed = (ping: PingForm): boolean => given(ping.time) === null && given(ping.timeWords) === null;
function withoutDayPings(card: ReminderForm, from: string, context: Context): ReminderForm {
  let day = dayRead(given(card.happensOn), card.happensOnAsDate, from, context);
  let { happensOn, happensOnAsDate } = card;
  const morning = happensOn !== null && /morning/i.test(happensOn) ? [{ day: happensOn, dayAsDate: happensOnAsDate ?? null, time: null }] : [];
  const pings: PingForm[] = card.pings.length === 0 ? morning : card.pings;
  // A day of its own that can't be read is never swapped for a ping's: the pings stay as they are.
  const own = given(card.happensOnAsDate) ?? given(card.happensOn);
  if (day === null && pings.some(untimed) && (own === null || (isDay(own) && own < context.today))) {
    for (const ping of pings) {
      const said = dayRead(ping.day, ping.dayAsDate, from, context);
      if (said !== null && (day === null || said > day)) [day, happensOn, happensOnAsDate] = [said, ping.day, ping.dayAsDate];
    }
  }
  if (day === null) return card;
  const onlyItsDay = (p: PingForm) => {
    const date = dateToCheck(p.day, p.dayAsDate, from, context);
    // The date the model gave the card's own day is that day, also when it miscounted it.
    const toCheck = date === given(happensOnAsDate) ? null : date;
    return !/morning|before/i.test(`${withoutBy(p.day)} ${withoutBy(happensOn ?? "")}`) && agreedDay(pingDayFor(p.day, from, day), toCheck, monthFirstIfThisMonth(p.day, from)) === day;
  };
  return { ...card, happensOn, happensOnAsDate: happensOnAsDate ?? null, pings: pings.filter((p) => !untimed(p) || !onlyItsDay(p)) };
}

// The card with a friend's birthday in its words as the saved date ("Mia's birthday", "two weeks before her birthday").
// A reminder counted back from a birthday is for the birthday, with that ping: so is one whose only words are "two weeks
// before Mia's birthday", as "the day before" a plan is (Tim, 2026-12-23).
function withBirthdays<T extends Exclude<CardForm, { kind: "note" }>>(card: T, context: Context): T {
  if (context.birthdays.length === 0) return card;
  const { ids } = matched(card.kind === "promise" ? card.friends : card.friend === null ? [] : [card.friend], context.friends);
  const own = ids.length === 1 ? (ids[0] ?? null) : null;
  const read = (words: string | null, asDate: string | null | undefined) =>
    given(words) === null ? null : birthdaySaid(words ?? "", { own, modelDay: given(asDate), known: context.birthdays, today: context.today });
  const pings = card.pings.map((ping) => ({ ping, said: read(ping.day, ping.dayAsDate) }));
  // A ping's words, counted from the card's own day when that is the birthday.
  const pingsOn = (day: string | null): PingForm[] =>
    pings.map(({ ping, said }) => (said === null ? ping : { ...ping, day: said.next === day && said.before !== null ? said.before : said.day }));
  if (card.kind === "promise") {
    const said = read(card.day, card.dayAsDate);
    // A day already gone by is left as words no one can read, so the card asks which day.
    return said === null || said.gone ? { ...card, pings: pingsOn(null) } : { ...card, day: said.day, dayFromNote: 0, pings: pingsOn(said.day) };
  }
  const said = read(card.happensOn, card.happensOnAsDate);
  if (said === null && given(card.happensOn) !== null) return { ...card, pings: pingsOn(null) };
  const countsBack = (s: BirthdaySaid | null) => s !== null && s.before !== null;
  // "Two weeks before" on its own beside the day "two weeks before Mia's birthday" is that same day, never two weeks more.
  const saysAgain = ({ day, dayAsDate }: PingForm) =>
    said !== null && / before$/i.test(day.trim()) && agreedDay(pingDayFor(day, context.today, said.next), given(dayAsDate)) === said.day;
  const from = pings.length === 0 || pings.some((p) => saysAgain(p.ping)) ? said : (pings.find((p) => countsBack(p.said))?.said ?? null);
  if (from === null || !countsBack(from)) {
    return said === null ? { ...card, pings: pingsOn(null) } : { ...card, happensOn: said.day, dayFromNote: 0, pings: pingsOn(said.day) };
  }
  const only: PingForm[] = [{ day: from.before ?? "", dayAsDate: card.happensOnAsDate ?? null, time: null }];
  // Nudge's date for "two weeks before…" is the ping's, so it isn't checked against the birthday.
  const happensOnAsDate = countsBack(said) ? null : (card.happensOnAsDate ?? null);
  // "That day" beside it is the day counted back, never the birthday the card moves to.
  const thatDay = (ping: PingForm) => countsBack(said) && /^(?:that|(?:the )?same) (?:day|morning|afternoon|evening)$/i.test(ping.day.trim());
  const moved = pingsOn(from.next).map((ping) => (thatDay(ping) ? { ...ping, day: said?.day ?? ping.day } : ping));
  // "Two weeks and one week before", with the first written as the reminder's day: it's a ping too, never lost.
  if (countsBack(said) && !pings.some((p) => p.said?.day === said?.day || saysAgain(p.ping) || thatDay(p.ping))) {
    moved.unshift({ day: said?.day ?? "", dayAsDate: card.happensOnAsDate ?? null, time: null });
  }
  return { ...card, happensOn: from.next, happensOnAsDate, dayFromNote: 0, pings: pings.length === 0 ? only : moved };
}

// The card with its repeat, when its day's words say one: the words become its first date, and its pings are said from
// that. A reminder with no day of its own may say it in a ping ("every day at 9"). `repeats` is null for any other card.
function withRepeat(card: Exclude<CardForm, { kind: "note" }>, from: string | null, context: Context, now: Date): { card: typeof card; repeats: RepeatOnCard | null } {
  const none = { card, repeats: null };
  if (from === null) return none;
  const read = (words: string, asDate: string | null | undefined, timed: PingForm[]) =>
    repeatOnCard({ words, modelDay: given(asDate), from, openDay: card.openDay ?? null, openRepeats: card.openRepeats ?? false, timed }, context, now);
  if (card.kind === "promise") {
    if (card.day === null || !saysRepeat(card.day)) return none;
    const repeats = read(card.day, card.dayAsDate, [{ day: "that day", time: whenOf(card, context.today, context).time }]);
    return { card: { ...card, day: repeats.day, dayAsDate: null, dayFromNote: 0, pings: pingsOfRepeat(card.pings, repeats, from) }, repeats };
  }
  const own = given(card.happensOn);
  const said = own === null ? card.pings.find((p) => saysRepeat(p.day)) : { day: own, dayAsDate: card.happensOnAsDate };
  if (said === undefined || !saysRepeat(said.day)) return none;
  // "Every morning" pings at 9 AM, as "tomorrow morning" does (withoutDayPings), also beside a ping on only "that day".
  const morning = /morning/i.test(said.day);
  const asked: PingForm[] = card.pings.length === 0 && morning ? [{ day: said.day, time: null }] : card.pings;
  const timed = asked.map((ping) => ({ ...ping, time: timeRead(ping) ?? (morning || /morning/i.test(ping.day) ? MORNING : null) }));
  // Pings on other days are two repeats: no words, so the card asks.
  const repeats = read(own === null && onOtherDays(card.pings, said.day, from) ? "" : said.day, said.dayAsDate, timed);
  const pings = pingsOfRepeat(asked, repeats, from).map((ping) =>
    morning && untimed(ping) && pingDayFor(ping.day, from, repeats.day) === repeats.day ? { ...ping, day: "that morning" } : ping,
  );
  return { card: { ...card, happensOn: repeats.day, happensOnAsDate: null, dayFromNote: 0, pings }, repeats };
}

// Every ping of a repeat is kept for its later dates, also when it has gone by for the first one, so they're read as if
// said a month ago: nothing is moved to today or left out. A ping the save wouldn't take (DAYS_BEFORE_MAX) is left off.
const MONTH = 31;
const earlier = (now: Date): Date => new Date(now.getTime() - MONTH * 86_400_000);

function checkedCard(written: CardForm, context: Context, put: (text: string) => string, now: Date, whole: string[]): Card | null {
  if (written.kind === "note") {
    const { ids, unknown } = matched(written.friend === null ? [] : [written.friend], context.friends);
    const line = shortened(put(written.line), fitsNote, whole);
    if (length(line) < 1) return null;
    return { kind: "note", line, friendId: ids[0] ?? null, unknownNames: unknown };
  }
  // Words from a saved note count from the day it was written; a note number that wasn't sent is no day.
  const countsFrom = ({ dayFromNote }: { dayFromNote?: number | null }) =>
    dayFromNote == null || dayFromNote === 0 ? context.today : (context.noteDays[dayFromNote - 1] ?? null);
  const wordsFrom = countsFrom(written) ?? context.today;
  const dated = withBirthdays(inRightYear(daysApart(written, wordsFrom), wordsFrom), context);
  const { card: form, repeats } = withRepeat(dated, countsFrom(dated), context, now);
  const from = countsFrom(form);
  const card = form.kind === "reminder" && from !== null ? withoutDayPings(form, from, context) : form;
  const { ids, unknown } = matched(card.kind === "promise" ? card.friends : card.friend === null ? [] : [card.friend], context.friends);
  const fits = card.kind === "promise" ? fitsTitle : fitsReminder;
  const sentBack = put(card.details);
  const ownDetails = withoutTimeLine(sentBack, context.names);
  // The "Time: 10 PM her time" an earlier answer added, for a card that still has no time.
  const oldTimeLine = sentBack.slice(ownDetails.length).trim();
  const { what, details } = fitted(put(card.what), ownDetails, fits, whole);
  if (card.pings.length > PINGS_MAX) return null;
  // The card's own day from the words for it: "next Friday" said on a Wednesday is 9 days away (rules/day-words.ts).
  // Words it can't read leave the day empty, so the card asks which day.
  // Checked against the date the model read the words as: when they disagree, no day, and the card asks.
  const words = from === null ? null : card.kind === "promise" ? card.day : card.happensOn;
  const asDate = card.kind === "promise" ? card.dayAsDate : card.happensOnAsDate;
  // Pings counted from the card's day only when that day is still to come.
  const saidDay = from === null ? null : dayRead(words, asDate, from, context);
  const modelDay = given(asDate);
  const off = saidDay === null || modelDay === null ? 0 : dayNumber(modelDay) - dayNumber(saidDay);
  const { day, time, guessedDay, guessedTime, unplaced } = whenOf(card, saidDay, context);
  // A card from a note whose day has gone by, or can't be read, gets no ping at all: Nudge never reminds you of a day
  // gone by (from /code-review), and a reminder then asks when.
  const fromNote = card.dayFromNote != null && card.dayFromNote > 0;
  const read =
    from === null || (fromNote && day === null)
      ? []
      : repeats === null
        ? pingsFrom(card.pings, { day: day !== null && day >= context.today ? day : null, time, saidDay, off }, context, now, from)
        : pingsFrom(card.pings, { day, time, saidDay, off }, { ...context, today: addDays(context.today, -MONTH) }, earlier(now), addDays(from, -MONTH));
  if (read === null) return null;
  // A time in another place can move the day off the repeat's ("every Tuesday at 9 PM her time"): the card then asks.
  const repeat = repeats !== null && day === saidDay ? repeats.repeat : null;
  // A ping already past ("Remind me Friday" on Friday afternoon is 09:00 today; a week before news that's 3 days off)
  // is left off, and a reminder left with none asks when, instead of the whole answer being thrown away (from
  // /code-review). Only pings to come reach the app, so the save never refuses one.
  // A repeat's save takes them up to a week before each date. A reminder with an earlier one asks when; a promise, which
  // can't ask, has it a week before, where its card shows it.
  const earliest = repeat === null ? "" : addDays(repeat.startsOn, -DAYS_BEFORE_MAX);
  const early = read.some((p) => p.day < earliest);
  const kept = repeat === null ? read.filter((p) => allToCome(context.timeZone, [p], now)) : read.flatMap((p) => (p.day >= earliest ? [p] : card.kind === "promise" ? [{ ...p, day: earliest }] : []));
  const pings = repeats === null ? kept : kept.filter((p, i) => kept.findIndex((q) => q.day === p.day && q.time === p.time) === i);
  const repeating = repeat === null ? {} : { repeat };
  const asksHowOften = repeats !== null && repeat === null ? ["repeats" as const] : [];
  if (card.kind === "promise") {
    // Only what the card is really missing: the model sometimes lists a field it filled in (Tim's 4 cards on staging,
    // 2026-12-22: "needed: what" on a promise with its title), and a card that needs something can't be saved.
    const needed = new Set(card.needed.filter((field) => !(field === "what" && what !== "") && !(field === "day" && day !== null)));
    // A promise's What is a bubble's title, 40 at most, as when you type a promise (Tim, 2026-12-16).
    if (what === "" && card.what !== "") needed.add("what");
    if (!needed.has("what") && !titleFits(what)) return null;
    if (card.day !== null && day === null) needed.add("day");
    if (day === null ? !needed.has("day") : day < context.today) return null;
    if (card.friends.length > FRIENDS_MAX) return null;
    const guessed = {
      ...(day !== null && words !== null && (guessedDay || dayGuessed(words)) ? { day: words } : {}),
      ...(guessedTime && card.timeWords != null ? { time: cutWords(put(card.timeWords)) } : {}),
    };
    const marked = Object.keys(guessed).length === 0 ? {} : { guessed };
    // A time code couldn't put on your clock isn't lost: your words go in Details, which are cut to make room (from
    // /code-review), and the time row stays empty for you to fill.
    // It stays through a change to something else, until the card has a time or you say another.
    const newTimeLine = unplaced === null || details.includes(put(unplaced)) ? "" : `Time: ${cut(put(unplaced), (t) => length(t) <= TIME_LINE_MAX, whole)}`;
    const timeLine = time === null && given(card.timeWords) === null ? oldTimeLine : newTimeLine;
    const withTime = (text: string): string => [text, timeLine].filter((d) => d !== "").join("\n");
    const noted = withTime(shortened(details, (t) => fitsDetails(withTime(t)), whole));
    // A card for just you keeps the kind Nudge chose, for a friend added later; the app doesn't show it.
    return { ...withoutNames(card), what, details: noted, day, time, pings, needed: [...needed, ...asksHowOften], friendIds: ids, unknownNames: unknown, ...repeating, ...marked };
  }
  if (length(what) < 1 && card.what === "" && !card.needed.includes("what")) return null;
  // Only what the card is really missing (as for a promise, above): its words, or (below) a ping it has, aren't needed.
  // Emptied by the cut (fitted), the card asks for the words.
  const missing = card.needed.filter((field) => !(field === "what" && what !== ""));
  const asked = what === "" && card.what !== "" && !missing.includes("what") ? [...missing, "what" as const] : missing;
  // A day already past ("in December" read as Dec 1 on Dec 17), or words it can't read, is dropped: the reminder keeps
  // its pings to come.
  const happensOn = day !== null && day >= context.today ? day : null;
  // A reminder with a day and no ping ("Remind me Sunday to…", the day put in happensOn) has no ping, as one made by
  // hand: it waits in the tray on Sunday (Tim, 2026-12-22: a reminder pings only when it has a time).
  // No ping left, when the user gave one (its time read two ways, gone by, or a day that can't be read) or a day that
  // couldn't be read: the card asks when, so a time asked for is never dropped quietly (from /code-review). A time that
  // can't be read ("after lunch") is asked for beside another good ping too. With its day and nothing lost, it never
  // asks for a ping.
  const lost = card.pings.length > 0 || (given(card.happensOn) !== null && happensOn === null);
  const unread = card.pings.some((p) => given(p.timeWords) !== null && timeRead(p) === null);
  const asksWhen = unread || early || (pings.length === 0 && (lost || (happensOn === null && asked.includes("pings"))));
  const needed = [...asked.filter((field) => field !== "pings"), ...(asksWhen ? ["pings" as const] : []), ...asksHowOften];
  return { ...withoutNames(card), what, details, happensOn, pings, needed, friendId: ids[0] ?? null, unknownNames: unknown, ...repeating };
}

// Every card checked, 1 to 5 of them; null when any fails.
// The most characters of your words a guess shows in the tray's line ('A guess from "after 7"').
const GUESS_WORDS_MAX = 30;

// Your words for a guess, cut to fit the tray's line ("after work around 7 or so if…"; from /code-review).
function cutWords(words: string): string {
  const chars = Array.from(words.trim());
  return chars.length <= GUESS_WORDS_MAX ? chars.join("") : `${chars.slice(0, GUESS_WORDS_MAX - 1).join("").trimEnd()}…`;
}

// `put` puts your phone numbers and emails back; `whole` lists them, so a cut never ends inside one.
export function checkedCards(
  cards: CardForm[],
  context: Context,
  put: (text: string) => string,
  now: Date,
  whole: string[],
): Card[] | null {
  if (cards.length < 1 || cards.length > CARDS_MAX) return null;
  const beside = { ...context, cardDays: cardDays(cards, context.today) };
  const checked = cards.map((card) => checkedCard(card, beside, put, now, whole));
  return checked.every((card) => card !== null) ? (checked) : null;
}
