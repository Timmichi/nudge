import type pg from "pg";
import { addDays } from "../../rules/today.js";
import { readBubbles, type YourBubble } from "../promises/read.js";
import { changeStore, type ChangeStore } from "../promises/change.js";
import { doneStore, type DoneStore } from "../promises/done.js";
import { undoStore, type UndoStore } from "../promises/undo.js";
import { takeBackStore, type TakeBackStore } from "../promises/take-back.js";
import { callOffStore, type CallOffStore } from "../promises/call-off.js";
import { letGoStore, type LetGoStore } from "../promises/let-go.js";
import { makeReminderStore, type MakeReminderStore } from "../reminders/make-reminder.js";
import { newDayStore, type NewDayStore } from "../promises/new-day.js";
import { caughtUpStore, type CaughtUpStore } from "../promises/caught-up.js";
import { deletedStore, type DeletedStore } from "../promises/deleted.js";
import { createPromiseStore, type PromiseStore } from "../promises/store.js";
import { nudgeAnswerStore, type NudgeAnswerStore } from "../nudges/answers.js";
import { rerollStore, type RerollStore } from "../nudges/reroll.js";
import { draftStore, type DraftStore } from "../show-up/draft.js";
import type { Ai } from "../ai/nudges.js";
import { rhythmFriends } from "../nudges/renew.js";
import type { RhythmFriend } from "../../rules/rhythm.js";
import { daySql } from "../../rules/day.js";
import type { PromiseChange } from "../../rules/words.js";
import { weekParts, type Stored } from "../promises/star-events.js";

// Your bubbles (specs/004-today), and making and answering promises (PromiseStore, specs/005-promises). Every query
// starts from your own rows in bubble_members, so someone else's bubble is never read.
export interface BubbleStore
  extends PromiseStore,
    ChangeStore,
    DoneStore,
    UndoStore,
    TakeBackStore,
    CallOffStore,
    LetGoStore,
    MakeReminderStore,
    NewDayStore,
    CaughtUpStore,
    DeletedStore,
    NudgeAnswerStore,
    RerollStore,
    DraftStore {
  // What a board from `today` to `last` can hold: your open nudges, your open promises for those days, and what you
  // did on `today`, none of them deleted. Dates are your local dates.
  forBoards(userId: string, today: string, last: string): Promise<YourBubble[]>;
  // Your open promises after `today`, none deleted, for Coming up.
  ahead(userId: string, today: string): Promise<YourBubble[]>;
  // Your open promises from before `today`, none deleted: waiting for their day's check-in (F7), they still cover a
  // friend's rhythm until they're settled (specs/006-nudges "Covering").
  waiting(userId: string, today: string): Promise<YourBubble[]>;
  // These friends of yours with what the rhythm rules need, by id: for "↻ Renews rhythm" and a promise's due days.
  rhythms(userId: string, friendIds: string[]): Promise<Map<string, RhythmFriend>>;
  // Your moves and call-offs made on `today` (none undone) of promises with friends, newest first, for each friend on
  // them: what a rhythm nudge's back line reads (rules/words.ts backLine).
  changedToday(userId: string, today: string): Promise<(PromiseChange & { friendId: string })[]>;
  // Whether you have any friends, so Today can tell "add a friend" from a quiet day.
  hasFriends(userId: string): Promise<boolean>;
  // Your star ledger's rows for `today`, by bubble and friend: what each bubble would still add (F7).
  starsToday(userId: string, today: string): Promise<Stored[]>;
  // Staging only (POST /v1/debug/sample-today): replaces your open sample bubbles with seven new ones for your first
  // three friends, around `today`. null when you have no friends.
  replaceSamples(userId: string, today: string): Promise<number | null>;
}

// Samples are marked by their details, so making them again replaces them instead of piling up.
export const SAMPLE_DETAILS = "Sample from Settings (staging only)";

// `ai` writes a reroll's words and a Text draft: null without a key, and then both answer nudge_unavailable.
export function createBubbleStore(pool: pg.Pool, ai: Ai | null = null): BubbleStore {
  return {
    ...createPromiseStore(pool),
    ...changeStore(pool),
    ...doneStore(pool),
    ...undoStore(pool),
    ...takeBackStore(pool),
    ...callOffStore(pool),
    ...letGoStore(pool),
    ...makeReminderStore(pool),
    ...newDayStore(pool),
    ...caughtUpStore(pool),
    ...deletedStore(pool),
    ...nudgeAnswerStore(pool),
    ...rerollStore(pool, ai),
    ...draftStore(pool, ai),
    rhythms: (userId, friendIds) => rhythmFriends(pool, userId, friendIds),
    async changedToday(userId, today) {
      // Who it was with when changed (a move keeps them in old.wasWith, or before that old.friendIds; a call-off,
      // the parts it called off), and the day each move went to.
      const result = await pool.query<PromiseChange & { friendId: string }>(
        `select w.friend_id as "friendId", c.kind, b.text, coalesce(c.new->>'day', b.day::text) as day,
                c.old->>'day' as "oldDay",
                array(select fr.first_name from bubble_members m join friends fr on fr.id = m.friend_id
                      where m.bubble_id = b.id) as names
         from bubble_changes c
         join bubbles b on b.id = c.bubble_id
         join users u on u.id = c.user_id
         cross join lateral (
           select x as friend_id from jsonb_array_elements_text(
             case when c.kind = 'cancelled' then jsonb_path_query_array(c.old, '$.rows[*].friendId')
                  when c.old ? 'wasWith' then c.old->'wasWith'
                  when c.old ? 'friendIds' then c.old->'friendIds'
                  else (select coalesce(jsonb_agg(m.friend_id), '[]') from bubble_members m
                        where m.bubble_id = b.id and m.user_id = c.user_id and m.friend_id is not null) end) x
         ) w
         where c.user_id = $1 and c.kind in ('moved', 'cancelled') and c.undone_at is null and b.kind = 'promise'
           and b.deleted_at is null and w.friend_id is not null and ${daySql("c.created_at", "u.time_zone")} = $2::date
         order by c.created_at desc, c.id`,
        [userId, today],
      );
      return result.rows;
    },
    async hasFriends(userId) {
      const result = await pool.query("select 1 from friends where user_id = $1 and deleted_at is null limit 1", [userId]);
      return result.rowCount === 1;
    },
    async starsToday(userId, today) {
      return (await weekParts(pool, userId, today)).filter((p) => p.day === today);
    },
    waiting(userId, today) {
      return readBubbles(pool, userId, "b.deleted_at is null and b.kind = 'promise' and p.state = 'open' and b.day < $2", [today]);
    },
    ahead(userId, today) {
      return readBubbles(pool, userId, "b.deleted_at is null and b.kind = 'promise' and p.state = 'open' and b.day > $2", [today]);
    },
    forBoards(userId, today, last) {
      // A nudge shows on its day (specs/006-nudges "The nightly job and the AI"): the job makes a day's nudges in
      // the hour before 3 AM, and they wait for it; after it, the check-in (F7). A rhythm nudge sent to tomorrow with Not today (a change not
      // undone) is read for tomorrow's board; one that waits for a later day after a break isn't read before it.
      const sent =
        "exists (select 1 from bubble_changes c where c.bubble_id = b.id and c.kind = 'not_today' and c.undone_at is null)";
      // An overdue rhythm nudge from an earlier day stays on Today (rules/today.ts stillOverdue).
      const overdue = "(b.nudge_type = 'rhythm' and b.day < $2 and b.due_on < b.day)";
      const nudge = `b.kind = 'nudge' and (b.day is null or b.day = $2 or ${overdue} or (b.nudge_type = 'rhythm' and b.day = $2::date + 1 and ${sent}))`;
      const onBoards = `(p.state = 'open' and ((${nudge}) or (b.kind <> 'nudge' and b.day between $2 and $3))) or p.done_on = $2`;
      return readBubbles(pool, userId, `b.deleted_at is null and (${onBoards})`, [today, last]);
    },
    async replaceSamples(userId, today) {
      const friends = await pool.query<{ id: string }>(
        "select id from friends where user_id = $1 and deleted_at is null order by created_at, id limit 3",
        [userId],
      );
      const first = friends.rows[0];
      if (first === undefined) return null;
      const a = first.id;
      const b = friends.rows[1]?.id ?? a;
      const c = friends.rows[2]?.id ?? b;
      // No title holds a name: the chip shows who (decision D).
      type Sample = [string, string | null, string, string, string | null, string | null, string, string?];
      const playlist = (friendId: string): Sample =>
        ["nudge", "rhythm", "Send that playlist", "text", today, null, friendId, addDays(today, 3)];
      const samples: Sample[] = [
        // kind, nudge type, text, counts as, day, time, friend, and a rhythm nudge's due day when it isn't its day
        ["promise", null, "Go for a run", "play", today, "07:00", a],
        ["promise", null, "Basketball", "meet_up", today, "18:00", a],
        ["nudge", "birthday", "Wish a happy birthday", "text", today, null, c],
        // The rhythm nudges are for friends with no promise by their due day, which would hide them (specs/006-nudges);
        // with one friend, Basketball hides it. One open rhythm nudge per friend (its nudge_key, which links it to
        // them, as the nightly job's are), so with two friends there's no second one.
        ["nudge", "rhythm", "Ask how the week went", "call", today, null, c],
        ...(b === c ? [] : [playlist(b)]),
        ["nudge", "just_in_time", "Ask how the offer went", "text", null, null, c],
        ["promise", null, "Bring some soup", "give", addDays(today, 2), null, a],
      ];
      // Each friend's rhythm matches their sample (specs/006-nudges "The rules"), so the rhythm flows show: c is due
      // today, so one Next day makes them overdue; b in 3 days; a in 6, which Basketball covers, so Did it renews it.
      // As [friend, rhythm, due in days], first come first served when friends repeat.
      const clocks = new Map<string, [number, number]>();
      for (const [friendId, rhythmDays, dueIn] of [[c, 7, 0], [b, 14, 3], [a, 30, 6]] as const) {
        if (!clocks.has(friendId)) clocks.set(friendId, [rhythmDays, dueIn]);
      }
      const client = await pool.connect();
      try {
        await client.query("begin");
        // Your 'keep:' lock, which every change to your bubbles and the nightly job take first: one fill at a time, so
        // two taps at once can't each find nothing to replace and add seven, and the job can't make a rhythm nudge for
        // a friend between the delete below and the sample that takes its place.
        await client.query("select pg_advisory_xact_lock(hashtext('keep:' || $1))", [userId]);
        // Deleting your rows takes the bubbles with them (the delete_empty_bubble trigger).
        await client.query(
          `delete from bubble_members p using bubbles b
           where p.bubble_id = b.id and p.user_id = $1 and p.state = 'open' and b.details = $2`,
          [userId, SAMPLE_DETAILS],
        );
        // Their clock starts at their last catch-up (rules/rhythm.ts clockStart): so each is added 400 days back, a
        // minute apart in the order they were added, so they stay your first three friends.
        await client.query(
          `update friends f set created_at = ($3::date - 400)::timestamptz + make_interval(mins => r.n::int)
           from (select id, row_number() over (order by created_at, id) as n
                 from friends where user_id = $1 and id = any($2::uuid[])) r
           where f.user_id = $1 and f.id = r.id`,
          [userId, [...clocks.keys()], today],
        );
        // Caught up a rhythm before the due day, with no rhythm change waiting and no break. Their own open rhythm
        // nudge goes, as the sample takes its place; a promise made from one keeps the key, and stays.
        for (const [friendId, [rhythmDays, dueIn]] of clocks) {
          await client.query(
            `update friends set rhythm_days = $3, rhythm_due_on = null, next_rhythm_days = null,
               break_started_on = null, break_until = null, last_caught_up_on = $4::date + $5::int - $3::int
             where user_id = $1 and id = $2`,
            [userId, friendId, rhythmDays, today, dueIn],
          );
          await client.query(
            `delete from bubble_members p using bubbles b
             where b.id = p.bubble_id and b.kind = 'nudge' and p.user_id = $1 and p.state = 'open'
               and p.nudge_key = 'rhythm:' || $2`,
            [userId, friendId],
          );
        }
        // A friend with an open promise made from a rhythm nudge still has the key, so their rhythm sample is left out.
        const taken = await client.query<{ friend_id: string }>(
          `select friend_id from bubble_members
           where user_id = $1 and state = 'open' and nudge_key like 'rhythm:%' and friend_id = any($2::uuid[])`,
          [userId, [...clocks.keys()]],
        );
        const keyTaken = new Set(taken.rows.map((row) => row.friend_id));
        const toAdd = samples.filter(
          ([, nudgeType, , , , , friendId]) => nudgeType !== "rhythm" || !keyTaken.has(friendId),
        );
        // A millisecond apart, in this order: one transaction has one now(), and Today breaks ties by arrival. A
        // promise is promised today, on its day as first set, as what it counts as (specs/005-promises). A nudge
        // is in Nudge's words; a rhythm nudge is due on its day, with 3 rerolls (specs/006-nudges).
        for (const [index, [kind, nudgeType, text, countsAs, day, time, friendId, dueOn]] of toAdd.entries()) {
          await client.query(
            `with bubble as (
               insert into bubbles (kind, nudge_type, text, details, counts_as, day, time, created_at,
                                    first_day, promised_counts_as, written_by, due_on, rerolls_left)
               values ($1, $2, $3, $4, $5, $6, $7, now() + make_interval(secs => $10::int / 1000.0),
                       case when $1 = 'promise' then $6::date end, case when $1 = 'promise' then $5 end,
                       case when $1 = 'nudge' then 'nudge' else 'you' end,
                       case when $2 = 'rhythm' then coalesce($12::date, $6::date) end,
                       case when $2 = 'rhythm' then 3 end) returning id
             )
             insert into bubble_members (bubble_id, user_id, friend_id, promised_on, nudge_key)
             select id, $8, $9, case when $1 = 'promise' then $11::date end,
                    case when $2 = 'rhythm' then 'rhythm:' || $9::uuid::text end from bubble`,
            [kind, nudgeType, text, SAMPLE_DETAILS, countsAs, day, time, userId, friendId, index, today, dueOn ?? null],
          );
        }
        await client.query("commit");
        return toAdd.length;
      } catch (error) {
        await client.query("rollback");
        throw error;
      } finally {
        client.release();
      }
    },
  };
}
