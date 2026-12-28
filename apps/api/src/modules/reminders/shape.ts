// How a reminder reads, in SQL and in the API, in a file of its own so the promises module can read a promise's
// reminder without importing the reminders routes (which import the promises module).
import { z } from "zod";
import { timesByHand } from "../../rules/reminders.js";
import { repeatWords, type Repeat } from "../../rules/repeats.js";
import { sentenceOf } from "../../rules/sentences.js";
import { firstNameShared, shortNameOf } from "../friends/friends.js";
import type { MadeFor, Reminder, SavedPing, StoredReminder } from "./store.js";

// A clock time, HH:MM (24 hours), as a promise's time and a ping's.
export const Clock = z.string().regex(/^([01]\d|2[0-3]):[0-5]\d$/);
// A ping: a calendar date and a clock time in your time zone.
export const Ping = z.object({ day: z.iso.date(), time: Clock });

// A reminder's columns, from `reminders r`, its pings sent or not in order. Those sent before its last move to a later
// day (`movedAt`, answers.ts) stay in reminder_pings but aren't read: they were for its old day, so they don't keep it in
// the tray or move with it again.
export const reminderColumns = `r.id, r.friend_id as "friendId", r.what, r.details, r.happens_on::text as "happensOn",
  r.day::text as day, r.regular_day::text as "regularDay", r.promise_id as "promiseId", r.switched_off_at is null as on, r.done_at is not null as done,
  coalesce((select json_agg(json_build_object('day', p.day::text, 'time', to_char(p.time, 'HH24:MI'),
                                              'sent', p.sent_at is not null) order by p.day, p.time)
            from reminder_pings p where p.reminder_id = r.id
              and (p.sent_at <= (r.undo ->> 'movedAt')::timestamptz) is not true), '[]') as pings,
  ${ruleSql("r")} as regular, ${namesSql("r")} as names, (select b.counts_as from bubbles b where b.id = r.promise_id) as "countsAs",
  (select json_build_object('switchedByHand', r.switched_by_hand, 'madeAt', r.created_at, 'timeZone', u.time_zone,
                            'day', b.day, 'time', to_char(b.time, 'HH24:MI'), 'partOfDay', b.part_of_day)
   from bubbles b join users u on u.id = r.user_id where b.id = r.promise_id) as "madeFor"`;

// SQL: the repeat that the reminders or bubbles row `row` is one date of; null when it doesn't repeat, or it has stopped.
export function ruleSql(row: string): string {
  return `(select json_build_object('id', g.id, 'every', g.every, 'interval', g.interval, 'weekdays', g.weekdays,
                                    'monthDay', g.month_day, 'startsOn', g.starts_on, 'endsOn', g.ends_on)
           from regulars g where g.id = ${row}.regular_id and g.ended_at is null)`;
}
// That repeat, as ruleSql reads it.
export type Rule = Repeat & { id: string };
// What one of its dates says of it: "Every Tue", and its id to change or stop it. Left out when it doesn't repeat.
export const RepeatOfOne = z.object({ words: z.string(), regularId: z.string() }).meta({ id: "RepeatOfOne" }).optional();
export const repeatOfOne = (rule: Rule | null): { repeat?: { words: string; regularId: string } } =>
  rule === null ? {} : { repeat: { words: repeatWords(rule), regularId: rule.id } };

// SQL: the friends a reminder's line names (docs/copy.md, "Names in sentences"), from the reminders row `row`: its own
// friend, or with none its promise's (those still on it, or everyone once nobody is, as the promise's own line), in the
// order they were put on it; only the owner's, and not those in Recently deleted. A function declaration, so
// reminderColumns above can use it.
export function namesSql(row: string): string {
  return `(select coalesce(json_agg(json_build_object('firstName', nf.first_name, 'lastName', nf.last_name,
                                                     'shared', ${firstNameShared("nf")}) order by n.added, nf.id), '[]')
           from (select ${row}.friend_id as id, null::timestamptz as added where ${row}.friend_id is not null
                 union all
                 select m.friend_id, m.created_at from bubble_members m
                 where ${row}.friend_id is null and m.bubble_id = ${row}.promise_id and m.user_id = ${row}.user_id
                   and (m.state = 'open' or not exists (select 1 from bubble_members o where o.bubble_id = m.bubble_id
                                                        and o.user_id = m.user_id and o.state = 'open'))) n
           join friends nf on nf.id = n.id and nf.user_id = ${row}.user_id and nf.deleted_at is null)`;
}

// A friend as the names column has them.
export interface StoredName {
  firstName: string;
  lastName: string | null;
  shared: boolean;
}

// The saved names ("Sam", or "Sam K." next to another Sam) a line is made from.
export const savedNames = (names: StoredName[]): string[] => names.map((n) => shortNameOf(n, n.shared));

// A reminder as the API answers it, from what reminderColumns read: its line is its words, then its friends ("Read
// poems with Ingrid"), as its promise's when it has one ("for" on a Give or Help promise).
export const shown = (row: StoredReminder): Reminder => {
  const { id, friendId, what, details, happensOn, day, pings, promiseId, on, done, madeFor } = row;
  const line = sentenceOf(what, savedNames(row.names), row.countsAs);
  return { id, friendId, what, ...line, details, happensOn, day, pings, promiseId, on, ...byHandOf(madeFor, pings), done, ...repeatOfOne(row.regular) };
};

const byHandOf = (madeFor: MadeFor | null, pings: SavedPing[]): Pick<Reminder, "byHand"> =>
  madeFor === null
    ? {}
    : { byHand: { times: timesByHand(madeFor.timeZone, new Date(madeFor.madeAt), madeFor, pings), switch: madeFor.switchedByHand } };

export const ReminderShape = z
  .object({
    id: z.string(),
    friendId: z.string().nullable(),
    what: z.string(),
    // The line every screen and ping shows (docs/copy.md, "Names in sentences"): "Read poems with Ingrid", with every
    // friend; shortSentence fits one line ("Dinner with Sam +2"). Always sent, but optional here so the app's existing
    // fixtures keep decoding.
    sentence: z.string().optional(),
    shortSentence: z.string().optional(),
    details: z.string(),
    happensOn: z.string().nullable(),
    day: z.string().nullable(),
    pings: z.array(z.object({ day: z.string(), time: z.string(), sent: z.boolean() })),
    promiseId: z.string().nullable(),
    on: z.boolean(),
    // Only on a promise's: which of its times and its switch you changed yourself. A new time of day leaves that one as
    // it is, so the card can say the new reminder before it's saved.
    byHand: z.object({ times: z.boolean(), switch: z.boolean() }).optional(),
    done: z.boolean(),
    // The repeat it is one date of (specs/016-repeats); left out when it doesn't repeat.
    repeat: RepeatOfOne,
    // Only in the answer to Done: its repeat's next date, for "Next one tomorrow at 9 AM". Left out when there is none.
    next: z.string().optional(),
  })
  .meta({ id: "Reminder" });
