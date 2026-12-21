// What Nudge knows about a friend (specs/015-notes, "What Nudge knows"): their lasting facts, each from one of your
// lines, and the patterns code counts from your last 90 days with them (rules/patterns.ts). Removing a fact is PATCH
// /notes/lines/:id with known: removed; removing a pattern keeps its key in friends.hidden_patterns.
import type pg from "pg";
import { plainName } from "../../rules/friend-names.js";
import { type Answered, PATTERN_DAYS, type Pattern, patternsFor } from "../../rules/patterns.js";
import { addDays } from "../../rules/today.js";
import { firstNameShared, shortNameOf } from "../friends/friends.js";

export interface Knows {
  // Every one, newest day first, so each can be removed; `text` is Nudge's short wording, or your line's own words; `day` is the line's page, for Open.
  facts: { lineId: string; day: string; text: string }[];
  patterns: Pattern[];
}

export interface KnowsStore {
  // What Nudge knows about your friend, on your `today`; null when they aren't yours or are in Recently deleted.
  knows(userId: string, friendId: string, today: string): Promise<Knows | null>;
  // Hides the pattern from then on; false when the friend isn't yours or is in Recently deleted.
  hidePattern(userId: string, friendId: string, key: string): Promise<boolean>;
}

export function createKnowsStore(pool: pg.Pool): KnowsStore {
  return {
    async knows(userId, friendId, today) {
      const friend = await pool.query<{ first_name: string; last_name: string | null; shared: boolean; hidden_patterns: string[] }>(
        `select coalesce(f.first_name, f.name) as first_name, f.last_name, ${firstNameShared("f")} as shared, f.hidden_patterns
         from friends f where f.user_id = $1 and f.id = $2 and f.deleted_at is null`,
        [userId, friendId],
      );
      const row = friend.rows[0];
      if (row === undefined) return null;
      const facts = await pool.query<Knows["facts"][number]>(
        `select l.id::text as "lineId", n.day::text as day, coalesce(l.known_text, l.text) as text
         from note_lines l join notes n on n.id = l.note_id
         where l.user_id = $1 and n.user_id = $1 and n.deleted_at is null and l.known in ('you', 'nudge')
           and exists (select 1 from note_tags t where t.line_id = l.id and t.user_id = l.user_id and t.friend_id = $2
                       and t.state in ('you', 'auto'))
         order by n.day desc, l.position`,
        [userId, friendId],
      );
      // Done counts by its done day, skipped and expired by the bubble's day; bubbles in Recently deleted don't count.
      const answered = await pool.query<Answered>(
        `select b.counts_as as "countsAs", m.state, on_day::text as on
         from bubble_members m join bubbles b on b.id = m.bubble_id,
              lateral (select case when m.state = 'done' then m.done_on else b.day end as on_day) d
         where m.user_id = $1 and m.friend_id = $2 and m.state in ('done', 'skipped', 'expired') and b.deleted_at is null
           and on_day between $3 and $4`,
        [userId, friendId, addDays(today, -PATTERN_DAYS), today],
      );
      const name = plainName(shortNameOf({ firstName: row.first_name, lastName: row.last_name }, row.shared));
      return { facts: facts.rows, patterns: patternsFor(answered.rows, name, row.hidden_patterns, today) };
    },

    async hidePattern(userId, friendId, key) {
      const hidden = await pool.query(
        `update friends set hidden_patterns = case when $3 = any(hidden_patterns) then hidden_patterns else array_append(hidden_patterns, $3) end
         where user_id = $1 and id = $2 and deleted_at is null`,
        [userId, friendId, key],
      );
      return hidden.rowCount === 1;
    },
  };
}
