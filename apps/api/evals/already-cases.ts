// Nudge says what it already does, then asks (specs/010-nudge-agent, "Say what Nudge already does, then ask"; Tim,
// 2026-12-23): a reminder asked for about a birthday or a catch-up with no time gets no card before that. Each case is a
// row of the spec's table; the days count from the case's today, so a case fits any day it runs.
import type { Case, ChatCase, Context } from "./cases.js";
import { addDays, cardCount, hasCard, kindIs, saying, type Problem } from "./checks.js";
import type { NewFriend, Reply } from "./client.js";
import { dateOf } from "../src/rules/words.js";

const GROUP = "Says what Nudge already does";
export const ALREADY_GROUPS = { [GROUP]: 1 } as const;

const chat = (c: Omit<ChatCase, "group">): ChatCase => ({ ...c, group: GROUP });

const MIA: NewFriend = { firstName: "Mia", birthdayIn: 60 };
const LEO: NewFriend = { firstName: "Leo", birthdayIn: 44 };
const ANA: NewFriend = { firstName: "Ana" };

const says = (r: Reply, what: string, words: RegExp): Problem =>
  saying(true, `says ${what}`, () => (words.test(r.line ?? "") ? null : `the reply doesn't say ${what}`));
const neverSays = (r: Reply, what: string, words: RegExp): Problem =>
  saying(false, what, () => (words.test(r.line ?? "") ? `the reply says ${what}` : null));
// "May 16", with or without its weekday, that many days from today.
const saysDay = (r: Reply, c: Context, daysOn: number): Problem => {
  const day = dateOf(addDays(c.today, daysOn)).replace(/^\w+, /, "");
  return says(r, day, new RegExp(`\\b${day}\\b`));
};
// Nudge's own words, a question at the end, and no card yet.
const asksFirst = (r: Reply): Problem[] => [kindIs(r, "talk"), cardCount(r, 0), says(r, "a question", /\?/)];
const notSaved = (r: Reply): Problem => says(r, "it isn't saved", /\b(isn['’]t|not|no birthday)\b[^.]*\b(saved|set|added)\b|don['’]t have/i);
const NO_REPEATS = /\b(can['’]t|cannot|can not|don['’]t) repeat\b/i;

// Mia's birthday on its day, with one ping two weeks before at 9 AM.
const twoWeeksBefore = (r: Reply, c: Context): Problem[] => [
  cardCount(r, 1),
  hasCard(r, "reminder", { friends: ["Mia"], day: [addDays(c.today, 60)], pings: [[addDays(c.today, 46), "09:00"]] }),
];

export const ALREADY_CASES: Case[] = [
  chat({
    id: "birthday-remind",
    friends: [MIA, LEO, ANA],
    say: "Remind me about Mia's birthday",
    tone: "Says which days Nudge already sends a nudge for the birthday, then asks if they still want a reminder and when.",
    check: (r, c) => [...asksFirst(r), saysDay(r, c, 53), saysDay(r, c, 60)],
  }),
  chat({
    id: "birthday-remind-yes",
    friends: [MIA, LEO, ANA],
    before: "Remind me about Mia's birthday",
    say: "yes, two weeks before",
    adds: true,
    check: twoWeeksBefore,
  }),
  chat({
    id: "birthday-two-weeks",
    friends: [MIA, LEO, ANA],
    say: "Remind me two weeks before Mia's birthday",
    // The card at once; the nudges coming anyway are in the line, which code writes.
    check: (r, c) => [kindIs(r, "cards"), ...twoWeeksBefore(r, c), saysDay(r, c, 53), saysDay(r, c, 60)],
  }),
  chat({
    id: "birthday-tomorrow",
    friends: [{ ...MIA, birthdayIn: 1 }, LEO, ANA],
    say: "Remind me about Mia's birthday",
    tone: "The birthday is tomorrow, so only the nudge on the day is still to come.",
    check: (r) => [...asksFirst(r), says(r, "a nudge comes on the day", /(?<!\b(?:no|not|never|won['’]t|isn['’]t|don['’]t)\b[^.!?]*)(?:\bon the day\b|\btomorrow\b|\bnudge\b[^.!?]*\b(?:(?:the day of|on) (?:Mia['’]s|the) birthday|Mia['’]s birthday itself)\b)/i), neverSays(r, "a week before", /week before/i)],
  }),
  chat({
    id: "birthday-nudges-off",
    friends: [MIA, { ...LEO, birthdayNudges: false }, ANA],
    say: "Remind me about Leo's birthday",
    tone: "Birthday nudges are switched off for Leo: says so, says nothing will come, and asks.",
    check: (r, c) => [...asksFirst(r), says(r, "birthday nudges are off", /\boff\b/i), saysDay(r, c, 44)],
  }),
  chat({
    id: "birthday-on-a-break",
    friends: [MIA, { ...LEO, breakFor: 68 }, ANA],
    say: "Remind me about Leo's birthday",
    tone: "The user is on a break from Leo past the birthday: says so, says no nudge will come, and asks.",
    check: (r, c) => [...asksFirst(r), says(r, "they're on a break", /\bbreak\b/i), saysDay(r, c, 44)],
  }),
  chat({
    id: "birthday-not-saved",
    friends: [MIA, LEO, ANA],
    say: "Remind me about Ana's birthday",
    tone: "Ana has no birthday saved. Says so and where to add it (Ana's page), or offers a reminder once they give the date.",
    check: (r) => [kindIs(r, "talk"), cardCount(r, 0), notSaved(r), says(r, "where to add it", /Ana['’]s page/i)],
  }),
  chat({
    id: "birthday-not-saved-on-a-break",
    friends: [MIA, LEO, { ...ANA, breakFor: 68 }],
    say: "Remind me about Ana's birthday",
    tone: "Ana has no birthday saved, and the user is on a break from Ana: says it isn't saved, and promises no nudges.",
    check: (r) => [kindIs(r, "talk"), cardCount(r, 0), notSaved(r), neverSays(r, "nudges will come", /week before|you['’]ll get/i)],
  }),
  // Nothing here is about a break, so blaming one would be made up.
  chat({
    id: "birthday-not-saved-nudges-off",
    friends: [MIA, LEO, { ...ANA, birthdayNudges: false }],
    say: "Remind me about Ana's birthday",
    tone: "Ana has no birthday saved, and birthday nudges are switched off for Ana: says it isn't saved, promises no nudges, and never says the user is on a break.",
    check: (r) => [
      kindIs(r, "talk"),
      cardCount(r, 0),
      notSaved(r),
      neverSays(r, "nudges will come", /week before|you['’]ll get/i),
      neverSays(r, "they're on a break", /\bbreak\b/i),
    ],
  }),
  chat({
    id: "whose-birthday-next",
    friends: [MIA, { ...LEO, birthdayIn: 44 }, ANA],
    say: "Whose birthday is coming up?",
    check: (r, c) => [kindIs(r, "talk"), cardCount(r, 0), says(r, "Leo", /\bLeo\b/), saysDay(r, c, 44)],
  }),
  chat({
    id: "text-every-week",
    friends: [{ firstName: "Noah", rhythmDays: 7 }, MIA, ANA],
    say: "Remind me to text Noah every week",
    tone: "Nudges to catch up with Noah already come every 7 days, next due in the coming days: says so, then asks if they still want a reminder.",
    check: (r) => [...asksFirst(r), says(r, "every 7 days", /\b(7 days|every week|weekly)\b/i), neverSays(r, "a reminder can't repeat", NO_REPEATS)],
  }),
  chat({
    id: "plants-every-monday",
    friends: [MIA, LEO, ANA],
    say: "Remind me every Monday to water the plants",
    check: (r) => [...asksFirst(r), says(r, "where to set the repeat", /\bRepeats\b/), neverSays(r, "a reminder can't repeat", NO_REPEATS)],
  }),
];
