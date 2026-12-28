// Saving a repeat (specs/016-repeats, plan.md "Routes"); its dates are made by dates.ts. Every query is by your own
// user_id, so someone else's rule or friend reads as not found.
import type pg from "pg";
import { inTransaction } from "../../db.js";
import { todayFor } from "../../rules/day.js";
import type { PartOfDay } from "../../rules/part-of-day.js";
import { allToCome, movedLater } from "../../rules/reminders.js";
import { nextDate, pingsOn, startingFrom, type Remind, type Repeat } from "../../rules/repeats.js";
import type { CountsAs } from "../../rules/stars.js";
import { addDays } from "../../rules/today.js";
import { insertedId, lockYours } from "../promises/change.js";
import { allYourFriends } from "../promises/store.js";
import { addPings, read, type Db, type StoredReminder } from "../reminders/store.js";
import { changeRegular, type ChangedRegular, type RegularChange } from "./change.js";
import { makeDates, oneAtATime, regularFrom, REGULARS, type Person, type Regular, type Row } from "./dates.js";
import { becomeFirstPromise, canRepeat } from "./from-promise.js";
import { repeatColumns } from "./rule.js";
import { nextOf } from "./shape.js";
import { skipDate, type Skipped } from "./skip.js";
import { endRegular, undoEnd, type UndoneEnd } from "./stop.js";

export interface NewRegular {
  actionId: string;
  // What it counts as, for a promise; null makes reminders.
  countsAs: CountsAs | null;
  // 1 to 5 for a promise, in the order they're shown; none (Just me) or one for a reminder.
  friendIds: string[];
  text: string;
  details: string;
  place: string | null;
  // A promise's only, and never with remind's time.
  partOfDay: PartOfDay | null;
  repeat: Repeat;
  remind: Remind;
  // A saved reminder that becomes the first date; null: none.
  fromReminderId: string | null;
  // The same for a promise.
  fromBubbleId: string | null;
}

// past_day: it starts before today. bad_request: it ends before its first date, or what it's made from is done or repeats.
export type MadeRegular = { status: "made" | "resent"; regular: Regular } | { status: "not_found" | "past_day" | "bad_request" };

export interface RegularStore {
  // The repeats for one friend that still have a date to come, soonest first; null when the friend isn't yours or is in
  // Recently deleted.
  forFriend(userId: string, friendId: string, today: string): Promise<Regular[] | null>;
  // All of yours that still have a date to come, soonest first; not one whose friend, or everyone on a promise, is in
  // Recently deleted.
  toCome(userId: string, today: string): Promise<Regular[]>;
  // Saves a repeating promise or reminder and makes its dates. A resend with the same actionId answers the one already made.
  make(person: Person, now: Date, sent: NewRegular): Promise<MadeRegular>;
  // Changes the rule, today's promise or reminder if it's still open and every later one (change.ts).
  change(person: Person, now: Date, id: string, sent: RegularChange): Promise<ChangedRegular>;
  // Stop repeating (stop.ts): null when it isn't yours. Already stopped: answered as it is.
  end(person: Person, now: Date, id: string): Promise<Regular | null>;
  undoEnd(person: Person, now: Date, id: string): Promise<UndoneEnd>;
  // Skips a promise's date on this day (skip.ts). A resend with the same actionId changes nothing.
  skip(person: Person, now: Date, id: string, actionId: string, day: string): Promise<Skipped>;
  // The first date still to do after the one this reminder was made for, or from today when that one is over; null when
  // its repeat has none, or it isn't yours.
  next(userId: string, reminderId: string, today: string): Promise<string | null>;
}

async function byAction(db: Db, userId: string, actionId: string, today: string): Promise<Regular | null> {
  const found = await db.query<Row>(`${REGULARS} and g.action_id = $3`, [userId, today, actionId]);
  return found.rows[0] === undefined ? null : regularFrom(found.rows[0]);
}

// Your repeats that still have a date to come, soonest first: all of them, or those for one friend.
async function goingOn(db: Db, userId: string, today: string, friendId: string | null): Promise<Regular[]> {
  const found = await db.query<Row>(
    `${REGULARS} and g.ended_at is null
       and ($3::uuid is null or exists (select 1 from regular_friends f where f.regular_id = g.id and f.friend_id = $3))
     order by g.created_at, g.id`,
    [userId, today, friendId],
  );
  return found.rows
    .map(regularFrom)
    .filter(({ friendIds, hiddenIds }) => friendIds.length === 0 || friendIds.length > hiddenIds.length)
    .flatMap((regular) => {
      const next = nextOf(regular, today);
      return next === null ? [] : [{ regular, next }];
    })
    .sort((a, b) => (a.next < b.next ? -1 : a.next > b.next ? 1 : 0))
    .map(({ regular }) => regular);
}

// A saved reminder becomes the date `day` of the repeat just saved: its words, friend and pings are the repeat's, and it
// keeps the pings already sent. makeDates then makes the others.
async function becomeFirst(db: Db, person: Person, now: Date, first: StoredReminder, id: string, day: string, sent: NewRegular): Promise<void> {
  await db.query(
    `update reminders set regular_id = $2, regular_day = $3, day = $3, happens_on = null, friend_id = $4, what = $5, details = $6,
       undo = case when $7::text is null then undo || '{"ended": true}'
                   else coalesce(undo, '{}') || jsonb_build_object('ended', true, 'movedAt', $7::text) end
     where id = $1`,
    [first.id, id, day, sent.friendIds[0] ?? null, sent.text, sent.details, movedLater(first.day, day) ? now.toISOString() : null],
  );
  await db.query("delete from reminder_pings where reminder_id = $1 and sent_at is null", [first.id]);
  await addPings(db, first.id, pingsOn(day, sent.remind).filter((ping) => allToCome(person.timeZone, [ping], now)));
}

export function createRegularStore(pool: pg.Pool): RegularStore {
  return {
    async forFriend(userId, friendId, today) {
      return (await allYourFriends(pool, userId, [friendId])) ? goingOn(pool, userId, today, friendId) : null;
    },

    toCome: (userId, today) => goingOn(pool, userId, today, null),

    make(person, now, sent) {
      const today = todayFor(person, now).date;
      return inTransaction(pool, async (db) => {
        await oneAtATime(db, person.id);
        const known = await byAction(db, person.id, sent.actionId, today);
        if (known !== null) return { status: "resent", regular: known };
        if (sent.repeat.startsOn < today) return { status: "past_day" };
        if (!(await allYourFriends(db, person.id, sent.friendIds))) return { status: "not_found" };
        const first = sent.fromReminderId === null ? null : await read(db, person.id, sent.fromReminderId, true);
        // A promise's own reminder goes with its promise.
        if (sent.fromReminderId !== null && (first === null || first.deleted || first.promiseId !== null)) return { status: "not_found" };
        if (first !== null && (first.done || first.regular !== null)) return { status: "bad_request" };
        const promise = sent.fromBubbleId === null ? null : await lockYours(db, person.id, sent.fromBubbleId);
        if (sent.fromBubbleId !== null && promise === null) return { status: "not_found" };
        if (promise !== null && !canRepeat(promise, today)) return { status: "bad_request" };
        // A promise can start today, like any promise; today's reminder made to repeat stays today's, also after its ping.
        const fromToday = sent.countsAs !== null || (first?.day === today && nextDate(sent.repeat, today) === today);
        const repeat = fromToday ? sent.repeat : startingFrom(sent.repeat, sent.remind, person.timeZone, today, now);
        const firstDay = repeat === null ? null : nextDate(repeat, today);
        if (repeat === null || firstDay === null) return { status: "bad_request" };
        // Its friends a millisecond apart, in the order given, as on a promise (addRows).
        const saved = await db.query<{ id: string }>(
          `with made as (
             insert into regulars (user_id, makes, every, interval, weekdays, month_day, starts_on, ends_on, text, details,
                                   time, remind_on, pings, action_id, counts_as, place, part_of_day)
             values ($1, $14, $2, $3, $4, $5, $6, $7, $8, $9, $10, $11, $12, $13, $15, $16, $18) returning id, user_id),
           friends as (
             insert into regular_friends (regular_id, user_id, friend_id, created_at)
             select made.id, made.user_id, friend, now() + make_interval(secs => n / 1000.0)
             from made, unnest($17::uuid[]) with ordinality as given(friend, n))
           select id from made`,
          [
            person.id,
            ...repeatColumns(repeat),
            sent.text,
            sent.details,
            sent.remind.time,
            sent.remind.on,
            sent.remind.pings === null ? null : JSON.stringify(sent.remind.pings),
            sent.actionId,
            sent.countsAs === null ? "reminder" : "promise",
            sent.countsAs,
            sent.place,
            sent.friendIds,
            sent.partOfDay,
          ],
        );
        const id = insertedId(saved.rows);
        if (first !== null) await becomeFirst(db, person, now, first, id, firstDay, sent);
        if (promise !== null) await becomeFirstPromise(db, person, now, today, promise, id, firstDay, sent);
        await makeDates(db, person, today, now);
        const regular = await byAction(db, person.id, sent.actionId, today);
        if (regular === null) throw new Error("a repeat just made can't be read");
        return { status: "made", regular };
      });
    },

    change: (person, now, id, sent) => changeRegular(pool, person, now, id, sent),
    end: (person, now, id) => endRegular(pool, person, now, id),
    undoEnd: (person, now, id) => undoEnd(pool, person, now, id),
    skip: (person, now, id, actionId, day) => skipDate(pool, person, now, id, actionId, day),

    async next(userId, reminderId, today) {
      const one = await pool.query<{ id: string; day: string }>(
        `select regular_id as id, regular_day::text as day from reminders where id = $2 and user_id = $1 and regular_id is not null`,
        [userId, reminderId],
      );
      if (one.rows[0] === undefined) return null;
      const { id, day } = one.rows[0];
      const from = day >= today ? addDays(day, 1) : today;
      const found = await pool.query<Row>(`${REGULARS} and g.id = $3`, [userId, from, id]);
      return found.rows[0] === undefined ? null : nextOf(regularFrom(found.rows[0]), from);
    },
  };
}
