import type pg from "pg";
import type { CountsAs } from "../../rules/stars.js";
import type { BoardBubble, NudgeType } from "../../rules/today.js";

// A bubble as one person sees it: the bubble, their own answer, and which of their friends it's for.
export interface PersonBubble extends BoardBubble {
  text: string;
  details: string;
  countsAs: CountsAs;
  state: "open" | "done" | "skipped" | "missed" | "friend_cancelled" | "expired";
  // Your local date it was done (YYYY-MM-DD), or null.
  doneOn: string | null;
  friend: { id: string; name: string; breakStartedOn: string | null; breakUntil: string | null };
}

// Your bubbles (specs/004-today). Every query starts from your own rows in bubble_members, so someone else's bubble
// is never read.
export interface BubbleStore {
  // What a board from `today` to `last` can hold: your open nudges, your open promises for those days, and what you
  // did on `today`. Dates are your local dates.
  forBoards(userId: string, today: string, last: string): Promise<PersonBubble[]>;
  // Whether you have any friends, so Today can tell "add a friend" from a quiet day.
  hasFriends(userId: string): Promise<boolean>;
}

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
  friend_id: string;
  friend_name: string;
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
                f.id as friend_id, f.name as friend_name, f.break_started_on::text as break_started_on,
                f.break_until::text as break_until
         from bubble_members p
         join bubbles b on b.id = p.bubble_id
         join friends f on f.id = p.friend_id and f.user_id = p.user_id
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
        friend: {
          id: row.friend_id,
          name: row.friend_name,
          breakStartedOn: row.break_started_on,
          breakUntil: row.break_until,
        },
      }));
    },
  };
}
