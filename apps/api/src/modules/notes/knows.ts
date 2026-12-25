// What Nudge knows about a friend (specs/015-notes, "What Nudge knows"): their lasting facts, each from one of your
// lines, and the patterns code counts from your last 90 days with them (rules/patterns.ts). Removing a fact is PATCH
// /notes/lines/:id with known: removed; removing a pattern keeps its key in friends.hidden_patterns.
import type pg from "pg";
import { plainName } from "../../rules/friend-names.js";
import { type Answered, PATTERN_DAYS, type Pattern, patternsFor } from "../../rules/patterns.js";
import { addDays } from "../../rules/today.js";
import { firstNameShared, shortNameOf } from "../friends/friends.js";

// Who a fact may reach (spec decision 22), from the reading call; null until its line's words are read.
export type Share = "open" | "them" | "private";

// A lasting fact: `text` is Nudge's short wording, or your line's own words; `day` is the line's page, for Open.
// `share`, `writtenOn`, `friendIds` (who the line is tagged to, friends in Recently deleted too, so a fact about two
// is never one friend's alone) and `replacedBy` are for factsFor; the app isn't sent them.
export interface Fact {
  lineId: string;
  day: string;
  text: string;
  share: Share | null;
  writtenOn: string;
  friendIds: string[];
  replacedBy: string | null;
}

// A fact in What Nudge knows, with its line's own words, for the crisis check, and who added it.
export type KnownFact = Fact & { lineText: string; by: "you" | "nudge" };

export interface Knows {
  // Every current one, newest day first, so each can be removed.
  facts: KnownFact[];
  patterns: Pattern[];
  // The newest replaced facts, struck through; `until` is the newer line's day.
  replaced: { lineId: string; text: string; until: string; byLineId: string }[];
}

// What Nudge knows, all of it: your own facts (lines about you and no friend), and how much it knows about each friend.
// `day` is the line's page; `newest` is the friend's newest fact, or their first pattern when they have none.
export interface KnowsAll {
  you: { lineId: string; text: string; from: "notes"; day: string; by: "you" | "nudge" }[];
  friends: { friendId: string; count: number; newest: string }[];
}

// The newest replaced facts shown.
const REPLACED_SHOWN = 5;

// The line that replaced l's fact, while that line is still in What Nudge knows, or you marked it or its note "Nudge won't
// use this" (old news isn't used instead, spec decision 24), on a page not in Recently deleted; otherwise the old fact is
// current again (spec decision 22).
export const REPLACER = `(select r.id from note_lines r join notes rn on rn.id = r.note_id and rn.deleted_at is null
                   where r.id = l.replaced_by and r.user_id = l.user_id and (r.known is not null or rn.wont_use))`;
// A fact of yours on a page not in Recently deleted nor marked "Nudge won't use this", tagged to the friend $2 (any friend when $2 is null).
const FACT_OF = `from note_lines l join notes n on n.id = l.note_id and n.deleted_at is null and not n.wont_use
                 where l.user_id = $1 and l.known in ('you', 'nudge')
                   and exists (select 1 from note_tags t join friends f on f.id = t.friend_id and f.deleted_at is null
                               where t.line_id = l.id and t.user_id = l.user_id and t.state in ('you', 'auto')
                                 and ($2::uuid is null or t.friend_id = $2::uuid))`;

// Your current facts about a friend, or about any friend with `friendId` null, newest day first. `lineText` is the
// line's own words, for the crisis check.
export async function currentFacts(db: Pick<pg.Pool, "query">, userId: string, friendId: string | null): Promise<KnownFact[]> {
  const facts = await db.query<KnownFact>(
    `select l.id::text as "lineId", n.day::text as day, coalesce(l.known_text, l.text) as text, l.text as "lineText", l.share, l.known as by,
            l.written_on::text as "writtenOn", null as "replacedBy",
            array(select t.friend_id::text from note_tags t
                  where t.line_id = l.id and t.user_id = l.user_id and t.state in ('you', 'auto') order by t.friend_id) as "friendIds"
     ${FACT_OF} and ${REPLACER} is null
     order by n.day desc, n.created_at desc, n.id, l.position`,
    [userId, friendId],
  );
  return facts.rows;
}

// Your current facts about you, newest day first. A line tagged to a friend too is in that friend's facts only, as the
// chat reads it (meLines), so nothing is listed twice.
async function factsAboutYou(db: Pick<pg.Pool, "query">, userId: string): Promise<KnowsAll["you"]> {
  const facts = await db.query<KnowsAll["you"][number]>(
    `select l.id::text as "lineId", coalesce(l.known_text, l.text) as text, 'notes' as "from", n.day::text as day, l.known as by
     from note_lines l join notes n on n.id = l.note_id and n.deleted_at is null and not n.wont_use
     where l.user_id = $1 and l.known in ('you', 'nudge') and l.about_me in ('you', 'auto') and ${REPLACER} is null
       and not exists (select 1 from note_tags t where t.line_id = l.id and t.user_id = l.user_id and t.state in ('you', 'auto'))
     order by n.day desc, n.created_at desc, n.id, l.position`,
    [userId],
  );
  return facts.rows;
}

// What came of your bubbles with a friend, or with any friend with `friendId` null, in the last 90 days. Done counts by
// its done day, skipped and expired by the bubble's day; bubbles in Recently deleted don't count.
async function answeredWith(db: Pick<pg.Pool, "query">, userId: string, friendId: string | null, today: string): Promise<(Answered & { friendId: string })[]> {
  const answered = await db.query<Answered & { friendId: string }>(
    `select m.friend_id::text as "friendId", b.counts_as as "countsAs", m.state, on_day::text as on
     from bubble_members m join bubbles b on b.id = m.bubble_id,
          lateral (select case when m.state = 'done' then m.done_on else b.day end as on_day) d
     where m.user_id = $1 and m.friend_id is not null and ($2::uuid is null or m.friend_id = $2::uuid)
       and m.state in ('done', 'skipped', 'expired') and b.deleted_at is null and on_day between $3 and $4`,
    [userId, friendId, addDays(today, -PATTERN_DAYS), today],
  );
  return answered.rows;
}

// Who will see what the AI writes with the facts: you (Nudge's own answer or suggestion), one friend (a text drafted
// to them), or a group (a group plan).
export type Audience = { to: "you" } | { to: "friend"; friendId: string } | { to: "group" };

// A `them` fact reaches its friend up to 42 days after its line was written (6 weeks), and not on day 43.
export const THEM_DAYS = 42;

// The facts the AI may use for that audience, on your `today` (spec decision 22). Every caller sending facts to the
// AI goes through here, so the prompt isn't the only guard. A replaced fact is never current. You get every other
// fact; a friend gets open ones and their own `them` ones while fresh (a line about them alone); a group gets open
// ones. A line not read yet (share null) counts as private.
export function factsFor<T extends Pick<Fact, "share" | "writtenOn" | "friendIds" | "replacedBy">>(audience: Audience, facts: T[], today: string): T[] {
  return facts.filter((fact) => {
    if (fact.replacedBy !== null) return false;
    if (audience.to === "you" || fact.share === "open") return true;
    if (fact.share !== "them" || audience.to !== "friend") return false;
    return fact.friendIds.length === 1 && fact.friendIds[0] === audience.friendId && today <= addDays(fact.writtenOn, THEM_DAYS);
  });
}

// Who a text Nudge drafts with a note line may go to (the chat's lines, spec decision 22 "In the chat"): anyone, only
// the friend whose block it's in until a day, or only you. Code works it out with factsFor's rules on `today`, so a
// fact and a line are judged the same way.
export type Reach = { to: "anyone" } | { to: "friend"; until: string } | { to: "you" };

export function reachOf(line: Pick<Fact, "share" | "writtenOn" | "friendIds" | "replacedBy">, friendId: string, today: string): Reach {
  if (factsFor({ to: "group" }, [line], today).length > 0) return { to: "anyone" };
  if (factsFor({ to: "friend", friendId }, [line], today).length > 0) return { to: "friend", until: addDays(line.writtenOn, THEM_DAYS) };
  return { to: "you" };
}

export interface KnowsStore {
  // What Nudge knows about your friend, on your `today`; null when they aren't yours or are in Recently deleted.
  knows(userId: string, friendId: string, today: string): Promise<Knows | null>;
  // Everything Nudge knows, on your `today`: friends with nothing are left out, the most known first.
  knowsAll(userId: string, today: string): Promise<KnowsAll>;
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
      const facts = await currentFacts(pool, userId, friendId);
      const replaced = await pool.query<Knows["replaced"][number]>(
        `select l.id::text as "lineId", coalesce(l.known_text, l.text) as text, l.replaced_by::text as "byLineId",
                (select rn.day::text from note_lines r join notes rn on rn.id = r.note_id
                 where r.id = l.replaced_by and r.user_id = l.user_id) as until
         ${FACT_OF} and ${REPLACER} is not null
         order by until desc, n.day desc, n.created_at desc, n.id, l.position limit ${String(REPLACED_SHOWN)}`,
        [userId, friendId],
      );
      const answered = await answeredWith(pool, userId, friendId, today);
      const name = plainName(shortNameOf({ firstName: row.first_name, lastName: row.last_name }, row.shared));
      return { facts, patterns: patternsFor(answered, name, row.hidden_patterns, today), replaced: replaced.rows };
    },

    async knowsAll(userId, today) {
      const [you, facts, answered, friends] = await Promise.all([
        factsAboutYou(pool, userId),
        currentFacts(pool, userId, null),
        answeredWith(pool, userId, null, today),
        pool.query<{ id: string; first_name: string; last_name: string | null; shared: boolean; hidden_patterns: string[] }>(
          `select f.id::text as id, coalesce(f.first_name, f.name) as first_name, f.last_name, ${firstNameShared("f")} as shared, f.hidden_patterns
           from friends f where f.user_id = $1 and f.deleted_at is null order by f.id`,
          [userId],
        ),
      ]);
      const known = friends.rows.flatMap((f) => {
        const name = plainName(shortNameOf({ firstName: f.first_name, lastName: f.last_name }, f.shared));
        const patterns = patternsFor(answered.filter((x) => x.friendId === f.id), name, f.hidden_patterns, today);
        const items = [...facts.filter((x) => x.friendIds.includes(f.id)), ...patterns];
        const newest = items[0];
        return newest === undefined ? [] : [{ friendId: f.id, count: items.length, newest: newest.text }];
      });
      return { you, friends: known.sort((a, b) => b.count - a.count) };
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
