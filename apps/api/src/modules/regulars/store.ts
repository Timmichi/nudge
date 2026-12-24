// Saving a repeat (specs/016-repeats, plan.md "Routes"); its dates are made by dates.ts. Every query is by your own
// user_id, so someone else's rule or friend reads as not found.
import type pg from "pg";
import { inTransaction } from "../../db.js";
import { todayFor } from "../../rules/day.js";
import { startingFrom, type Remind, type Repeat } from "../../rules/repeats.js";
import { addDays } from "../../rules/today.js";
import { allYourFriends } from "../promises/store.js";
import type { Db } from "../reminders/store.js";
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
}

// past_day: it starts before today. bad_request: it ends before its first date.
export type MadeRegular = { status: "made" | "resent"; regular: Regular } | { status: "not_found" | "past_day" | "bad_request" };

export interface RegularStore {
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

export function createRegularStore(pool: pg.Pool): RegularStore {
  return {
    make(person, now, sent) {
      const today = todayFor(person, now).date;
      return inTransaction(pool, async (db) => {
        await oneAtATime(db, person.id);
        const known = await byAction(db, person.id, sent.actionId, today);
        if (known !== null) return { status: "resent", regular: known };
        if (sent.repeat.startsOn < today) return { status: "past_day" };
        const repeat = startingFrom(sent.repeat, sent.remind, person.timeZone, today, now);
        if (repeat === null) return { status: "bad_request" };
        const friendIds = sent.friendId === null ? [] : [sent.friendId];
        if (!(await allYourFriends(db, person.id, friendIds))) return { status: "not_found" };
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
