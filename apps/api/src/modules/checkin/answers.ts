// One check-in answer per tap (specs/008-stars-streak "Each tap counts"): it counts at once, and is kept as a
// bubble_changes row (undo.ts's shape), so another answer for the same row puts it back first (its stars, the rhythm it
// renewed, a make-up promise or reminder it made) while its day hasn't settled. One transaction per call, under your
// 'keep:' lock. Every query is by your own id.
import type pg from "pg";
import { inTransaction } from "../../db.js";
import { todayFor } from "../../rules/day.js";
import { answersFor, clockFor, dayEndsAt, needsAnswer, type Answer } from "../../rules/checkin.js";
import { defaultReminderPings, reminderDay } from "../../rules/reminders.js";
import { addDays } from "../../rules/today.js";
import { keepRows } from "../promises/done.js";
import { insertedId, knownAction, lockYours } from "../promises/change.js";
import { readBubble, type Db, type YourBubble } from "../promises/read.js";
import { addRows } from "../promises/store.js";
import { paidInAll, type Paid } from "../promises/star-events.js";
import { putBack, type After, type Before } from "../promises/undo.js";
import { renewRhythms } from "../nudges/renew.js";
import { isAnothersDay } from "../regulars/same-day.js";
import { addPings } from "../reminders/store.js";
import { defaultChoice, doneWithPromise, promiseReminderOf, savePromiseReminder, whatOf } from "../reminders/promise-reminder.js";
import { standingOf, toToday, waitingRows, type Waiting, type You } from "./settle.js";
import type { DayResult } from "../../rules/streak.js";
import { lock, settleDueIn, type Person } from "./store.js";
import { starsOf, type StarTotals } from "./summary.js";

export type Then = "another_day" | "friend_cancelled" | "new_day" | "remind_me";

// One row: a bubble, the friend it's for and the day it waits on.
export interface RowKey {
  bubbleId: string;
  friendId: string | null;
  day: string;
}

// A tap: the row's answer, and after a No on a promise, what was picked under it.
export interface Tap extends RowKey {
  actionId: string;
  answer: Answer;
  after?: Then | undefined;
  doneOn?: string | undefined;
  newDay?: string | undefined;
}

export interface Picked {
  answer: Answer;
  after: Then | null;
  doneOn: string | null;
  newDay: string | null;
}

// What a check-in answer's change row keeps besides undo.ts's: the row, the answer, what it paid, and what it made.
interface Mark extends Picked {
  friendId: string;
  day: string;
  stars: Paid;
  madeUpId?: string | undefined;
  madeUpChangeId?: string | undefined;
  reminderId?: string | undefined;
  // Other days whose rows this answer took away (a kept promise floats off an earlier day's rhythm nudge): changing
  // it would open them again, so it's refused once one of them has settled.
  otherDays?: string[] | undefined;
}

// Thrown to roll back a change that can't stand (an earlier answer put back, then not waiting): answered not_waiting.
class NotWaitingAnyMore extends Error {}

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
      row: RowKey & Picked;
      stars: Paid;
      starsNow: StarTotals;
      // Other waiting rows this answer took away (a kept promise floats off that friend's rhythm nudge).
      closed: RowKey[];
      // Every row on its day that needs an answer has one.
      dayAnswered: boolean;
      // What its day comes to as it stands now (settle.ts standingOf), for the sheet's header.
      standing: DayResult | "open";
    }
  | { status: "not_waiting" }
  | { status: "bad_request" };

export interface CheckInAnswers {
  answer(person: Person, now: Date, tap: Tap): Promise<Tapped>;
}

const sameRow = (r: Waiting, key: RowKey) =>
  r.bubble.id === key.bubbleId.toLowerCase() && r.friendId === (key.friendId?.toLowerCase() ?? null) && r.day === key.day;
const keyOf = (r: Waiting): RowKey => ({ bubbleId: r.bubble.id, friendId: r.friendId, day: r.day });

// Whether the tap is one of the row's two answers, and what's under a No fits: Did it another day on one of the last 7
// days, today included; Pick a new day on one of the next 7; "Priya cancelled" and Did it another day need a friend.
function fits(tap: Tap, row: Pick<Waiting, "kind" | "nudgeType" | "friendId">, today: string): boolean {
  if (!answersFor(row).includes(tap.answer)) return false;
  if (tap.after === undefined) return tap.doneOn === undefined && tap.newDay === undefined;
  if (tap.answer !== "no") return false;
  switch (tap.after) {
    case "friend_cancelled":
      return row.friendId !== null && tap.doneOn === undefined && tap.newDay === undefined;
    case "remind_me":
      return tap.doneOn === undefined && tap.newDay === undefined;
    case "another_day":
      return row.friendId !== null && tap.newDay === undefined && tap.doneOn !== undefined && tap.doneOn >= addDays(today, -6) && tap.doneOn <= today;
    case "new_day":
      return tap.doneOn === undefined && tap.newDay !== undefined && tap.newDay > today && tap.newDay <= addDays(today, 7);
  }
}

// A make-up of the broken promise for one friend (or you), dated `on`: moved, so no Kept your word (main spec F4
// "Making it up"). Kept on `on` (Did it another day, later than its day), with its keep's change row for putting it
// back; or left open with its reminder (Pick a new day).
export async function makeUp(
  db: Db,
  userId: string,
  broken: { id: string; text: string },
  friendId: string | null,
  on: string,
  today: string,
  clock: Date,
  now: Date,
  kept: boolean,
) {
  const made = await db.query<{ id: string }>(
    `insert into bubbles (kind, text, details, counts_as, day, place, first_day, promised_counts_as, moved_at,
                          created_at, makes_up_for_bubble_id)
     select 'promise', text, details, counts_as, $2, place, $2, counts_as, $3, $3, id from bubbles where id = $1
     returning id`,
    [broken.id, on, clock],
  );
  const id = insertedId(made.rows);
  await addRows(db, userId, id, friendId === null ? [] : [friendId], today);
  const bubble = await readBubble(db, userId, id);
  if (bubble === null) throw new Error("the make-up just made can't be read");
  if (!kept) {
    // Its reminder at the default, as for every promise: on with a time, off without (specs/012-reminders, spec 7); pings ring at real moments.
    const reminder = await promiseReminderOf(db, userId, now, { day: on, time: null }, defaultChoice({ time: null }));
    if (reminder !== null) await savePromiseReminder(db, userId, now, { id, text: broken.text }, reminder);
    return { id, awards: [], changeId: undefined };
  }
  const { awards, caughtUp, rhythm } = await keepRows(db, userId, bubble, bubble.rows, on, today);
  const old: Before = { rows: bubble.rows.map((r) => ({ friendId: r.friend?.id ?? null, state: r.state, doneOn: r.doneOn, starsEarned: null })), rhythm };
  const change = await db.query<{ id: string }>(
    `insert into bubble_changes (user_id, bubble_id, kind, action_id, old, new, created_at)
     values ($1, $2, 'done', gen_random_uuid(), $3, $4, $5) returning id`,
    [userId, id, old, { doneOn: on, caughtUp }, now],
  );
  return { id, awards, changeId: insertedId(change.rows) };
}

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

// A row answered by tap whose day hasn't settled, with its answer (GET /check-in's `answered`).
export interface Standing extends Picked {
  bubble: YourBubble;
  friendId: string | null;
  day: string;
  required: boolean;
  changeId: string;
  stars: Paid;
}

// Every answer standing on a day from `from` on that hasn't settled, oldest day first, so a sheet opened again shows
// them answered.
export async function standingAnswers(db: Db, you: You, from: string): Promise<Standing[]> {
  const found = await db.query<Change>(
    `select c.id, c.bubble_id, c.kind, c.old, c.new, c.created_at from bubble_changes c
     where c.user_id = $1 and c.undone_at is null and c.new ? 'checkIn' and not c.new->'checkIn' ? 'question' and (c.new->'checkIn'->>'day')::date >= $2::date
       and not exists (select 1 from settled_days s where s.user_id = c.user_id and s.day = (c.new->'checkIn'->>'day')::date)
     order by c.new->'checkIn'->>'day', c.created_at, c.id`,
    [you.id, from],
  );
  const standing: Standing[] = [];
  for (const change of found.rows) {
    const mark = change.new.checkIn;
    const bubble = await readBubble(db, you.id, change.bubble_id);
    if (bubble === null) continue;
    const friendId = mark.friendId === "" ? null : mark.friendId;
    // Whether it needed an answer is judged as it was on its day: Move to today re-dated it since.
    const wasMoved = change.old.moved_at;
    const movedAt = change.kind !== "moved" ? bubble.movedAt : typeof wasMoved === "string" ? new Date(wasMoved) : null;
    const row = { kind: bubble.kind === "promise" ? ("promise" as const) : ("nudge" as const), nudgeType: bubble.nudgeType, friendId };
    const required = needsAnswer({ ...row, createdAt: bubble.createdAt, movedAt }, dayEndsAt(you.timeZone, addDays(mark.day, -1)));
    standing.push({ ...pickedOf(mark), bubble, friendId, day: mark.day, required, changeId: change.id, stars: mark.stars });
  }
  return standing;
}

// Puts an answer back: what it made first (a kept make-up's stars and catch-up, then the make-up itself; its
// reminder), then the row as it was. False, and nothing written, when the bubble or a make-up it made has changed since
// outside the check-in (a nudge moved to today and done there; a make-up kept, moved or called off on Today): that
// stands. Another friend's check-in answer on the same promise is no such change.
async function takeBack(db: Db, userId: string, change: Change, now: Date): Promise<boolean> {
  const mark = change.new.checkIn;
  const later = await db.query(
    `select 1 from bubble_changes where bubble_id = $1 and undone_at is null and created_at >= $2 and id <> $3
       and not new ? 'checkIn'`,
    [change.bubble_id, change.created_at, change.id],
  );
  if ((later.rowCount ?? 0) > 0) return false;
  if (mark.madeUpId !== undefined) {
    const since = await db.query(
      "select 1 from bubble_changes where bubble_id = $1 and undone_at is null and id is distinct from $2::uuid",
      [mark.madeUpId, mark.madeUpChangeId ?? null],
    );
    if ((since.rowCount ?? 0) > 0) return false;
    const made = await readBubble(db, userId, mark.madeUpId);
    const keep = mark.madeUpChangeId === undefined
      ? undefined
      : (await db.query<Change>("select kind, old, new, created_at from bubble_changes where id = $1", [mark.madeUpChangeId])).rows[0];
    if (made !== null && keep !== undefined) await putBack(db, userId, made, keep, now);
    await db.query("delete from bubbles where id = $1 and makes_up_for_bubble_id = $2", [mark.madeUpId, change.bubble_id]);
  }
  if (mark.reminderId !== undefined) await db.query("delete from reminders where id = $1 and user_id = $2", [mark.reminderId, userId]);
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
    return { kind: "done", old: { rows, rhythm }, new: { doneOn: on, caughtUp, reminderDone }, awards, made: {} };
  };
  const plain = (kind: string, old: Before = { rows }, after: After = {}) => ({ kind, old, new: after, awards: [], made: {} });
  if (tap.answer === "yes") return keep(row.day);
  if (tap.answer === "skip") {
    await set("skipped");
    return plain("skipped");
  }
  if (tap.answer === "move_to_today") {
    await toToday(db, userId, bubble.id, today, clock);
    return plain("moved", { day: bubble.day, moved_at: bubble.movedAt });
  }
  // A No, and what was picked under it.
  if (tap.after === "another_day" && tap.doneOn !== undefined && tap.doneOn <= row.day) return keep(tap.doneOn);
  // Once nothing of the promise is open, its reminder is done too, whichever part was answered last (as Submit does
  // after all its answers; /code-review).
  if (tap.after === "friend_cancelled") {
    const { before } = await renewRhythms(db, userId, [row.friendId ?? ""], row.day, "cancelled", today);
    await set("friend_cancelled");
    const reminderDone = await doneWithPromise(db, userId, now, bubble.id);
    return plain("friend_cancelled", { rows, rhythm: before }, { doneOn: row.day, reminderDone });
  }
  await set("missed");
  const missed = plain("missed", { rows }, { reminderDone: await doneWithPromise(db, userId, now, bubble.id) });
  const broken = { id: bubble.id, text: bubble.text };
  if (tap.after === "another_day" && tap.doneOn !== undefined) {
    // Later than its day: broken, and made up by a promise kept that day; made up before its day settles, it takes no pip.
    const made = await makeUp(db, userId, broken, row.friendId, tap.doneOn, today, clock, now, true);
    return { ...missed, awards: made.awards, made: { madeUpId: made.id, madeUpChangeId: made.changeId } };
  }
  if (tap.after === "new_day" && tap.newDay !== undefined) {
    const made = await makeUp(db, userId, broken, row.friendId, tap.newDay, today, clock, now, false);
    return { ...missed, made: { madeUpId: made.id } };
  }
  if (tap.after === "remind_me") {
    // Remind me: a reminder for that friend today, at the default time (specs/012-reminders, "Smaller rules").
    const pings = defaultReminderPings(person.timeZone, now, {});
    const made = await db.query<{ id: string }>(
      `insert into reminders (user_id, friend_id, what, details, happens_on, day, action_id)
       values ($1, $2, $3, '', null, $4, $5) returning id`,
      [userId, row.friendId, whatOf(bubble.text), reminderDay(null, pings), tap.actionId],
    );
    const reminderId = insertedId(made.rows);
    await addPings(db, reminderId, pings);
    return { ...missed, made: { reminderId } };
  }
  return missed;
}

const pickedOf = (tap: Tap | Mark): Picked => ({
  answer: tap.answer,
  after: tap.after ?? null,
  doneOn: tap.doneOn ?? null,
  newDay: tap.newDay ?? null,
});

export function checkInAnswers(pool: pg.Pool): CheckInAnswers {
  return {
    answer(person, now, tap) {
      return inTransaction(pool, async (db): Promise<Tapped> => {
        await lock(db, person.id);
        await settleDueIn(db, person, now);
        const today = todayFor(person, now).date;
        const clock = clockFor(person, now);
        const you = { id: person.id, timeZone: person.timeZone };
        const key: RowKey = { bubbleId: tap.bubbleId.toLowerCase(), friendId: tap.friendId?.toLowerCase() ?? null, day: tap.day };
        const answered = async (change: { id: string; stars: Paid; picked: Picked }, closed: RowKey[]): Promise<Tapped> => {
          const waiting = await waitingRows(db, you, today);
          const left = waiting.filter((r) => r.day === key.day && r.required);
          return {
            status: "answered",
            changeId: change.id,
            row: { ...key, ...change.picked },
            stars: change.stars,
            starsNow: await starsOf(db, person.id, today),
            closed,
            dayAnswered: left.length === 0,
            standing: await standingOf(db, you, key.day, waiting),
          };
        };
        // Sent again: what the first one did, or, if another tap has changed the row since, the answer standing now.
        const known = await knownAction(db, person.id, tap.actionId);
        if (known !== null) {
          const first = (await db.query<Change>("select new from bubble_changes where id = $1", [known.id])).rows[0];
          const mark = first?.new.checkIn;
          const same = mark !== undefined && known.bubbleId === key.bubbleId && mark.friendId === (key.friendId ?? "") && mark.day === key.day;
          if (!same) return { status: "bad_request" };
          const stands = known.undone ? await standing(db, person.id, key) : { id: known.id, new: { checkIn: mark } };
          if (stands === null) return { status: "not_waiting" };
          return answered({ id: stands.id, stars: stands.new.checkIn.stars, picked: pickedOf(stands.new.checkIn) }, []);
        }
        // Changing your mind: the earlier answer is put back first, while its day hasn't settled. (Move to today
        // re-dated the bubble, so only a row with no answer yet must still be on its day.)
        const earlier = await standing(db, person.id, key);
        // Pick a new day on a day that has another date of its repeat.
        const taken = async () => tap.newDay !== undefined && (await isAnothersDay(db, person.id, key.bubbleId, tap.newDay));
        if (earlier !== null) {
          const bubble = await readBubble(db, person.id, key.bubbleId);
          const days = [key.day, ...(earlier.new.checkIn.otherDays ?? [])];
          const settled = await db.query("select 1 from settled_days where user_id = $1 and day = any($2::date[])", [person.id, days]);
          if ((settled.rowCount ?? 0) > 0 || bubble === null) return { status: "not_waiting" };
          const kind = bubble.kind === "promise" ? "promise" : "nudge";
          if (!fits(tap, { kind, nudgeType: bubble.nudgeType, friendId: key.friendId }, today) || (await taken())) return { status: "bad_request" };
          if (!(await takeBack(db, person.id, earlier, now))) return { status: "not_waiting" };
        }
        const before = await waitingRows(db, you, today);
        const row = before.find((r) => sameRow(r, key));
        if (row === undefined) {
          // Put back, it should wait again; if it doesn't (a break started since hides it), nothing of this call
          // may stay (/code-review).
          if (earlier !== null) throw new NotWaitingAnyMore();
          return { status: "not_waiting" };
        }
        if (!fits(tap, row, today) || (await taken())) return { status: "bad_request" };
        const done = await apply(db, person, row, tap, today, clock, now);
        const stars = paidInAll(done.awards);
        const picked = pickedOf(tap);
        const after = await waitingRows(db, you, today);
        const closed = before.filter((r) => !sameRow(r, key) && !after.some((a) => sameRow(a, keyOf(r)))).map(keyOf);
        const otherDays = [...new Set(closed.map((r) => r.day))].filter((d) => d !== key.day);
        const mark: Mark = { ...picked, friendId: key.friendId ?? "", day: key.day, stars, ...done.made, otherDays };
        const change = await db.query<{ id: string }>(
          `insert into bubble_changes (user_id, bubble_id, kind, action_id, old, new, created_at)
           values ($1, $2, $3, $4, $5, $6, $7) returning id`,
          [person.id, row.bubble.id, done.kind, tap.actionId, done.old, { ...done.new, checkIn: mark }, now],
        );
        // A day this answer touched waits out the guard before it settles, so the answer can still change: its own,
        // and one whose rows it took away (/code-review).
        for (const day of [key.day, ...otherDays]) {
          await db.query(
            `insert into check_in_days (user_id, day, last_answer_at) values ($1, $2, $3)
             on conflict (user_id, day) do update set last_answer_at = excluded.last_answer_at`,
            [person.id, day, clock],
          );
        }
        return answered({ id: insertedId(change.rows), stars, picked }, closed);
      }).catch((error: unknown): Tapped => {
        if (error instanceof NotWaitingAnyMore) return { status: "not_waiting" };
        throw error;
      });
    },
  };
}
