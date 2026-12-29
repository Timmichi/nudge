// What's saved on a friend's page, as the chat is sent it (specs/010-nudge-agent, "What may go to Claude"): their birthday
// and the nudges Nudge will send for it, pronouns, a break and nudges a day. Every day and age is worked out here, so
// Claude never works one out.
import { nextBirthday, type Birthday, type BirthdayNudgeToCome } from "../../rules/nudges.js";
import { dayNumber } from "../../rules/today.js";
import type { NextRhythmNudge } from "../../rules/rhythm.js";
import { dateOf } from "../../rules/words.js";
import type { Pronouns } from "../friends/friends.js";

export interface FriendProfile {
  birthday: Birthday | null;
  // The switch, and the nudges still to come for their next birthday (birthdayNudgesToCome).
  birthdayNudges: boolean;
  toCome: BirthdayNudgeToCome[];
  nudgesADay: number;
  pronouns: Pronouns | null;
  // null when you're not on one; until null is "Until I'm ready".
  onBreak: { until: string | null } | null;
  // When their next rhythm nudge comes (rules/rhythm.ts).
  rhythmNudge: NextRhythmNudge;
}

const PRONOUNS: Record<Pronouns, string> = { she: "she/her", he: "he/him", they: "they/them" };

const untilWords = (until: string | null): string => (until === null ? "until you're ready" : `until ${dateOf(until)}`);

// The nudges for their next birthday, as words to go after "You'll get", or why none come.
function nudgesWords(name: string, { birthdayNudges, toCome, onBreak }: FriendProfile, birthday: string | null): string {
  if (!birthdayNudges) return `none: birthday nudges are off for ${name}`;
  if (toCome.length === 0 && onBreak !== null) return `none: you're on a break from ${name} ${untilWords(onBreak.until)}`;
  if (birthday === null) return "a week before and on the day, once the birthday is saved";
  if (toCome.length === 0) return "none left for this birthday";
  const when = ({ day, onTheDay, onToday }: BirthdayNudgeToCome): string => {
    if (onToday) return "already on Today";
    if (onTheDay) return `on the day, ${dateOf(day)}`;
    const days = dayNumber(birthday) - dayNumber(day);
    const early = days === 7 ? "a week" : days === 1 ? "a day" : `${String(days)} days`;
    return `on ${dateOf(day)}, ${early} before ${name}'s birthday`;
  };
  return toCome.map((nudge, i) => `${i === 0 ? "a nudge" : "another"} ${when(nudge)}`).join(", and ");
}

// Their next rhythm nudge, as words to go after "Noah's next rhythm nudge is", or why none comes.
function rhythmWords(name: string, { rhythmNudge, onBreak }: FriendProfile, today: string): string {
  if ("on" in rhythmNudge) return rhythmNudge.on !== today ? `on ${dateOf(rhythmNudge.on)}` : rhythmNudge.made ? "already on Today" : "today";
  if ("coveredBy" in rhythmNudge) return `none for now: the promise on ${dateOf(rhythmNudge.coveredBy)} covers it`;
  if (rhythmNudge.none === "behind another") return `none for now: ${name} is due, and another bubble for ${name} on Today comes first`;
  return rhythmNudge.none === "break" ? `none: you're on a break from ${name} ${untilWords(onBreak?.until ?? null)}` : `none: no rhythm is set for ${name}`;
}

// `name`: the friend's name as sent, with no number or email in it. A field with nothing saved is left out, but the
// birthday, which Nudge says isn't saved yet, and the pronouns: left out, the chat guessed he or she from the name.
export function profileSent(name: string, profile: FriendProfile, today: string) {
  const { birthday, pronouns, onBreak, nudgesADay } = profile;
  const next = birthday === null ? null : nextBirthday(birthday, today);
  const born = birthday?.year ?? null;
  return {
    birthday: next === null ? "none saved" : `${dateOf(next)} (${next})`,
    ...(next === null || born === null ? {} : { born, turns: Number(next.slice(0, 4)) - born }),
    birthdayNudges: nudgesWords(name, profile, next),
    rhythmNudge: rhythmWords(name, profile, today),
    pronouns: pronouns === null ? `none saved: say "${name}" or "they", unless the user or a note says he or she` : PRONOUNS[pronouns],
    ...(onBreak === null ? {} : { break: untilWords(onBreak.until) }),
    nudgesADay,
  };
}
