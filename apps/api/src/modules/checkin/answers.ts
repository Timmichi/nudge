// One check-in answer per tap (specs/008-stars-streak "Each tap counts"): it counts at once, and is kept as a
// bubble_changes row (undo.ts's shape), so another answer for the same row puts it back first (its stars, the rhythm it
// renewed) while its day hasn't settled. One transaction per call, under your 'keep:' lock. Every query is by your own
// id.
import type pg from "pg";
import { inTransaction } from "../../db.js";
import { todayFor } from "../../rules/day.js";
import { answersFor, clockFor, type Answer } from "../../rules/checkin.js";
import { keepRows } from "../promises/done.js";
import { insertedId, knownAction, lockYours } from "../promises/change.js";
import { readBubble, type Db, type YourBubble } from "../promises/read.js";
import { paidInAll, type Paid } from "../promises/star-events.js";
import { putBack, type After, type Before } from "../promises/undo.js";
import { doneWithPromise } from "../reminders/promise-reminder.js";
import { toToday, waitingRows, type Waiting } from "./settle.js";
import { lock, settleDueIn, type Person } from "./store.js";
import { starsOf, type Summary } from "./summary.js";

// One row: a bubble, the friend it's for (null for a promise to yourself) and the day it waits on.
export interface RowKey {
  bubbleId: string;
  friendId: string | null;
  day: string;
}

// A tap: the row's answer.
export interface Tap extends RowKey {
  actionId: string;
  answer: Answer;
}

// What a check-in answer's change row keeps besides undo.ts's: the row, the answer and what it paid.
interface Mark {
  answer: Answer;
  // "" for a promise to yourself, so it compares as text.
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

export type Tapped =
  | {
      status: "answered";
      changeId: string;
      row: RowKey & { answer: Answer };
      stars: Paid;
      starsNow: Summary["stars"];
      // Other waiting rows this answer took away (a kept promise floats off that friend's rhythm nudge).
      closed: RowKey[];
      // Every row on its day that needs an answer has one.
      dayAnswered: boolean;
    }
  | { status: "not_waiting" }
  | { status: "bad_request" };

export interface CheckInAnswers {
  answer(person: Person, now: Date, tap: Tap): Promise<Tapped>;
}

const sameRow = (r: Waiting, key: RowKey) =>
  r.bubble.id === key.bubbleId.toLowerCase() && r.friendId === (key.friendId?.toLowerCase() ?? null) && r.day === key.day;
const keyOf = (r: Waiting): RowKey => ({ bubbleId: r.bubble.id, friendId: r.friendId, day: r.day });

// The answer standing on a row: its latest check-in change not put back.
async function standing(db: Db, userId: string, key: RowKey): Promise<Change | null> {
  const found = await db.query<Change>(
    `select id, bubble_id, kind, old, new, created_at from bubble_changes
     where user_id = $1 and bubble_id = $2 and undone_at is null and new ? 'checkIn'
       and new->'checkIn'->>'friendId' = $3 and new->'checkIn'->>'day' = $4
     order by created_at desc, id desc limit 1`,
    [userId, key.bubbleId, key.friendId ?? "", key.day],
  );
  return found.rows[0] ?? null;
}

// Puts an answer back: the row as it was, with its stars and the rhythm it renewed. False, and nothing written, when
// the bubble has changed since outside the check-in (a nudge moved to today and done there): that stands. Another
// friend's check-in answer on the same promise is no such change.
async function takeBack(db: Db, userId: string, change: Change, now: Date): Promise<boolean> {
  const later = await db.query(
    `select 1 from bubble_changes where bubble_id = $1 and undone_at is null and created_at >= $2 and id <> $3
       and not new ? 'checkIn'`,
    [change.bubble_id, change.created_at, change.id],
  );
  if ((later.rowCount ?? 0) > 0) return false;
  const bubble = await lockYours(db, userId, change.bubble_id);
  if (bubble === null) throw new Error("an answered bubble can't be read");
  await putBack(db, userId, bubble, change, now);
  await db.query("update bubble_changes set undone_at = $2 where id = $1", [change.id, now]);
  return true;
}

// Counts the tap on its row (open, its day not settled). Returns the change row's kind, old and new.
async function apply(db: Db, person: Person, row: Waiting, tap: Tap, today: string, clock: Date, now: Date) {
  const userId = person.id;
  const bubble: YourBubble = row.bubble;
  const mine = bubble.rows.filter((r) => r.state === "open" && (r.friend?.id ?? null) === row.friendId);
  const rows = mine.map((r) => ({ friendId: r.friend?.id ?? null, state: r.state, doneOn: r.doneOn, starsEarned: null }));
  const set = (state: string) =>
    db.query(
      `update bubble_members set state = $4 where bubble_id = $1 and user_id = $2
         and friend_id is not distinct from $3::uuid and state = 'open'`,
      [bubble.id, userId, row.friendId, state],
    );
  const keep = async (on: string) => {
    const { awards, caughtUp, rhythm } = await keepRows(db, userId, bubble, mine, on, today);
    // Its reminder is done too once nothing of it is open and nothing is left to ping (specs/012-reminders).
    const reminderDone = await doneWithPromise(db, userId, now, bubble.id);
    return { kind: "done", old: { rows, rhythm }, new: { doneOn: on, caughtUp, reminderDone }, awards };
  };
  const plain = (kind: string, old: Before = { rows }) => ({ kind, old, new: {}, awards: [] });
  if (tap.answer === "yes") return keep(row.day);
  if (tap.answer === "skip") {
    await set("skipped");
    return plain("skipped");
  }
  if (tap.answer === "move_to_today") {
    await toToday(db, bubble.id, today, clock);
    return plain("moved", { day: bubble.day, moved_at: bubble.movedAt });
  }
  await set("missed");
  return plain("missed");
}


export function checkInAnswers(pool: pg.Pool): CheckInAnswers {
  return {
    answer(person, now, tap) {
      return inTransaction(pool, async (db) => {
        await lock(db, person.id);
        await settleDueIn(db, person, now);
        const today = todayFor(person, now).date;
        const clock = clockFor(person, now);
        const you = { id: person.id, timeZone: person.timeZone };
        const key: RowKey = { bubbleId: tap.bubbleId.toLowerCase(), friendId: tap.friendId?.toLowerCase() ?? null, day: tap.day };
        const answered = async (change: { id: string; stars: Paid; answer: Answer }, closed: RowKey[]): Promise<Tapped> => {
          const left = (await waitingRows(db, you, today)).filter((r) => r.day === key.day && r.required);
          return {
            status: "answered",
            changeId: change.id,
            row: { ...key, answer: change.answer },
            stars: change.stars,
            starsNow: await starsOf(db, person.id, today),
            closed,
            dayAnswered: left.length === 0,
          };
        };
        // Sent again: what the first one did.
        const known = await knownAction(db, person.id, tap.actionId);
        if (known !== null) {
          const first = (await db.query<Change>("select new from bubble_changes where id = $1", [known.id])).rows[0];
          const mark = first?.new.checkIn;
          if (mark === undefined || known.bubbleId !== key.bubbleId) return { status: "bad_request" };
          return answered({ id: known.id, stars: mark.stars, answer: mark.answer }, []);
        }
        // Changing your mind: the earlier answer is put back first, while its day hasn't settled. (Move to today
        // re-dated the bubble, so only a row with no answer yet must still be on its day.)
        const earlier = await standing(db, person.id, key);
        if (earlier !== null) {
          const settled = await db.query("select 1 from settled_days where user_id = $1 and day = $2", [person.id, key.day]);
          const bubble = await readBubble(db, person.id, key.bubbleId);
          if ((settled.rowCount ?? 0) > 0 || bubble === null) return { status: "not_waiting" };
          const kind = bubble.kind === "promise" ? "promise" : "nudge";
          if (!answersFor({ kind, nudgeType: bubble.nudgeType }).includes(tap.answer)) return { status: "bad_request" };
          if (!(await takeBack(db, person.id, earlier, now))) return { status: "not_waiting" };
        }
        const before = await waitingRows(db, you, today);
        const row = before.find((r) => sameRow(r, key));
        if (row === undefined) {
          // Put back, it waits again; if it doesn't, nothing of this call may stay.
          if (earlier !== null) throw new Error("a row put back isn't waiting");
          return { status: "not_waiting" };
        }
        if (!answersFor(row).includes(tap.answer)) return { status: "bad_request" };
        const done = await apply(db, person, row, tap, today, clock, now);
        const stars = paidInAll(done.awards);
        const mark: Mark = { answer: tap.answer, friendId: key.friendId ?? "", day: key.day, stars };
        const change = await db.query<{ id: string }>(
          `insert into bubble_changes (user_id, bubble_id, kind, action_id, old, new, created_at)
           values ($1, $2, $3, $4, $5, $6, $7) returning id`,
          [person.id, row.bubble.id, done.kind, tap.actionId, done.old, { ...done.new, checkIn: mark }, now],
        );
        await db.query(
          `insert into check_in_days (user_id, day, last_answer_at) values ($1, $2, $3)
           on conflict (user_id, day) do update set last_answer_at = excluded.last_answer_at`,
          [person.id, key.day, clock],
        );
        const after = await waitingRows(db, you, today);
        const closed = before.filter((r) => !sameRow(r, key) && !after.some((a) => sameRow(a, keyOf(r)))).map(keyOf);
        return answered({ id: insertedId(change.rows), stars, answer: tap.answer }, closed);
      });
    },
  };
}
