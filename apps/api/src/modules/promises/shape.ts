import { z } from "zod";
import { partsOfDay } from "../../rules/part-of-day.js";
import { bonusOnOffer, BONUS_STARS, keptYourWord, memberStates, type PromiseFacts } from "../../rules/promises.js";
import { sentenceOf, type Sentences } from "../../rules/sentences.js";
import { award, countsAsKinds, earlierFor, starsFor, type Stars } from "../../rules/stars.js";
import { titleFits } from "../../rules/title.js";
import { wordsOf, type Now } from "../../rules/words.js";
import { factsOf, type YourBubble } from "./read.js";
import type { Stored } from "./star-events.js";
import { ReminderShape, repeatOfOne, RepeatOfOne } from "../reminders/shape.js";

// One of your friends on a bubble ("Sam", or "Sam K." next to another Sam), with their own answer and the local date
// it was done ("I went anyway" too). contactId is left out when they have none.
export const FriendOnShape = z.object({
  id: z.string(),
  shortName: z.string(),
  contactId: z.string().optional(),
  state: z.enum(memberStates),
  doneOn: z.string().nullable(),
});

// A bubble as every route answers it (specs/005-promises, "A promise reads"): F3's bubble plus the promise's own
// fields and everyone on it. One shared "Bubble" in openapi.json for the promise routes (Today adds F3's `friend`).
export const BubbleShape = z
  .object({
    id: z.string(),
    // caught_up: "We caught up", made already done.
    kind: z.enum(["nudge", "promise", "caught_up"]),
    nudgeType: z.enum(["rhythm", "just_in_time", "birthday"]).nullable(),
    // 1 to 40 characters as a person counts them (PR #127).
    text: z.string().refine(titleFits),
    // The line lists show (docs/copy.md, "Names in sentences"): "Text Jeun", "Hotpot with Ingrid, Jeun & Noah", naming
    // those still on it (everyone, once nobody is); shortSentence fits one line ("Hotpot with Ingrid +2"). Always
    // sent, but optional here so the app's existing fixtures keep decoding.
    sentence: z.string().optional(),
    shortSentence: z.string().optional(),
    details: z.string(),
    countsAs: z.enum(countsAsKinds),
    // What it's worth per friend, before Kept your word. On Today, what it would still add
    // if done now (F7): the most any one friend on it would, after what was already done for them today, the
    // week's 400 left out; 0 when it would add nothing.
    stars: z.int(),
    day: z.string().nullable(),
    time: z.string().nullable(),
    // A promise's part of the day, when it has one instead of a time (never both). Always sent, but optional here so the
    // app's existing fixtures keep decoding.
    partOfDay: z.enum(partsOfDay).nullable().optional(),
    // Open while anyone's answer on it is open, then done, missed, cancelled, friend_cancelled (rules bubbleState).
    state: z.enum(memberStates),
    // The words on the bubble, made here in your time zone: "Promise · 6 PM", "Promise · Evening", "Rhythm · due Fri".
    label: z.string(),
    line: z.string().nullable(),
    // Help and Meet up only.
    place: z.string().nullable(),
    // A promise's day as first set; null for a nudge.
    firstDay: z.string().nullable(),
    // Keeping it on its day would still earn the Kept your word bonus, of bonusStars per friend (on Today, what it would
    // still add, as stars); 0 on a nudge. Done early it earns it too, but not on the day it was made; once it's done, the
    // done answer says what it earned.
    keptYourWord: z.boolean(),
    bonusStars: z.int(),
    // The broken or friend-cancelled promise this one makes up for (Pick a new day), or null.
    makesUpForBubbleId: z.string().nullable(),
    // Everyone it's for or with, in the order they were put on it.
    friends: z.array(FriendOnShape),
    // A promise's reminder, for the bell and the Remind me row (specs/012-reminders): on, and its pings. null on a
    // nudge, and on a promise made before reminders (its row starts off).
    reminder: ReminderShape.nullable(),
    // The repeat it is one date of (specs/016-repeats); left out when it doesn't repeat.
    repeat: RepeatOfOne,
  })
  .meta({ id: "Bubble" });
export type BubbleAnswer = z.infer<typeof BubbleShape>;

// What doing it now would add (specs/008-stars-streak "The rules"): each friend's row is paid as a keep would pay it,
// from what's in today's ledger but this bubble's own rows, with the week left out; the most any one of them adds. A
// Kept your word it can't earn if done now is still in the answer (bonusStars is its value), but not in "the most".
function liveStars(bubble: YourBubble, facts: PromiseFacts, today: string, parts: Stored[]): Stars {
  const others = parts.filter((p) => p.bubbleId !== bubble.id);
  let most: Stars = { kind: 0, keptYourWord: 0 };
  let mostAdded = -1;
  // Still open, only the rows still to do: a part already kept adds nothing more.
  const rows = bubble.state === "open" ? bubble.rows.filter((r) => r.state === "open") : bubble.rows;
  const worth = { kind: starsFor(bubble.countsAs), keptYourWord: bubble.firstDay === null ? 0 : BONUS_STARS };
  for (const row of rows) {
    const { paid } = award(worth, { ...earlierFor(row.friend?.id ?? null, today, others), weekSoFar: 0 });
    const added = paid.kind + (keptYourWord(facts, { ...row, doneOn: row.doneOn ?? today }) ? paid.keptYourWord : 0);
    if (added > mostAdded) [most, mostAdded] = [paid, added];
  }
  return most;
}

// A bubble's line (docs/copy.md, "Names in sentences"): its words with those still on it, or everyone once nobody is.
export function bubbleSentences(bubble: YourBubble): Sentences {
  const open = bubble.rows.filter((r) => r.state === "open" && r.friend !== null);
  const named = (open.length > 0 ? open : bubble.rows).flatMap((r) => (r.friend === null ? [] : [r.friend.shortName]));
  return sentenceOf(bubble.text, named, bubble.countsAs);
}

// A bubble as every route answers it. With `today` (Today's own answer: the ledger's rows for today), its stars are
// what it would still add now.
export function present(bubble: YourBubble, now: Now, today?: Stored[]): BubbleAnswer {
  const { id, kind, nudgeType, text, details, countsAs, day, time, partOfDay, state, place, firstDay, makesUpForBubbleId, reminder } = bubble;
  const facts = factsOf(bubble);
  const live = today === undefined ? null : liveStars(bubble, facts, now.date, today);
  return {
    id,
    kind,
    nudgeType,
    text,
    ...bubbleSentences(bubble),
    details,
    countsAs,
    stars: live?.kind ?? starsFor(countsAs),
    day,
    time,
    partOfDay,
    state,
    ...wordsOf(bubble, now),
    place,
    firstDay,
    keptYourWord: bubble.rows.some((row) => row.state === "open" && bonusOnOffer(facts, row, day, now.date)),
    bonusStars: live?.keptYourWord ?? (firstDay === null ? 0 : BONUS_STARS),
    makesUpForBubbleId,
    friends: bubble.rows.flatMap(({ friend, state: answer, doneOn }) => {
      if (friend === null) return [];
      const { id: friendId, shortName, contactId } = friend;
      return [{ id: friendId, shortName, ...(contactId === null ? {} : { contactId }), state: answer, doneOn }];
    }),
    reminder,
    ...repeatOfOne(bubble.regular),
  };
}
