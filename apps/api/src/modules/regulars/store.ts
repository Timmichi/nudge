// Saving a repeat (specs/016-repeats, plan.md "Routes"); its dates are made by dates.ts. Every query is by your own
// user_id, so someone else's rule or friend reads as not found.
import type pg from "pg";
import { inTransaction } from "../../db.js";
import { todayFor } from "../../rules/day.js";
import { allToCome, movedLater } from "../../rules/reminders.js";
import { nextDate, pingsOn, startingFrom, type Remind, type Repeat } from "../../rules/repeats.js";
import { addDays } from "../../rules/today.js";
import { allYourFriends } from "../promises/store.js";
import { addPings, read, type Db, type StoredReminder } from "../reminders/store.js";
import { changeRegular, repeatColumns, type ChangedRegular, type RegularChange } from "./change.js";
import { makeDates, oneAtATime, regularFrom, REGULARS, type Person, type Regular, type Row } from "./dates.js";
import { nextOf } from "./shape.js";
import { endRegular, undoEnd, type UndoneEnd } from "./stop.js";

export interface NewRegular {
  actionId: string;
  // null: Just me.
  friendId: string | null;
  text: string;
  details: string;
  repeat: Repeat;
  remind: Remind;
  // A saved reminder that becomes the first date; null: none.
  fromReminderId: string | null;
}

// past_day: it starts before today. bad_request: it ends before its first date, or its reminder is done or repeats.
export type MadeRegular = { status: "made" | "resent"; regular: Regular } | { status: "not_found" | "past_day" | "bad_request" };

export interface RegularStore {
  // The repeats for one friend that still have a date to come, soonest first; null when the friend isn't yours or is in
  // Recently deleted.
  forFriend(userId: string, friendId: string, today: string): Promise<Regular[] | null>;
  // Saves a repeating reminder and makes its dates. A resend with the same actionId answers the one already made.
  make(person: Person, now: Date, sent: NewRegular): Promise<MadeRegular>;
  // Changes the rule, today's reminder if it's still open and every later one (change.ts).
  change(person: Person, now: Date, id: string, sent: RegularChange): Promise<ChangedRegular>;
  // Stop repeating (stop.ts): null when it isn't yours. Already stopped: answered as it is.
  end(person: Person, now: Date, id: string): Promise<Regular | null>;
  undoEnd(person: Person, now: Date, id: string): Promise<UndoneEnd>;
  // The first date still to do after the one this reminder was made for, or from today when that one is over; null when
  // its repeat has none, or it isn't yours.
  next(userId: string, reminderId: string, today: string): Promise<string | null>;
}

async function byAction(db: Db, userId: string, actionId: string, today: string): Promise<Regular | null> {
  const found = await db.query<Row>(`${REGULARS} and g.action_id = $3`, [userId, today, actionId]);
  return found.rows[0] === undefined ? null : regularFrom(found.rows[0]);
}

// A saved reminder becomes the date `day` of the repeat just saved: its words, friend and pings are the repeat's, and it
// keeps the pings already sent. makeDates then makes the others.
async function becomeFirst(db: Db, person: Person, now: Date, first: StoredReminder, day: string, sent: NewRegular): Promise<void> {
  await db.query(
    `update reminders set regular_id = (select id from regulars where user_id = $2 and action_id = $3), regular_day = $4, day = $4,
       happens_on = null, friend_id = $5, what = $6, details = $7,
       undo = case when $8::text is null then undo || '{"ended": true}'
                   else coalesce(undo, '{}') || jsonb_build_object('ended', true, 'movedAt', $8::text) end
     where id = $1`,
    [first.id, person.id, sent.actionId, day, sent.friendId, sent.text, sent.details, movedLater(first.day, day) ? now.toISOString() : null],
  );
  await db.query("delete from reminder_pings where reminder_id = $1 and sent_at is null", [first.id]);
  await addPings(db, first.id, pingsOn(day, sent.remind).filter((ping) => allToCome(person.timeZone, [ping], now)));
}

export function createRegularStore(pool: pg.Pool): RegularStore {
  return {
    async forFriend(userId, friendId, today) {
      if (!(await allYourFriends(pool, userId, [friendId]))) return null;
      const found = await pool.query<Row>(
        `${REGULARS} and g.makes = 'reminder' and g.ended_at is null
           and exists (select 1 from regular_friends f where f.regular_id = g.id and f.friend_id = $3) order by g.created_at, g.id`,
        [userId, today, friendId],
      );
      return found.rows
        .map(regularFrom)
        .flatMap((regular) => {
          const next = nextOf(regular, today);
          return next === null ? [] : [{ regular, next }];
        })
        .sort((a, b) => (a.next < b.next ? -1 : a.next > b.next ? 1 : 0))
        .map(({ regular }) => regular);
    },

    make(person, now, sent) {
      const today = todayFor(person, now).date;
      return inTransaction(pool, async (db) => {
        await oneAtATime(db, person.id);
        const known = await byAction(db, person.id, sent.actionId, today);
        if (known !== null) return { status: "resent", regular: known };
        if (sent.repeat.startsOn < today) return { status: "past_day" };
        const friendIds = sent.friendId === null ? [] : [sent.friendId];
        if (!(await allYourFriends(db, person.id, friendIds))) return { status: "not_found" };
        const first = sent.fromReminderId === null ? null : await read(db, person.id, sent.fromReminderId, true);
        // A promise's own reminder goes with its promise.
        if (sent.fromReminderId !== null && (first === null || first.deleted || first.promiseId !== null)) return { status: "not_found" };
        if (first !== null && (first.done || first.regular !== null)) return { status: "bad_request" };
        // Today's reminder made to repeat stays today's, also after its ping.
        const fromToday = first?.day === today && nextDate(sent.repeat, today) === today;
        const repeat = fromToday ? sent.repeat : startingFrom(sent.repeat, sent.remind, person.timeZone, today, now);
        if (repeat === null) return { status: "bad_request" };
        await db.query(
          `with made as (
             insert into regulars (user_id, makes, every, interval, weekdays, month_day, starts_on, ends_on, text, details,
                                   time, remind_on, pings, action_id)
             values ($1, 'reminder', $2, $3, $4, $5, $6, $7, $8, $9, $10, $11, $12, $13) returning id, user_id)
           insert into regular_friends (regular_id, user_id, friend_id)
           select made.id, made.user_id, f from made, unnest($14::uuid[]) as f`,
          [
            person.id,
            ...repeatColumns(repeat),
            sent.text,
            sent.details,
            sent.remind.time,
            sent.remind.on,
            sent.remind.pings === null ? null : JSON.stringify(sent.remind.pings),
            sent.actionId,
            friendIds,
          ],
        );
        const firstDay = nextDate(repeat, today);
        if (first !== null && firstDay !== null) await becomeFirst(db, person, now, first, firstDay, sent);
        await makeDates(db, person, today, now);
        const regular = await byAction(db, person.id, sent.actionId, today);
        if (regular === null) throw new Error("a repeat just made can't be read");
        return { status: "made", regular };
      });
    },

    change: (person, now, id, sent) => changeRegular(pool, person, now, id, sent),
    end: (person, now, id) => endRegular(pool, person, now, id),
    undoEnd: (person, now, id) => undoEnd(pool, person, now, id),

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
