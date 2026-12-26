import { z } from "zod";
import { countsAsKinds } from "../../rules/stars.js";
import { answersOf, QUESTION_ANSWERS, type Question } from "./questions.js";

// One row of the check-in (specs/008-stars-streak "The check-in"): one friend on one missed day. Rows with the same
// bubbleId, or the same regularId (dates of one repeat), are one question on screen.
export const QuestionShape = z
  .object({
    bubbleId: z.string(),
    friendId: z.string(),
    shortName: z.string(),
    contactId: z.string().optional(),
    // promise: one you didn't tick off. due_day: their due day passed with nothing done.
    kind: z.enum(["promise", "due_day"]),
    day: z.string(),
    title: z.string(),
    sentence: z.string(),
    shortSentence: z.string(),
    countsAs: z.enum(countsAsKinds),
    regularId: z.string().optional(),
    answers: z.array(z.enum(QUESTION_ANSWERS)),
    // The answer you gave today, which another one replaces; null while it waits.
    answer: z.enum(QUESTION_ANSWERS).nullable(),
    // With a Yes on another day than its own.
    doneOn: z.string().nullable(),
    changeId: z.string().nullable(),
  })
  .meta({ id: "CheckInQuestion" });

export const shownQuestion = ({ bubble, friend, answered, ...row }: Question): z.infer<typeof QuestionShape> => ({
  bubbleId: bubble.id,
  friendId: friend.id,
  shortName: friend.shortName,
  ...(friend.contactId === null ? {} : { contactId: friend.contactId }),
  kind: row.kind,
  day: row.day,
  title: row.title,
  sentence: row.sentence,
  shortSentence: row.shortSentence,
  countsAs: row.countsAs,
  ...(bubble.regular === null ? {} : { regularId: bubble.regular.id }),
  answers: answersOf(row.kind),
  answer: answered?.answer ?? null,
  doneOn: answered?.doneOn ?? null,
  changeId: answered?.changeId ?? null,
});
