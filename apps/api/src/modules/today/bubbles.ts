import type pg from "pg";
import type { CountsAs } from "../../rules/stars.js";
import { addDays, type BoardBubble, type NudgeType } from "../../rules/today.js";
import { firstNameShared, shortNameOf } from "../friends/friends.js";

// A bubble as one person sees it: the bubble, their own answer, and which of their friends it's for.
export interface PersonBubble extends BoardBubble {
  text: string;
  details: string;
  countsAs: CountsAs;
  state: "open" | "done" | "skipped" | "missed" | "friend_cancelled" | "expired";
  // Your local date it was done (YYYY-MM-DD), or null.
  doneOn: string | null;
  // null for a promise to yourself (specs/004-today, decision B). contactId: their iPhone contact, for the photo.
  friend: {
    id: string;
    name: string;
    contactId: string | null;
    breakStartedOn: string | null;
    breakUntil: string | null;
  } | null;
}

// Your bubbles (specs/004-today). Every query starts from your own rows in bubble_members, so someone else's bubble
// is never read.
export interface BubbleStore {
  // What a board from `today` to `last` can hold: your open nudges, your open promises for those days, and what you
  // did on `today`. Dates are your local dates.
  forBoards(userId: string, today: string, last: string): Promise<PersonBubble[]>;
  // Whether you have any friends, so Today can tell "add a friend" from a quiet day.
  hasFriends(userId: string): Promise<boolean>;
  // Staging only (POST /v1/debug/sample-today): replaces your open sample bubbles with seven new ones for your first
  // three friends, around `today`. null when you have no friends.
  replaceSamples(userId: string, today: string): Promise<number | null>;
}

// Samples are marked by their details, so making them again replaces them instead of piling up.
export const SAMPLE_DETAILS = "Sample from Settings (staging only)";

interface Row {
  id: string;
  kind: "nudge" | "promise";
  nudge_type: NudgeType | null;
  text: string;
  details: string;
  counts_as: CountsAs;
  day: string | null;
  time: string | null;
  created_at: Date;
  state: PersonBubble["state"];
  done_on: string | null;
  friend_id: string | null;
  friend_first_name: string | null;
  friend_last_name: string | null;
  friend_first_name_shared: boolean | null;
  friend_contact_id: string | null;
  break_started_on: string | null;
  break_until: string | null;
}

export function createBubbleStore(pool: pg.Pool): BubbleStore {
  return {
    async hasFriends(userId) {
      const result = await pool.query("select 1 from friends where user_id = $1 limit 1", [userId]);
      return result.rowCount === 1;
    },
    async forBoards(userId, today, last) {
      // Dates and times as text, so pg never turns them into a moment in the server's time zone.
      const result = await pool.query<Row>(
        `select b.id, b.kind, b.nudge_type, b.text, b.details, b.counts_as, b.day::text as day,
                to_char(b.time, 'HH24:MI') as time, b.created_at, p.state, p.done_on::text as done_on,
                f.id as friend_id, f.first_name as friend_first_name, f.last_name as friend_last_name,
                ${firstNameShared("f")} as friend_first_name_shared, f.contact_id as friend_contact_id,
                f.break_started_on::text as break_started_on,
                f.break_until::text as break_until
         from bubble_members p
         join bubbles b on b.id = p.bubble_id
         left join friends f on f.id = p.friend_id and f.user_id = p.user_id
         where p.user_id = $1
           and ((p.state = 'open' and (b.kind = 'nudge' or b.day between $2 and $3))
             or (p.state = 'done' and p.done_on = $2))`,
        [userId, today, last],
      );
      return result.rows.map((row) => ({
        id: row.id,
        kind: row.kind,
        nudgeType: row.nudge_type,
        text: row.text,
        details: row.details,
        countsAs: row.counts_as,
        day: row.day,
        time: row.time,
        createdAt: row.created_at,
        state: row.state,
        doneOn: row.done_on,
        friend:
          row.friend_id === null || row.friend_first_name === null
            ? null
            : {
                id: row.friend_id,
                // The name shown everywhere a friend is named: "Sam", or "Sam K." next to another Sam.
                name: shortNameOf(
                  { firstName: row.friend_first_name, lastName: row.friend_last_name },
                  row.friend_first_name_shared === true,
                ),
                contactId: row.friend_contact_id,
                breakStartedOn: row.break_started_on,
                breakUntil: row.break_until,
              },
      }));
    },
    async replaceSamples(userId, today) {
      const friends = await pool.query<{ id: string }>(
        "select id from friends where user_id = $1 order by created_at, id limit 3",
        [userId],
      );
      const first = friends.rows[0];
      if (first === undefined) return null;
      const a = first.id;
      const b = friends.rows[1]?.id ?? a;
      const c = friends.rows[2]?.id ?? b;
      // No title holds a name: the chip shows who (decision D). The first is a promise to yourself (decision B).
      const samples: [string, string | null, string, string, string | null, string | null, string | null][] = [
        // kind, nudge type, text, counts as, day, time, friend
        ["promise", null, "Go for a run", "play", today, "07:00", null],
        ["promise", null, "Basketball", "meet_up", today, "18:00", a],
        ["nudge", "birthday", "Wish a happy birthday", "text", today, null, c],
        ["nudge", "rhythm", "Ask how the week went", "call", today, null, a],
        ["nudge", "rhythm", "Send that playlist", "text", addDays(today, 3), null, b],
        ["nudge", "just_in_time", "Ask how the offer went", "text", null, null, c],
        ["promise", null, "Bring some soup", "give", addDays(today, 2), null, b],
      ];
      const client = await pool.connect();
      try {
        await client.query("begin");
        // One fill per account at a time, so two taps at once can't each find nothing to replace and add seven.
        await client.query("select pg_advisory_xact_lock(hashtext('sample-today:' || $1))", [userId]);
        // Deleting your rows takes the bubbles with them (the delete_empty_bubble trigger).
        await client.query(
          `delete from bubble_members p using bubbles b
           where p.bubble_id = b.id and p.user_id = $1 and p.state = 'open' and b.details = $2`,
          [userId, SAMPLE_DETAILS],
        );
        // A millisecond apart, in this order: one transaction has one now(), and Today breaks ties by arrival. A
        // promise is promised today, on its day as first set, as what it counts as (specs/005-promises).
        for (const [index, [kind, nudgeType, text, countsAs, day, time, friendId]] of samples.entries()) {
          await client.query(
            `with bubble as (
               insert into bubbles (kind, nudge_type, text, details, counts_as, day, time, created_at,
                                    first_day, promised_counts_as)
               values ($1, $2, $3, $4, $5, $6, $7, now() + make_interval(secs => $10::int / 1000.0),
                       case when $1 = 'promise' then $6::date end, case when $1 = 'promise' then $5 end) returning id
             )
             insert into bubble_members (bubble_id, user_id, friend_id, promised_on)
             select id, $8, $9, case when $1 = 'promise' then $11::date end from bubble`,
            [kind, nudgeType, text, SAMPLE_DETAILS, countsAs, day, time, userId, friendId, index, today],
          );
        }
        await client.query("commit");
      } catch (error) {
        await client.query("rollback");
        throw error;
      } finally {
        client.release();
      }
      return samples.length;
    },
  };
}
