// The check-in in the words of the app on TestFlight. Going, with the old fields of GET /v1/check-in, once no app in use
// sends or reads them. It asks and answers the same questions as the new one (questions.ts, answer-question.ts).
import { dayEndsAt } from "../../rules/checkin.js";
import { ANSWER_DAYS } from "../../rules/late.js";
import { stillWantOf } from "../../rules/sentences.js";
import type { CountsAs } from "../../rules/stars.js";
import { addDays } from "../../rules/today.js";
import type { Reply } from "./answer-question.js";
import type { Question, QuestionAnswer, QuestionKind } from "./questions.js";

export type OldAnswer = "yes" | "no" | "move_to_today" | "skip";
export type OldThen = "another_day" | "friend_cancelled" | "new_day" | "remind_me";

// An answer as the app sends it, in either check-in's words.
export interface Sent {
  actionId: string;
  bubbleId: string;
  friendId?: string | null | undefined;
  day: string;
  answer: OldAnswer | QuestionAnswer;
  countsAs?: CountsAs | undefined;
  after?: OldThen | undefined;
  doneOn?: string | undefined;
  newDay?: string | undefined;
}

export const isOldWord = (answer: Sent["answer"]): boolean => answer === "no" || answer === "move_to_today" || answer === "skip";

// The answer it means. No, and Move to today, leave it on Today; a No followed by "Did it another day" was a Yes, and by
// "Priya cancelled" a cancel. Pick a new day, Remind me and Skip are not answers any more: the app hears that the row
// isn't waiting, and reads the check-in again.
export function meantBy({ after, newDay, friendId, ...sent }: Sent): Reply | "bad_request" | "not_waiting" {
  const { answer } = sent;
  if (friendId == null) return "not_waiting";
  const reply = { ...sent, friendId };
  if (answer === "skip" || (answer === "no" && (after === "new_day" || after === "remind_me"))) return "not_waiting";
  if (newDay !== undefined) return "bad_request";
  if (answer === "no" || answer === "move_to_today") {
    if (after === "another_day" && answer === "no") return sent.doneOn === undefined ? "bad_request" : { ...reply, answer: "yes" };
    if (sent.doneOn !== undefined || sent.countsAs !== undefined) return "bad_request";
    if (after === "friend_cancelled" && answer === "no") return { ...reply, answer: "cancelled" };
    return after === undefined ? { ...reply, answer: "not_yet" } : "bad_request";
  }
  return after === undefined ? { ...reply, answer } : "bad_request";
}

// An answer given, in the old words.
export function inOldWords(kind: QuestionKind, answer: QuestionAnswer, doneOn: string | null): { answer: OldAnswer; after: OldThen | null } {
  if (answer === "yes") return doneOn === null ? { answer: "yes", after: null } : { answer: "no", after: "another_day" };
  if (answer === "cancelled") return { answer: "no", after: "friend_cancelled" };
  return { answer: kind === "due_day" ? "move_to_today" : "no", after: null };
}

const oldRow = (q: Question) => ({
  bubbleId: q.bubble.id,
  friendId: q.friend.id,
  shortName: q.friend.shortName,
  ...(q.friend.contactId === null ? {} : { contactId: q.friend.contactId }),
  title: q.title,
  sentence: q.sentence,
  shortSentence: q.shortSentence,
  stillWant: stillWantOf(q.sentence, [q.friend.shortName]),
  kind: q.kind === "promise" ? ("promise" as const) : ("rhythm" as const),
  day: q.day,
  required: true,
  answers: q.kind === "promise" ? (["yes", "no"] as const) : (["yes", "move_to_today"] as const),
});

// The questions by day, as the old sheet lists them. Nothing closes a day, so closesAt is when its questions go: 6 days
// later, on the real clock (Next day's pretend days run ahead of it).
export function oldDays(questions: Question[], streak: number, you: { timeZone: string; daysAhead: number }) {
  return [...new Set(questions.map((q) => q.day))].map((day) => {
    const on = questions.filter((q) => q.day === day);
    const waiting = on.filter((q) => q.answered === null);
    const goesAt = dayEndsAt(you.timeZone, addDays(day, ANSWER_DAYS - you.daysAhead));
    return {
      day,
      streakAtRisk: false,
      standing: waiting.length > 0 ? ("open" as const) : ("quiet" as const),
      streak,
      closesAt: goesAt.toISOString(),
      rows: waiting.map(oldRow).map((r) => ({ ...r, answers: [...r.answers] })),
      answered: on.flatMap((q) => {
        if (q.answered === null) return [];
        const { answer, after } = inOldWords(q.kind, q.answered.answer, q.answered.doneOn);
        const { changeId, doneOn, stars } = q.answered;
        const row = oldRow(q);
        return [{ ...row, answers: [...row.answers], answer, after, doneOn, newDay: null, changeId, stars }];
      }),
    };
  });
}
