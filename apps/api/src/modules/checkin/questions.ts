// What the morning check-in asks (specs/008-stars-streak "The check-in"): a promise you didn't tick off, and a friend
// whose due day passed. Each friend on a promise is a row of their own; the app shows one bubble, or one repeat, as one
// question. Every query is by your own account id.
import { ANSWER_DAYS, type Miss } from "../../rules/late.js";
import type { CountsAs } from "../../rules/stars.js";
import { sentenceOf } from "../../rules/sentences.js";
import { addDays } from "../../rules/today.js";
import { readBubble, readBubbles, type Db, type FriendOn, type YourBubble } from "../promises/read.js";
import type { Paid } from "../promises/star-events.js";
import { countFriends } from "../streak/count.js";

export const QUESTION_ANSWERS = ["yes", "not_yet", "cancelled", "let_go"] as const;
export type QuestionAnswer = (typeof QUESTION_ANSWERS)[number];
export type QuestionKind = "promise" | "due_day";

// Nothing was promised on a due day, so there is nothing to cancel or let go.
export const answersOf = (kind: QuestionKind): QuestionAnswer[] => (kind === "promise" ? [...QUESTION_ANSWERS] : ["yes", "not_yet"]);

// A row that can be answered: an open promise, or the friend's "Catch up with Leo", and the day that was missed.
export interface Missed {
  kind: QuestionKind;
  day: string;
  bubble: YourBubble;
  friend: FriendOn;
}

// The answer a row already has. `on` is the day you gave it.
export interface Answered {
  changeId: string;
  answer: QuestionAnswer;
  doneOn: string | null;
  on: string;
  // What it paid.
  stars: Paid;
}

export interface Question extends Missed {
  title: string;
  sentence: string;
  shortSentence: string;
  countsAs: CountsAs;
  answered: Answered | null;
}

const openWith = (bubble: YourBubble) => bubble.rows.flatMap((r) => (r.state === "open" && r.friend !== null ? [r.friend] : []));

// The missed days from the last 6 that nothing has ended yet, oldest first. A promise on a due day is the one asked
// about, as one missed day is never two.
export async function missedRows(db: Db, userId: string, today: string): Promise<Missed[]> {
  const from = addDays(today, -ANSWER_DAYS);
  const friends = await countFriends(db, userId, today);
  const open = new Map<string, Miss[]>(
    friends.map(({ friendId, misses }) => [friendId, misses.filter((m) => m.ended === null && m.day >= from && m.day < today)]),
  );
  const bubbles = await readBubbles(
    db,
    userId,
    `p.state = 'open' and b.deleted_at is null
       and ((b.kind = 'promise' and b.day >= $2 and b.day < $3) or (b.kind = 'nudge' and b.nudge_type = 'rhythm'))`,
    [from, today],
  );
  return bubbles
    .flatMap((bubble) =>
      openWith(bubble).flatMap((friend): Missed[] => {
        const misses = open.get(friend.id) ?? [];
        if (bubble.kind !== "promise") {
          return misses.filter((m) => m.reason === "due_day").map(({ day }) => ({ kind: "due_day", day, bubble, friend }));
        }
        return misses.filter((m) => m.day === bubble.day).map(({ day }) => ({ kind: "promise", day, bubble, friend }));
      }),
    )
    .sort((a, b) => a.day.localeCompare(b.day));
}

interface AnswerRow {
  id: string;
  bubble_id: string;
  friend_id: string;
  day: string;
  question: QuestionKind;
  answer: QuestionAnswer;
  done_on: string | null;
  on: string;
  stars: Paid;
}

// The answers standing on days that can still be answered.
async function answersFrom(db: Db, userId: string, from: string): Promise<AnswerRow[]> {
  const found = await db.query<AnswerRow>(
    `select id, bubble_id, new->'checkIn'->>'friendId' as friend_id, new->'checkIn'->>'day' as day,
            new->'checkIn'->>'question' as question, new->'checkIn'->>'answer' as answer,
            new->'checkIn'->>'doneOn' as done_on, new->'checkIn'->>'on' as "on",
            new->'checkIn'->'stars' as stars
     from bubble_changes
     where user_id = $1 and undone_at is null and new->'checkIn' ? 'question' and (new->'checkIn'->>'day')::date >= $2::date
     order by created_at, id`,
    [userId, from],
  );
  return found.rows;
}

const questionOf = (row: Missed, answered: Answered | null): Question => {
  const { sentence, shortSentence } = sentenceOf(row.bubble.text, [row.friend.shortName], row.bubble.countsAs);
  return { ...row, title: row.bubble.text, sentence, shortSentence, countsAs: row.bubble.countsAs, answered };
};

// What to ask now: every missed row without an answer, and the ones answered today, with their answer, so the sheet
// can change it. An answer is kept, so nothing is asked twice.
export async function questionsFor(db: Db, userId: string, today: string): Promise<Question[]> {
  const rows = await missedRows(db, userId, today);
  const answers = await answersFrom(db, userId, addDays(today, -ANSWER_DAYS));
  const isFor = (a: AnswerRow, r: Missed) => a.bubble_id === r.bubble.id && a.friend_id === r.friend.id && a.day === r.day;
  const questions = rows.filter((r) => !answers.some((a) => isFor(a, r))).map((r) => questionOf(r, null));
  for (const a of answers.filter((x) => x.on === today)) {
    const bubble = await readBubble(db, userId, a.bubble_id);
    const friend = bubble?.rows.find((r) => r.friend?.id === a.friend_id)?.friend;
    // Deleted since, or its friend was.
    if (bubble === null || bubble.deletedAt !== null || friend == null) continue;
    questions.push(
      questionOf({ kind: a.question, day: a.day, bubble, friend }, { changeId: a.id, answer: a.answer, doneOn: a.done_on, on: a.on, stars: a.stars }),
    );
  }
  return questions.sort((a, b) => a.day.localeCompare(b.day));
}
