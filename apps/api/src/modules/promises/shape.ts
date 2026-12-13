import { z } from "zod";
import { bonusOnOffer, bonusStars, memberStates } from "../../rules/promises.js";
import { countsAsKinds, starsFor } from "../../rules/stars.js";
import { titleFits } from "../../rules/title.js";
import { wordsOf, type Now } from "../../rules/words.js";
import { factsOf, type YourBubble } from "./read.js";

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
    details: z.string(),
    countsAs: z.enum(countsAsKinds),
    // What it's worth per friend (a promise to yourself: 10), before Kept your word.
    stars: z.int(),
    day: z.string().nullable(),
    time: z.string().nullable(),
    // Open while anyone's answer on it is open, then done, missed, cancelled, friend_cancelled (rules bubbleState).
    state: z.enum(memberStates),
    // The words on the bubble, made here in your time zone: "Promise · 6 PM", "Rhythm · due Fri".
    label: z.string(),
    line: z.string().nullable(),
    // Help and Meet up only.
    place: z.string().nullable(),
    // A promise's day as first set; null for a nudge.
    firstDay: z.string().nullable(),
    // Keeping it now would still earn the Kept your word bonus (once it's done, the done answer says what it earned),
    // of bonusStars per friend; 0 on a nudge.
    keptYourWord: z.boolean(),
    bonusStars: z.int(),
    // The broken or friend-cancelled promise this one makes up for (Pick a new day), or null.
    makesUpForBubbleId: z.string().nullable(),
    // Everyone it's for or with, in the order they were put on it; [] for a promise to yourself.
    friends: z.array(FriendOnShape),
  })
  .meta({ id: "Bubble" });
export type BubbleAnswer = z.infer<typeof BubbleShape>;

export function present(bubble: YourBubble, now: Now): BubbleAnswer {
  const { id, kind, nudgeType, text, details, countsAs, day, time, state, place, firstDay, makesUpForBubbleId } = bubble;
  const facts = factsOf(bubble);
  return {
    id,
    kind,
    nudgeType,
    text,
    details,
    countsAs,
    stars: starsFor(countsAs, facts.forYourself),
    day,
    time,
    state,
    ...wordsOf(bubble, now),
    place,
    firstDay,
    keptYourWord: bubble.rows.some((row) => row.state === "open" && bonusOnOffer(facts, row, now.date)),
    bonusStars: firstDay === null ? 0 : bonusStars(facts),
    makesUpForBubbleId,
    friends: bubble.rows.flatMap(({ friend, state: answer, doneOn }) => {
      if (friend === null) return [];
      const { id: friendId, shortName, contactId } = friend;
      return [{ id: friendId, shortName, ...(contactId === null ? {} : { contactId }), state: answer, doneOn }];
    }),
  };
}
