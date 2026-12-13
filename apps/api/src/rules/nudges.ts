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
// a birthday nudge's are fixed. `day` is the board it starts on.
export type Wanted =
  | { nudgeType: "rhythm"; key: string; day: string; dueOn: string }
  | { nudgeType: "birthday"; key: string; day: string; text: string; countsAs: CountsAs; onTheDay: boolean };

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

// The birthday nudges whose night this is. On the day: "Text happy birthday". The week before: "Plan something
// special", made on the night 7 days before, or on a later night if it wasn't made then (a birthday or a friend added
// late, a break, the setting full) while the birthday is still 2 or more days away (5c).
export function birthdayNudges(
  friend: Pick<NightFriend, "id" | "birthday" | "birthdayNudges">,
  day: string,
  keys: ReadonlySet<string>,
): Wanted[] {
  if (friend.birthday === null || !friend.birthdayNudges) return [];
  const birthday = nextBirthday(friend.birthday, day);
  const key = `birthday:${friend.id}:${birthday.slice(0, 4)}`;
  if (birthday === day && !keys.has(`${key}:day`)) {
    return [{ nudgeType: "birthday", key: `${key}:day`, day, text: "Text happy birthday", countsAs: "text", onTheDay: true }];
  }
  const away = dayNumber(birthday) - dayNumber(day);
  if (day >= addDays(birthday, -7) && away >= 2 && !keys.has(`${key}:before`)) {
    // Nothing reaches them yet, so by the pick order it counts as Think of them.
    const before = { key: `${key}:before`, text: "Plan something special", countsAs: "think_of_them" as const };
    return [{ nudgeType: "birthday", day, onTheDay: false, ...before }];
  }
  return [];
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

// The order when there are more than the setting allows: the one dated today (a birthday's own nudge), then the
// birthday's week-before one, then the rhythm nudge.
const rankOf = (wanted: Wanted): number => (wanted.nudgeType === "rhythm" ? 2 : wanted.onTheDay ? 0 : 1);

// What tonight makes for one friend: nothing during a break. Nudges a day counts Nudge's own nudges about them on the
// board, except a rhythm nudge that's due or overdue, which always gets through. A birthday's own nudge always comes
// too, since it only means anything that day. The rest wait for a later night.
export function nudgesFor(friend: NightFriend, day: string, made: Made, onBoard: OnBoard[]): Wanted[] {
  if (onBreakOn(friend, day)) return [];
  const wanted = [...birthdayNudges(friend, day, made.birthdayKeys), ...rhythmNudge(friend, day, made.rhythmOpen)].sort(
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
