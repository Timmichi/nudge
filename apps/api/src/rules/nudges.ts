// Which nudges one night makes for one friend (nudge-rebuild-spec F5, F5b; specs/006-nudges "The rules"): their rhythm
// nudge and birthday nudges, held to their nudges a day, and the checks a nudge Nudge wrote must pass. Pure: plain
// values in, no database, no clock and no AI. `day` is the Nudge day the night prepares (YYYY-MM-DD, day.ts).
import { onBreakOn, stretchOf, type RhythmFriend } from "./rhythm.js";
import { countsAsKinds, type CountsAs } from "./stars.js";
import { titleFits } from "./title.js";
import { addDays, dayNumber, type NudgeType } from "./today.js";

export interface Birthday {
  month: number;
  day: number;
  year: number | null;
}

export interface NightFriend extends RhythmFriend {
  id: string;
  firstName: string;
  birthday: Birthday | null;
  birthdayNudges: boolean;
  nudgesADay: number;
}

// One of Nudge's own nudges about this friend already on the board for `day`.
export interface OnBoard {
  nudgeType: NudgeType;
  dueOn: string | null;
}

// What's been made for this friend already: whether a rhythm nudge is open (then the job makes none: what moves the
// due day re-dates that one), and every birthday key ever made, answered or not, so neither birthday nudge comes twice
// in a year.
export interface Made {
  rhythmOpen: boolean;
  birthdayKeys: ReadonlySet<string>;
}

// A nudge tonight should make. A rhythm nudge's words come from the AI or the hand-written list (fallbacks.ts);
// a birthday nudge's are fixed; a nudge from a note line (specs/015-notes, "Nudges from notes") is only ever the AI's,
// already checked, and `dated` when the line's date is tonight's day. `day` is the board it starts on.
export type Wanted =
  | { nudgeType: "rhythm"; key: string; day: string; dueOn: string }
  | { nudgeType: "birthday"; key: string; day: string; text: string; countsAs: CountsAs; onTheDay: boolean }
  | NoteWanted;
export interface NoteWanted {
  nudgeType: "just_in_time";
  key: string;
  day: string;
  lineId: string;
  dated: boolean;
  // The day the line was written.
  written: string;
}

// The week-before birthday nudge comes this many days before, or later while the birthday is still 2 or more days away (5c).
export const WEEK_BEFORE = 7;
// "Nudges about Noah a day": 1 up to this (3a).
export const MAX_NUDGES_A_DAY = 3;

// At most 3 nudges from notes a morning, across all friends (specs/015-notes, decision 5).
export const NOTES_A_MORNING = 3;

// A note nudge's key: one line brings one nudge per friend, for its date or undated, ever.
export const noteKey = (friendId: string, lineId: string, on: string | null): string => `note:${friendId}:${lineId}:${on ?? "undated"}`;

const pad = (n: number): string => String(n).padStart(2, "0");
const isLeap = (year: number): boolean => (year % 4 === 0 && year % 100 !== 0) || year % 400 === 0;

// Their birthday in `year`; Feb 29 falls on Feb 28 in other years.
export function birthdayIn(birthday: Birthday, year: number): string {
  const day = birthday.month === 2 && birthday.day === 29 && !isLeap(year) ? 28 : birthday.day;
  return `${String(year)}-${pad(birthday.month)}-${pad(day)}`;
}

// The next birthday on or after `day`.
export function nextBirthday(birthday: Birthday, day: string): string {
  const year = Number(day.slice(0, 4));
  const thisYear = birthdayIn(birthday, year);
  return thisYear >= day ? thisYear : birthdayIn(birthday, year + 1);
}

type BirthdayWanted = Extract<Wanted, { nudgeType: "birthday" }>;

// The birthday nudges whose night this is. On the day: "Text happy birthday". The week before: "Plan something
// special", made on the night 7 days before, or on a later night if it wasn't made then (a birthday or a friend added
// late, a break, the setting full) while the birthday is still 2 or more days away (5c).
export function birthdayNudges(
  friend: Pick<NightFriend, "id" | "birthday" | "birthdayNudges">,
  day: string,
  keys: ReadonlySet<string>,
): BirthdayWanted[] {
  if (friend.birthday === null || !friend.birthdayNudges) return [];
  const birthday = nextBirthday(friend.birthday, day);
  const key = `birthday:${friend.id}:${birthday.slice(0, 4)}`;
  if (birthday === day && !keys.has(`${key}:day`)) {
    return [{ nudgeType: "birthday", key: `${key}:day`, day, text: "Text happy birthday", countsAs: "text", onTheDay: true }];
  }
  const away = dayNumber(birthday) - dayNumber(day);
  if (day >= addDays(birthday, -WEEK_BEFORE) && away >= 2 && !keys.has(`${key}:before`)) {
    // Nothing reaches them yet, so by the pick order it counts as Think of them.
    const before = { key: `${key}:before`, text: "Plan something special", countsAs: "think_of_them" as const };
    return [{ nudgeType: "birthday", day, onTheDay: false, ...before }];
  }
  return [];
}

// A birthday nudge still to come, or already on Today (its day is then today).
export interface BirthdayNudgeToCome {
  day: string;
  onTheDay: boolean;
  onToday: boolean;
}

// The nudges still to come for this friend's next birthday, by the night's own rules (birthdayNudges), soonest first, for
// the chat to say before it offers a reminder (specs/010-nudge-agent, "Say what Nudge already does, then ask"). `made`
// are the birthday nudges ever made for them, `openOn` the day of one still open (null once answered); `madeFor` is the
// last day whose nudges are made. One already made shows on its own day only (rules/today.ts isOnBoard). A break holds
// back one not made yet to the day it ends, and past the birthday it never comes. One held back a night by nudges a day
// isn't foreseen.
export function birthdayNudgesToCome(
  friend: Pick<NightFriend, "id" | "birthday" | "birthdayNudges" | "breakStartedOn" | "breakUntil">,
  today: string,
  madeFor: string | null,
  made: { key: string; openOn: string | null }[],
): BirthdayNudgeToCome[] {
  if (friend.birthday === null || !friend.birthdayNudges) return [];
  const birthday = nextBirthday(friend.birthday, today);
  const latest = (a: string, b: string): string => (a > b ? a : b);
  const toCome: BirthdayNudgeToCome[] = [];
  for (const { key, openOn } of made) {
    if (openOn === null || openOn < today || onBreakOn(friend, openOn)) continue;
    if (!key.startsWith(`birthday:${friend.id}:${birthday.slice(0, 4)}:`)) continue;
    toCome.push({ day: openOn, onTheDay: key.endsWith(":day"), onToday: openOn === today });
  }
  const keys = new Set(made.map((m) => m.key));
  const nextNight = madeFor === null ? today : latest(today, addDays(madeFor, 1));
  for (let day = latest(nextNight, addDays(birthday, -WEEK_BEFORE)); day <= birthday; day = addDays(day, 1)) {
    if (onBreakOn(friend, day)) continue;
    for (const { key, onTheDay } of birthdayNudges(friend, day, keys)) {
      keys.add(key);
      toCome.push({ day, onTheDay, onToday: false });
    }
  }
  return toCome.sort((a, b) => (a.day === b.day ? Number(a.onTheDay) - Number(b.onTheDay) : a.day < b.day ? -1 : 1));
}

// Their rhythm nudge, once the stretch's shows-from day has come, unless one is open already. It starts on tonight's day, which is its shows-from day unless it
// waited (nudges a day, a friend added already due), so it's never dated on a board it wasn't on.
function rhythmNudge(friend: NightFriend, day: string, rhythmOpen: boolean): Wanted[] {
  const stretch = stretchOf(friend, day);
  if (stretch === null || stretch.showsFrom > day || rhythmOpen) return [];
  return [{ nudgeType: "rhythm", key: `rhythm:${friend.id}`, day, dueOn: stretch.dueOn }];
}

// Whether a friend's nudge of this type is off every board on `day`: a break hides all their nudges (specs/003-friends),
// and birthday nudges switched off hide their birthday nudges (specs/006-nudges 5e). Hidden, it stays open and needs no
// answer, so it never stops a day clearing; it's back when the break ends or the switch is on again.
export const nudgeHidden = (
  friend: { breakStartedOn: string | null; breakUntil: string | null; birthdayNudges: boolean },
  nudgeType: NudgeType | null,
  day: string,
): boolean => onBreakOn(friend, day) || (nudgeType === "birthday" && !friend.birthdayNudges);

const isDue = (dueOn: string | null, day: string): boolean => dueOn !== null && dueOn <= day;

// The order when there are more than the setting allows: what's dated today (a note's date, then a birthday's own
// nudge), then the birthday's week-before one, then a note's undated nudge, then the rhythm nudge (specs/015-notes,
// "Caps").
function rankOf(wanted: Wanted): number {
  if (wanted.nudgeType === "just_in_time") return wanted.dated ? 0 : 3;
  if (wanted.nudgeType === "birthday") return wanted.onTheDay ? 1 : 2;
  return 4;
}

// What tonight makes for one friend: nothing during a break. Nudges a day counts Nudge's own nudges about them on the
// board, except a rhythm nudge that's due or overdue, which always gets through. A birthday's own nudge always comes
// too, since it only means anything that day. `notes` are the note nudges written for them tonight, in the order
// given. The rest wait for a later night.
export function nudgesFor(friend: NightFriend, day: string, made: Made, onBoard: OnBoard[], notes: NoteWanted[] = []): Wanted[] {
  if (onBreakOn(friend, day)) return [];
  const wanted = [...notes, ...birthdayNudges(friend, day, made.birthdayKeys), ...rhythmNudge(friend, day, made.rhythmOpen)].sort(
    (a, b) => rankOf(a) - rankOf(b),
  );
  let room = friend.nudgesADay - onBoard.filter((n) => !(n.nudgeType === "rhythm" && isDue(n.dueOn, day))).length;
  const tonight: Wanted[] = [];
  for (const w of wanted) {
    const free = w.nudgeType === "rhythm" && isDue(w.dueOn, day);
    const always = w.nudgeType === "birthday" && w.onTheDay;
    if (free || always || room > 0) {
      tonight.push(w);
      if (!free) room -= 1;
    }
  }
  return tonight;
}

export interface NightInput {
  friend: NightFriend;
  made: Made;
  onBoard: OnBoard[];
  notes: NoteWanted[];
}

// What tonight makes for each friend, in the order given, with at most NOTES_A_MORNING note nudges in all: those dated
// today first, then the line written earliest, then the friend's first name, then the friend's id, so the same ones win
// whatever order the friends come in. A friend whose note nudge loses out is asked again without it, so the room it
// would have taken can go to their other nudges.
export function nightNudges(friends: NightInput[], day: string): Wanted[][] {
  const first = friends.map((f) => nudgesFor(f.friend, day, f.made, f.onBoard, f.notes));
  const notes = first.flat().filter((w): w is NoteWanted => w.nudgeType === "just_in_time");
  const owner = new Map(friends.flatMap((f) => f.notes.map((n) => [n.key, f.friend] as const)));
  const same = (a: string, b: string): number => (a < b ? -1 : a > b ? 1 : 0);
  const byPriority = (a: NoteWanted, b: NoteWanted): number =>
    Number(b.dated) - Number(a.dated) ||
    same(a.written, b.written) ||
    same(owner.get(a.key)?.firstName ?? "", owner.get(b.key)?.firstName ?? "") ||
    same(owner.get(a.key)?.id ?? "", owner.get(b.key)?.id ?? "") ||
    same(a.key, b.key);
  const kept = new Set(notes.toSorted(byPriority).slice(0, NOTES_A_MORNING).map((w) => w.key));
  return friends.map((f, i) =>
    notes.length <= NOTES_A_MORNING ? (first[i] ?? []) : nudgesFor(f.friend, day, f.made, f.onBoard, f.notes.filter((n) => kept.has(n.key))),
  );
}

export interface Written {
  text: string;
  details: string;
  countsAs: string;
}

const DETAILS_MAX_CODE_POINTS = 2000;

// A nudge the AI wrote, as it may reach a bubble, or null when it breaks a rule. The same limits the API puts on a
// title and details (modules/promises/routes.ts: no NUL, which Postgres can't store; a title trimmed, in NFC, 1 to
// 40 characters), plus a title on one line (no control characters or line separators) and one of the seven kinds.
export function checkWritten(written: Written): (Written & { countsAs: CountsAs }) | null {
  const text = written.text.trim().normalize("NFC");
  const details = written.details.trim();
  const kind = countsAsKinds.find((k) => k === written.countsAs);
  if (!titleFits(text) || /[\p{Cc}\u2028\u2029]/u.test(text) || kind === undefined) return null;
  if (details.includes("\u0000") || Array.from(details).length > DETAILS_MAX_CODE_POINTS) return null;
  return { text, details, countsAs: kind };
}

// The first of the AI's answers that passes the checks; the others are thrown away (6a).
export const firstPassing = (answers: Written[]): (Written & { countsAs: CountsAs }) | null =>
  answers.map(checkWritten).find((w) => w !== null) ?? null;

// A quote as it's compared: the same letters (NFC), any case, curly quotes as straight ones, runs of spaces as one.
const asQuoted = (text: string): string =>
  text.normalize("NFC").replace(/[‘’]/g, "'").replace(/[“”]/g, '"').replace(/\s+/gu, " ").trim().toLowerCase();

// The quote check on a nudge from a note (specs/015-notes, "Code checks the rest"): the words the AI says it relied on
// are in the line, at least 3 letters of them.
export function quoteIn(line: string, quote: string): boolean {
  const words = asQuoted(quote);
  return (words.match(/\p{L}/gu) ?? []).length >= 3 && asQuoted(line).includes(words);
}
