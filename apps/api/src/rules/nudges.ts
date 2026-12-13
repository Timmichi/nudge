// Which nudges one night makes for one friend (nudge-rebuild-spec F5, F5b; specs/006-nudges "The rules"): their rhythm
// nudge and birthday nudges, held to their nudges a day, and the checks a nudge Nudge wrote must pass. Pure: plain
// values in, no database, no clock and no AI. `day` is the Nudge day the night prepares (YYYY-MM-DD, day.ts).
import { onBreakOn, stretchOf, type RhythmFriend } from "./rhythm.js";
import { countsAsKinds, type CountsAs } from "./stars.js";
import { titleFits } from "./title.js";
import { addDays, dayNumber } from "./today.js";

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
  nudgeType: "rhythm" | "just_in_time" | "birthday";
  dueOn: string | null;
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
function nextBirthday(birthday: Birthday, day: string): string {
  const year = Number(day.slice(0, 4));
  const thisYear = birthdayIn(birthday, year);
  return thisYear >= day ? thisYear : birthdayIn(birthday, year + 1);
}

// The birthday nudges whose night this is. On the day: "Text happy birthday". The week before: "Plan something
// special", made on the night 7 days before, or on a later night if it wasn't made then (a birthday or a friend added
// late, a break, the setting full) while the birthday is still 2 or more days away (5c). `keys` holds every
// birthday key already made, answered or not, so neither ever comes twice in a year.
function birthdayNudges(friend: NightFriend, day: string, keys: ReadonlySet<string>): Wanted[] {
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

// Their rhythm nudge, once the stretch's shows-from day has come, unless one is open already (`keys` holds the open
// rhythm keys; the job re-dates that one instead). It starts on its shows-from day and is due on the due day.
function rhythmNudge(friend: NightFriend, day: string, keys: ReadonlySet<string>): Wanted[] {
  const stretch = stretchOf(friend, day);
  const key = `rhythm:${friend.id}`;
  if (stretch === null || stretch.showsFrom > day || keys.has(key)) return [];
  return [{ nudgeType: "rhythm", key, day: stretch.showsFrom, dueOn: stretch.dueOn }];
}

const isDue = (dueOn: string | null, day: string): boolean => dueOn !== null && dueOn <= day;

// The order when there are more than the setting allows: the one dated today (a birthday's own nudge), then the
// birthday's week-before one, then the rhythm nudge.
const rankOf = (wanted: Wanted): number => (wanted.nudgeType === "rhythm" ? 2 : wanted.onTheDay ? 0 : 1);

// What tonight makes for one friend: nothing during a break. Nudges a day counts Nudge's own nudges about them on the
// board, except a rhythm nudge that's due or overdue, which always gets through. A birthday's own nudge always comes
// too, since it only means anything that day. The rest wait for a later night.
export function nudgesFor(friend: NightFriend, day: string, keys: ReadonlySet<string>, onBoard: OnBoard[]): Wanted[] {
  if (onBreakOn(friend, day)) return [];
  const wanted = [...birthdayNudges(friend, day, keys), ...rhythmNudge(friend, day, keys)].sort(
    (a, b) => rankOf(a) - rankOf(b),
  );
  let room = friend.nudgesADay - onBoard.filter((n) => !(n.nudgeType === "rhythm" && isDue(n.dueOn, day))).length;
  const made: Wanted[] = [];
  for (const w of wanted) {
    const free = w.nudgeType === "rhythm" && isDue(w.dueOn, day);
    const always = w.nudgeType === "birthday" && w.onTheDay;
    if (free || always || room > 0) {
      made.push(w);
      if (!free) room -= 1;
    }
  }
  return made;
}

export interface Written {
  text: string;
  details: string;
  countsAs: string;
}

const DETAILS_MAX_CODE_POINTS = 2000;

// A nudge the AI wrote, as it may reach a bubble, or null when it breaks a rule: a title of 1 to 40 characters on one
// line, details within the bubble's limit, and one of the seven kinds.
export function checkWritten(written: Written): (Written & { countsAs: CountsAs }) | null {
  const text = written.text.trim();
  const details = written.details.trim();
  const kind = countsAsKinds.find((k) => k === written.countsAs);
  if (!titleFits(text) || /[\r\n]/.test(text) || kind === undefined) return null;
  if (Array.from(details).length > DETAILS_MAX_CODE_POINTS) return null;
  return { text, details, countsAs: kind };
}

// The first of the AI's answers that passes the checks; the others are thrown away (6a).
export const firstPassing = (answers: Written[]): (Written & { countsAs: CountsAs }) | null =>
  answers.map(checkWritten).find((w) => w !== null) ?? null;
