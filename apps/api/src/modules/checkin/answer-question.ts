// Answering one row of the check-in (specs/008-stars-streak "The check-in"). It counts at once, and is kept as a
// bubble_changes row (undo.ts's shape), so the question isn't asked again and another answer puts this one back first.
// Nothing here says whether you're late: the flame is counted from what happened (modules/streak/count.ts). One
// transaction per call, under your 'keep:' lock. Every query is by your own account id.
import type pg from "pg";
import { inTransaction } from "../../db.js";
import { todayFor } from "../../rules/day.js";
import { ANSWER_DAYS } from "../../rules/late.js";
import type { CountsAs } from "../../rules/stars.js";
import { addDays } from "../../rules/today.js";
import { renewRhythms, rhythmChangedSince } from "../nudges/renew.js";
import { insertedId, knownAction, lockYours } from "../promises/change.js";
import { keepRows } from "../promises/done.js";
import { madeUpParts } from "../promises/new-day.js";
import { isBubbleId, type Db } from "../promises/read.js";
import { paidInAll, type Paid } from "../promises/star-events.js";
import { putBack, type After, type Before } from "../promises/undo.js";
import { doneWithPromise, silencePromiseReminder } from "../reminders/promise-reminder.js";
import { countStreak } from "../streak/count.js";
import { answersOf, questionsFor, missedRows, type Missed, type QuestionAnswer, type QuestionKind } from "./questions.js";
import type { Person } from "./store.js";
import { starsOf, type StarTotals } from "./summary.js";

export interface MissedKey {
  bubbleId: string;
  friendId: string;
  // The day that was missed.
  day: string;
}

export interface Reply extends MissedKey {
  actionId: string;
  answer: QuestionAnswer;
  // With a Yes: what you did, for a due day; and the day you did it, when it wasn't the day itself.
  countsAs?: CountsAs | undefined;
  doneOn?: string | undefined;
}

// What the change row keeps of the answer, besides undo.ts's old and new. `on` is the day you gave it.
interface Mark {
  question: QuestionKind;
  answer: Reply["answer"];
  doneOn: string | null;
  on: string;
  friendId: string;
  day: string;
  stars: Paid;
}

interface Change {
  id: string;
  bubble_id: string;
  kind: string;
  old: Before;
  new: After & { checkIn: Mark };
  created_at: Date;
}

export type Replied =
  | {
      status: "answered";
      changeId: string;
      row: MissedKey & { kind: QuestionKind; answer: Reply["answer"]; doneOn: string | null };
      stars: Paid;
      starsNow: StarTotals;
      // Other rows this answer took away: a kept promise moves that friend's due day on.
      closed: MissedKey[];
      dayAnswered: boolean;
    }
  | { status: "not_waiting" }
  | { status: "bad_request" };

export interface QuestionAnswers {
  reply(person: Person, now: Date, reply: Reply): Promise<Replied>;
}

// Thrown to roll back a change that can't stand: an earlier answer put back, then nothing to answer.
class NotWaitingAnyMore extends Error {}

const isRow = (row: Missed, key: MissedKey) => row.bubble.id === key.bubbleId && row.friend.id === key.friendId && row.day === key.day;

function fits({ answer, countsAs, doneOn }: Reply, kind: QuestionKind, today: string): boolean {
  if (!answersOf(kind).includes(answer)) return false;
  if (answer !== "yes") return countsAs === undefined && doneOn === undefined;
  if (countsAs !== undefined && kind !== "due_day") return false;
  return doneOn === undefined || (doneOn >= addDays(today, -ANSWER_DAYS) && doneOn <= today);
}

// The answer standing on a row that can still be changed: its day is one of the last 6.
async function standing(db: Db, userId: string, key: MissedKey, today: string): Promise<Change | null> {
  if (key.day < addDays(today, -ANSWER_DAYS)) return null;
  const found = await db.query<Change>(
    `select id, bubble_id, kind, old, new, created_at from bubble_changes
     where user_id = $1 and bubble_id = $2 and undone_at is null and new->'checkIn' ? 'question'
       and new->'checkIn'->>'friendId' = $3 and new->'checkIn'->>'day' = $4
     order by created_at desc, id desc limit 1`,
    [userId, key.bubbleId, key.friendId, key.day],
  );
  return found.rows[0] ?? null;
}

// Puts an answer back. False, and nothing written, when the bubble has changed since outside the check-in: that stands.
// So does a rhythm you set since, a make-up promise for that friend, or their next "Catch up with Leo" already open.
// Another friend's answer on the same promise is no such change, and Not yet wrote nothing to put back.
async function takeBack(db: Db, userId: string, change: Change, now: Date): Promise<boolean> {
  if (change.kind !== "not_yet") {
    const later = await db.query(
      `select 1 from bubble_changes where bubble_id = $1 and undone_at is null and created_at >= $2 and id <> $3
         and not new ? 'checkIn'`,
      [change.bubble_id, change.created_at, change.id],
    );
    if (later.rowCount !== 0) return false;
    if (await rhythmChangedSince(db, userId, change.old.rhythm ?? [])) return false;
    if ((await madeUpParts(db, userId, change.bubble_id)).includes(change.new.checkIn.friendId)) return false;
    const next = await db.query(
      `select 1 from bubble_members o join bubble_members m on m.nudge_key = o.nudge_key and m.user_id = o.user_id
       where m.bubble_id = $1 and m.user_id = $2 and o.bubble_id <> m.bubble_id and o.state = 'open' limit 1`,
      [change.bubble_id, userId],
    );
    if (next.rowCount !== 0) return false;
    const bubble = await lockYours(db, userId, change.bubble_id);
    if (bubble === null || bubble.deletedAt !== null) return false;
    await putBack(db, userId, bubble, change, now);
  }
  await db.query("update bubble_changes set undone_at = $2 where id = $1", [change.id, now]);
  return true;
}

// Writes the answer to its row, and returns what the change row keeps.
async function apply(db: Db, userId: string, { bubble, friend, day }: Missed, reply: Reply, today: string, now: Date) {
  const mine = bubble.rows.filter((r) => r.friend?.id === friend.id);
  const rows = mine.map((r) => ({ friendId: friend.id, state: r.state, doneOn: r.doneOn, starsEarned: null }));
  const set = (state: string) =>
    db.query("update bubble_members set state = $4 where bubble_id = $1 and user_id = $2 and friend_id = $3 and state = 'open'", [
      bubble.id,
      userId,
      friend.id,
      state,
    ]);
  switch (reply.answer) {
    case "yes": {
      const on = reply.doneOn ?? day;
      const countsAs = reply.countsAs ?? bubble.countsAs;
      if (countsAs !== bubble.countsAs) await db.query("update bubbles set counts_as = $2 where id = $1", [bubble.id, countsAs]);
      const { awards, caughtUp, rhythm } = await keepRows(db, userId, { ...bubble, countsAs }, mine, on, today);
      const reminderDone = await doneWithPromise(db, userId, now, bubble.id);
      return { kind: "done", old: { rows, rhythm, counts_as: bubble.countsAs }, new: { doneOn: on, caughtUp, reminderDone }, awards };
    }
    case "cancelled": {
      // It costs nothing, and counts as caught up from its day.
      const { before } = await renewRhythms(db, userId, [friend.id], day, "cancelled", today);
      await set("friend_cancelled");
      const reminderDone = await doneWithPromise(db, userId, now, bubble.id);
      return { kind: "friend_cancelled", old: { rows, rhythm: before }, new: { doneOn: day, reminderDone }, awards: [] };
    }
    case "let_go": {
      await set("missed");
      const reminder = await silencePromiseReminder(db, userId, now, bubble.id);
      return { kind: "let_go", old: { rows, ...(reminder === null ? {} : { reminder }) }, new: { on: today }, awards: [] };
    }
    case "not_yet":
      return { kind: "not_yet", old: {}, new: {}, awards: [] };
  }
}

async function replyIn(db: Db, person: Person, now: Date, reply: Reply): Promise<Replied> {
  const userId = person.id;
  const today = todayFor(person, now).date;
  const key: MissedKey = { bubbleId: reply.bubbleId.toLowerCase(), friendId: reply.friendId.toLowerCase(), day: reply.day };
  if (!isBubbleId(key.bubbleId)) return { status: "not_waiting" };
  const answered = async (change: Pick<Change, "id" | "new">, closed: MissedKey[]): Promise<Replied> => {
    await countStreak(db, userId, today);
    const { question, answer, doneOn, stars } = change.new.checkIn;
    const waiting = (await questionsFor(db, userId, today)).filter((q) => q.answered === null && q.day === key.day);
    return {
      status: "answered",
      changeId: change.id,
      row: { ...key, kind: question, answer, doneOn },
      stars,
      starsNow: await starsOf(db, userId, today),
      closed,
      dayAnswered: waiting.length === 0,
    };
  };
  const earlier = await standing(db, userId, key, today);
  // Sent again: the answer standing now, the first one's or one given since.
  const known = await knownAction(db, userId, reply.actionId);
  if (known !== null) {
    if (known.bubbleId !== key.bubbleId) return { status: "bad_request" };
    return earlier === null ? { status: "not_waiting" } : answered(earlier, []);
  }
  if (earlier !== null) {
    if (!fits(reply, earlier.new.checkIn.question, today)) return { status: "bad_request" };
    if (!(await takeBack(db, userId, earlier, now))) return { status: "not_waiting" };
  }
  const before = await missedRows(db, userId, today);
  const row = before.find((r) => isRow(r, key));
  if (row === undefined) {
    // Put back, it's asked again; if it isn't (a break started since), nothing of this call may stay.
    if (earlier !== null) throw new NotWaitingAnyMore();
    return { status: "not_waiting" };
  }
  if (!fits(reply, row.kind, today)) return { status: "bad_request" };
  const done = await apply(db, userId, row, reply, today, now);
  const mark: Mark = {
    question: row.kind,
    answer: reply.answer,
    doneOn: reply.doneOn ?? null,
    on: today,
    friendId: key.friendId,
    day: key.day,
    stars: paidInAll(done.awards),
  };
  const made = { ...done.new, checkIn: mark };
  const change = await db.query<{ id: string }>(
    `insert into bubble_changes (user_id, bubble_id, kind, action_id, old, new, created_at)
     values ($1, $2, $3, $4, $5, $6, $7) returning id`,
    [userId, row.bubble.id, done.kind, reply.actionId, done.old, made, now],
  );
  const after = await missedRows(db, userId, today);
  const closed = before
    .map((r) => ({ bubbleId: r.bubble.id, friendId: r.friend.id, day: r.day }))
    .filter((r) => !isRow(row, r) && !after.some((a) => isRow(a, r)));
  return answered({ id: insertedId(change.rows), new: made }, closed);
}

export const questionAnswers = (pool: pg.Pool): QuestionAnswers => ({
  reply: (person, now, reply) =>
    inTransaction(pool, async (db) => {
      await db.query("select pg_advisory_xact_lock(hashtext('keep:' || $1))", [person.id]);
      return replyIn(db, person, now, reply);
    }).catch((error: unknown): Replied => {
      if (error instanceof NotWaitingAnyMore) return { status: "not_waiting" };
      throw error;
    }),
});
